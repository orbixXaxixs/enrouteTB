// SPDX-License-Identifier: GPL-3.0-or-later
#include <QtTest>
#include <QTemporaryDir>
#include <QUrl>
#include "fileFormats/DataFileAbstract.h"

class AircraftProfileFiles : public QObject
{
    Q_OBJECT
private slots:
    void boundedLocalFile()
    {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        const auto path = directory.filePath(QStringLiteral("profile (test).json"));
        const QByteArray bytes = "{\"format\":\"enroute-aircraft-profiles\"}";
        QVERIFY(FileFormats::DataFileAbstract::saveFileAtomically(path, bytes));
        QCOMPARE(FileFormats::DataFileAbstract::readFileURLBounded(path, bytes.size()), bytes);
        QCOMPARE(FileFormats::DataFileAbstract::readFileURLBounded(QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded), bytes.size()), bytes);
        QVERIFY(FileFormats::DataFileAbstract::readFileURLBounded(path, bytes.size()-1).isEmpty());
        QVERIFY(FileFormats::DataFileAbstract::readFileURLBounded(path, 0).isEmpty());
        QVERIFY(FileFormats::DataFileAbstract::readFileURLBounded(directory.filePath(QStringLiteral("missing.json")), 1024).isEmpty());
        QVERIFY(FileFormats::DataFileAbstract::readFileURLBounded(QStringLiteral("https://example.invalid/profile.json"), 1024).isEmpty());
    }
};
QTEST_GUILESS_MAIN(AircraftProfileFiles)
#include "tst_AircraftProfileFiles.moc"
