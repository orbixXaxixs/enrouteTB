// SPDX-License-Identifier: GPL-3.0-or-later
#include <QtTest>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTemporaryDir>
#include "navigation/Aircraft.h"

class UnifiedAircraft : public QObject
{
    Q_OBJECT
private slots:
    void nativeRoundtrip()
    {
        Navigation::Aircraft aircraft;
        aircraft.setName(QStringLiteral("TEST"));
        aircraft.setTransponderCode(QStringLiteral("123456"));
        aircraft.setCruiseSpeed(Units::Speed::fromKN(95));
        aircraft.setFuelConsumption(Units::VolumeFlow::fromLPH(18));
        aircraft.setPlanningData({{QStringLiteral("empty"),600.0},{QStringLiteral("moment"),240.0},
                                  {QStringLiteral("confirmed"),true},{QStringLiteral("model"),QStringLiteral("Example")}});
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        const auto path=directory.filePath(QStringLiteral("aircraft.json"));
        QVERIFY(aircraft.save(path).isEmpty());
        Navigation::Aircraft restored;
        QVERIFY(restored.loadFromJSON(path).isEmpty());
        QCOMPARE(restored.toJSON(),aircraft.toJSON());
        QCOMPARE(restored.planningData().value(QStringLiteral("empty")).toDouble(),600.0);
        QVERIFY(restored.planningData().value(QStringLiteral("confirmed")).toBool());
        restored.setCruiseSpeed(Units::Speed::fromKN(100));
        QVERIFY(!restored.planningData().value(QStringLiteral("confirmed")).toBool());
        QCOMPARE(restored.planningData().value(QStringLiteral("empty")).toDouble(),600.0);
        QVERIFY(qAbs(restored.cruiseSpeed().toKN()-100)<0.001);
        QVERIFY(restored.loadFromJSON(QByteArray(R"({"content":"aircraft","name":"OLD"})")).isEmpty());
        QVERIFY(restored.planningData().isEmpty());
    }
    void migrationDoesNotCopyUnrelatedEquipment()
    {
        Navigation::Aircraft existing;
        existing.setTransponderCode(QStringLiteral("123456"));
        existing.setCabinPressureEqualsStaticPressure(true);
        const auto migrated=existing.fromLegacyPlanningProfile({
            {QStringLiteral("name"),QStringLiteral("TEST · Example")},
            {QStringLiteral("tas"),95.0},{QStringLiteral("cruise"),18.0},
            {QStringLiteral("empty"),600.0},{QStringLiteral("confirmed"),true}});
        QCOMPARE(migrated.name(),QStringLiteral("TEST"));
        QCOMPARE(migrated.planningData().value(QStringLiteral("model")).toString(),QStringLiteral("Example"));
        QCOMPARE(migrated.planningData().value(QStringLiteral("empty")).toDouble(),600.0);
        QVERIFY(!migrated.planningData().value(QStringLiteral("confirmed")).toBool());
        QVERIFY(migrated.transponderCode().isEmpty());
        QVERIFY(!migrated.cabinPressureEqualsStaticPressure());
        QVERIFY(qAbs(migrated.cruiseSpeed().toKN()-95)<0.001);
        QVERIFY(qAbs(migrated.fuelConsumption().toLPH()-18.0)<0.001);
        const auto object=QJsonDocument::fromJson(migrated.toJSON()).object();
        QVERIFY(!object.value(QStringLiteral("planning")).toObject().value(QStringLiteral("data")).toObject().contains(QStringLiteral("tas")));
    }
    void unsupportedExtensionFailsWithoutReplacingActiveData()
    {
        Navigation::Aircraft aircraft;
        aircraft.setName(QStringLiteral("TEST"));
        const auto original=aircraft.toJSON();
        QVERIFY(!aircraft.loadFromJSON(QByteArray(R"({"content":"aircraft","name":"OTHER","planning":{"version":2,"data":{}}})")).isEmpty());
        QCOMPARE(aircraft.toJSON(),original);
        QVERIFY(!aircraft.loadFromJSON(QByteArray(R"({"content":"aircraft","name":"OTHER","planning":{"version":1,"data":{"empty":true}}})")).isEmpty());
        QCOMPARE(aircraft.toJSON(),original);
    }
};
QTEST_GUILESS_MAIN(UnifiedAircraft)
#include "tst_UnifiedAircraft.moc"
