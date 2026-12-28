# EnrouteTB Flight planning — first prototype

This is an experimental, offline planning page for the NBG fork. Open
**Flugplanung** from the main drawer or the Route and Wind menu. The current
route and active aircraft are read from Navigator; the flight log is
not modified. Wind can be copied explicitly from Navigator, and must be checked
for time, altitude and applicability.

## Scope and limitations

- Editable local aircraft profiles in the original aircraft library.
  Unknown or inconsistent values remain blank.
  No manual PDF or personal documents are embedded in the app.
- Source/verification notes, copy/import a profile as JSON, and create/delete
  library profiles. Confirmation resets when planning data or shared cruise
  performance are modified, or when external data are imported; it is not an
  approval of the aircraft or flight.
- True headings and ground speeds for route legs using one manually entered
  true wind and one TAS. No magnetic variation or altitude-specific forecast.
- Fuel: taxi, full-distance cruise estimate, extra climb/descent durations,
  contingency, alternate minutes and a user-entered final reserve. This
  intentionally does not subtract climb/descent distance from cruise distance.
  It is not a regulatory fuel-policy calculator.
- Mass/moment and CG for ramp, takeoff, destination, alternate and zero usable
  fuel. A simple CG envelope with two mass bands is supported; all fuel-burn
  segments and their interior extrema are checked. The empty-fuel point is
  intentionally conservative and may lie outside limits even if a planned
  flight ends with reserve. Tank sequence is explicit when both tanks contain
  fuel. No automatic tank switching simulation.
- CG plots use manually entered limits only. Special STC diagrams are not
  encoded; use valid aircraft-specific documentation.
- Individual seating restrictions, non-lifting parts limits, optional tank
  installations and runway performance data are not
  independently validated. These require aircraft-specific validation.
- PDF/text output is explicitly marked as a planning draft; no dispatch
  release is generated. PDF uses QtGui, does not require Qt PrintSupport.
- German prototype UI; no other translations supplied.

## Aircraft-specific data

Real aircraft profiles, manuals, weighing reports and equipment lists remain
private and local. Do not commit them, their identifiers or performance data
to the repository or release packages. The sole permitted reference fixture
is `tests/fixtures/D-TEST.enroute-aircraft.json`: anonymized technical values
for software testing only, not a validated operational profile. Unknown
values remain blank. Synthetic inline test cases are permitted.
Verify locally imported real profiles independently against current documents.

## Tests

Run `node --test tests/flight-planning.test.cjs` (Node 18+). The tests execute
the same JS calculation library that QML imports, with only the QML-specific
pragma removed. Tests cover wind, fuel arithmetic, tank sequencing, station
and total mass limits, missing/invalid inputs and a CG interior violation.
This is not a substitute for Android compilation, device tests, AFM examples,
and independent operational validation of locally imported aircraft profiles.

## Runway performance extension (experimental)

The **Piste** tab reads takeoff and destination mass from the existing planning
calculation; for the alternate it uses the destination landing mass as a
conservative upper planning estimate. If the planning mass is missing or a
greater value is appropriate, a manual mass may be entered. A smaller manual
mass cannot silently replace the computed mass. The departure and arrival
waypoint name and field elevation may be copied when an airfield is present.
An explicit QNH import is attempted only from a valid, non-expired METAR
for the exact route airfield ICAO code; if unavailable QNH remains manual.
Pressure altitude can be calculated from entered elevation and QNH with
the standard atmosphere altimeter equation; runway weather (including wind
and gusts) and declared distances must be entered independently for each phase.
**No enroute wind or stale METAR is silently reused.** The runway inputs are
session-only, deliberately not restored on a later visit. Changes invalidate
the user's confirmation. The PDF/text draft includes each phase.

No actual aircraft-specific tables are distributed for operational planning.
The only public demonstration is D-TEST, whose anonymous reference values
exercise takeoff grid rounding and grass/safety corrections. No other aircraft
tables are embedded. For real aircraft, use locally obtained and independently
checked handbook roll and obstacle distances, with applicable corrections
already included; the generic calculator adds the user-entered safety margin.
D-TEST is never automatically associated with another aircraft.
No extrapolation beyond handbook axes. Nonzero slope, wet/soft and
undocumented surfaces, and unsupported weather require the manual mode.
Conservative grid lookup is a design choice, not a manufacturer-approved
interpolation procedure. Calculations separate original, aircraft/surface
corrected and user-safety-adjusted distances. Positive clearance is not
a go/no-go determination: TORA/TODA/LDA only; no ASDA, obstacle survey,
runway condition audit, regulatory margin validation or independent performance
approval. Weather gust input uses sustained favorable headwind but gust
magnitude for adverse tail/crosswind components. No credit for nonexistent
or unspecified operating limits. Validate all data against current AFM,
supplements, airfield information and operating conditions independently.

Run `node --test tests/flight-planning.test.cjs tests/runway-performance.test.cjs`.
The runway tests cover reference points, out-of-range refusal, mass
constraints, grass and safety corrections, tailwind/crosswind, manual data
requirements and separate declared-distance comparisons. The calculation
and device build do not establish operational suitability.

## Höhenleistung (V3)

Tab **Höhe**: Druckhöhen (ft, 1013.25 hPa) und OAT für Start/Reise/Ziel,
bestätigte maximale Planungsdruckhöhe, Datenquelle und Höhenbezug eingeben.
Die trockene ISA-Dichtehöhe wird aus Druck und absoluter Temperatur berechnet.
Manuelle Stützpunkte erlauben lineare Interpolation von TAS, Reiseverbrauch,
Steigrate und Steigverbrauch; keine Extrapolation. Steigzeit und Kraftstoff
werden in Druckhöhenintervallen von maximal 50 ft numerisch integriert, mit
linear interpolierter OAT und vollständiger Bereichsprüfung. Sinkflug verwendet
bestätigte konstante Rate und Verbrauch. Vertikale Druckhöhendifferenz ist nur
eine Näherung für geometrische Höhe. Keine Feuchte-, Gelände-, Hindernis-,
Luftraum-, Leistungsgrenzen- oder Sauerstoffprüfung.

Nur D-TEST erhält anonymisierte, nicht verifizierte Teststützpunkte.
Alle anderen Luftfahrzeuge verwenden ausschließlich lokal eingegebene
Leistungsstützpunkte; aus fehlenden Werten werden keine Kurven abgeleitet.
Aktivierung explizit, Eingaben nur für die Sitzung. Änderungen an Route,
Beladung, Leistungsdaten oder Profil verwerfen die Bestätigung. Bei aktivem
ungültigem Modell werden Strecke und Kraftstoff nicht mit alten Werten
berechnet. Das Originalprofil bleibt unverändert. PDF enthält Eingaben,
Quellen, Ergebnis und Hinweise. Die bestehende Berechnung setzt weiterhin
Reiseflug auf der gesamten Route und Steig-/Sinkzeit zusätzlich an; keine
TOC/TOD-Wegpunkte, keine Höhenwindprofile. Ergebnisse sind unabhängig gegen
gültiges AFM/STC und tatsächliche Wetter-/Betriebsbedingungen zu prüfen.

Tests: node --test tests/altitude-performance.test.cjs

## Vertikale Flugphasen und Höhenwind (V4)

Bei aktivierter Höhenleistung ist das neue Phasenmodell standardmäßig aktiv.
Steig-/Sink-TAS (horizontale Komponente, kt), Start-/Reise-/Zielwind und
Datenquelle eingeben und bestätigen. Die Steigzeit wird in 50-ft-Intervallen
aus dem V3-Modell übernommen, der Sinkflug analog zerlegt. Windvektoren werden
in den vertikalen Phasen zwischen den Endpunkten interpoliert, nicht die
Winkel. Die Steigstrecke wird vorwärts entlang der Enroute-Legs, die
Sinkstrecke rückwärts mit vorwärts gerichtetem Winddreieck berechnet.
Die verbleibende Strecke ist Reiseflug; Phasen werden an Leg-Grenzen geteilt.
Kraftstoff und Gesamtzeit enthalten jede Phase genau einmal. Das Navigationslog
zeigt abschnittsweise mittlere GS und TH des ersten Teilintervalls; kein
fortlaufender Steuerkurs. Überlappende Phasen oder nicht lösbare Winddreiecke
blockieren die Rechnung. TOC/TOD sind reine Karten-Planungsmarkierungen,
keine Routennavigationspunkte, werden bei Änderungen entfernt und können
aus dem Reiter Höhe/Ergebnis explizit angezeigt werden.

Optional können Reisewinde je Streckenabschnitt manuell gepflegt werden.
Start- und Zielwind werden separat eingegeben, Höheninterpolation wie oben.
Im manuellen Modus keine Netzwerkabfragen oder externe Übertragung der Route.
Keine Hindernis-/Gelände-/Luftraum-/Wetterfreigabe. Unabhängig prüfen.
Das V3-Additivmodell bleibt nur bei explizit deaktiviertem Phasenmodell aktiv.

Tests: node --test tests/vertical-route.test.cjs (synthetische Wetterdaten,
kein Android-Gerätetest).


## Optionaler DWD-ICON-Höhenwind (V5)

Im Reiter **Höhe** unter **Vertikale Flugphasen und Höhenwind** den Modus
„DWD ICON – Reisewind je Abschnitt“ wählen. Nach Einwilligung in der App
und explizitem Tastendruck werden die auf zwei Dezimalstellen gerundeten
Mittelpunkte von höchstens 30 Legs an Open-Meteo gesendet. Keine Live-GPS-
Position, Flugzeugdaten, Wegpunktnamen oder IDs. Die Einwilligung gilt nur
für die Sitzung. Keine Hintergrundabfragen und keine automatische Aktualisierung.
Wahl der Prognosestunde (UTC, 0–48 Stunden ab nächster voller Stunde).
DWD ICON (Modell dwd_icon_seamless), via HTTPS /v1/dwd-icon:
https://open-meteo.com/en/docs/dwd-api. Druckhöhe wird in ISA-Druck
umgerechnet, Windvektoren werden logarithmisch zwischen zwei Druckflächen
interpoliert. Nächstgelegene Modellzelle, ohne DEM-Downscaling.
Keine Extrapolation außerhalb der verfügbaren Druckflächen oder unter dem
Modellboden. Fehlende Werte, falsche Einheiten oder Zeiten, Netzwerkfehler,
Zeitüberschreitungen und abgelaufene Daten sperren die Online-Berechnung.
Start-/Zielwind bleiben manuell; die Steig-/Sinkphasen interpolieren vom/zum
Reisewind des jeweiligen Legs. Ein UTC-Prognosezeitpunkt für die gesamte
Route, kein voll raumzeitlich aufgelöstes Wetterprofil. Modellbodenprüfung
ist keine Gelände- oder Hindernisfreigabe. Daten unabhängig prüfen.

Nur Sitzungs-Cache (max. drei Stunden, spätestens eine Stunde nach
Prognosezeit); Änderungen von Route, Reiseflughöhe, Zeitwahl oder Modus
verwerfen die Prognose. Auch veröffentlichte TOC/TOD-Kartenmarkierungen
verfallen. Die manuelle Planung funktioniert weiterhin ohne Netz und ohne
Einwilligung. Quelle, Abruf-/Prognosezeit und Windwerte stehen im PDF.
Daten: DWD ICON / Open-Meteo, CC BY 4.0, interpoliert
(https://creativecommons.org/licenses/by/4.0/). Freie API ausschließlich
nichtkommerziell gemäß https://open-meteo.com/en/terms.

Tests: node --test tests/icon-wind.test.cjs (synthetische Antworten;
kein Live-Netzwerk- oder Android-Gerätetest).


## Vertikales Streckenprofil (V6)

Im Reiter **Ergebnis** unter „Vertikales Streckenprofil“ das Profil laden.
Es werden ausschließlich lokal installierte Gelände-MBTiles und die
Enroute-Luftraumpolygone verwendet; keine neue Datenübertragung.
Stichproben entlang der Routenmittellinie (nominal 0,5 NM, höchstens 500
Punkte, inklusive Wegpunktgrenzen; tatsächlicher maximaler Abstand angezeigt).
Die Fluglinie verwendet die exakten berechneten Teilphasen des Höhenflugmodells;
Druckhöhen und FL werden mit manuell eingegebenem QNH in ISA-angezeigte
Höhen umgerechnet, nicht in wahre geometrische Höhen. Kein QNH-Ersatzwert.
Geländelücken und nicht auflösbare Luftraumgrenzen werden gekennzeichnet.
Keine Korridorprüfung, keine Aktivierungsprüfung, keine automatische
Kollisionswarnung. Kartenabdeckung und Vollständigkeit sind nicht garantiert.

Manuelle Hindernisse (Distanz ab Start, Oberkante ft MSL, Name/Quelle) sind
sitzungsgebunden und werden bei Routenänderung gelöscht. Lokal vorhandene
NOTAM-OBST-Kartenbezugspunkte bis ca. 2 NM um Stichproben können als orange
Marken erscheinen (max. 100); sie sind keine bestätigten Hindernispositionen,
Höhen unbekannt, NOTAM separat lesen. Keine vollständige Hindernisdatenbank.
Berechnung nur bei Tastendruck; Änderungen der Karten verwerfen das Profil.

Tests: node --test tests/route-profile.test.cjs tests/vertical-route.test.cjs.
Vor Einsatz unabhängig mit offiziellen Flugvorbereitungsunterlagen und
am Android-Gerät prüfen. Kein Freigabe- oder Sicherheitsnachweis.


## Korridorprüfung und lokaler Hindernisimport (V7, Beta)

Im Ergebnis unter „Vorausschauende Streckenprüfung“ aktivieren. Eigene
Halbbreite (0,1–5 NM), vertikalen Prüfabstand (0–5000 ft, keine empfohlenen
oder gesetzlichen Mindestwerte), Flugdatum UTC, gültiges QNH und bestätigte
Höhenfluglinie eingeben. Streckenprofil laden, dann „Geometrische Konflikte
prüfen“. Die Funktion bleibt aus, bis sie ausdrücklich aktiviert wird.
Fünf Stichproben je Station (Mittellinie, ±50 % und ±100 % Halbbreite).
Max. 500 Stationen / 2500 Abfragen. Kein flächendeckender Korridor:
Zwischenräume, Kurven an Wegpunkten, aktuelle Kartenabdeckung und
unvollständige Höhen können nicht garantiert erfasst werden.
Für importierte Punkte wird unabhängig von den Gelände-Stichproben der
sphärische Überlappungsbereich mit jedem Streckenabschnitt ermittelt; die
niedrigste Höhe aus der berechneten Fluglinie in diesem Bereich wird mit
der Hindernisoberkante verglichen. Manuelle Hindernisse werden an ihrer
eingetragenen Routendistanz geprüft. Keine Flächen-/Linienhindernisse.
Luftraumhinweise sind rein geometrisch (auch E/G); Aktivierung, Freigabe,
NOTAM, Flugregeln und tatsächliche Höhen bleiben ungeprüft. Keine
Entwarnung, keine Live-/GPS-Kollisionswarnung, keine Navigationsführung.
QNH/ISA-Höhen sind keine wahren geometrischen Höhen. Trefferzahlen sind
Beobachtungen inklusive möglicher Mehrfachzählungen, Liste max. 40,
Puffer max. 10000 (weitere Beobachtungen gezählt und ausgewiesen).
Kartendaten-, Eingabe- und Routenänderungen verwerfen Ergebnisse;
Dateiimport ist lokal und sitzungsgebunden, keine Hintergrundübertragung.

### Amtliche Quelle und Datenrechte

DFS Geo-Daten: https://www.dfs.de/homepage/de/services/geo-daten/
Datensatzportal: https://aip.dfs.de/datasets/
DFS verweist auf unterschiedliche Nutzungsbedingungen je Datensatz.
EnrouteTB liefert **keine DFS-Daten** mit und behauptet keine Freigabe
für deren Weitergabe. Der Nutzer muss die passende Lizenz für lokalen
Einsatz prüfen, den Datensatz rechtmäßig beziehen und dessen tatsächliche
Gebietsabdeckung und Gültigkeit dokumentieren. Eine offizielle Datei
stand beim Entwickeln nicht zur Verfügung. Import und AIXM-Konverter
wurden nur mit synthetischen Testdaten geprüft. Die Quellenangaben werden
nicht authentifiziert; abgelaufene/nicht zum Flugdatum passende Daten
werden als solche beschriftet (weiterhin als Hinweise, keine Freigabe);
selbst passende Datumsangaben sind kein Vollständigkeitsnachweis.

### Konvertierung / Import

`tools/convert_obstacles.py` (Python 3, Standardbibliothek) schreibt
`enroute-obstacles-v1` JSON aus einem überprüften UTF-8-CSV mit exakt
`id,lat,lon,top_ft_msl` (WGS84 Dezimalgrad, absolute Oberkante in ft MSL,
keine AGL-Höhen). Metadaten: Quelle, Ausgabe, Gebietsabdeckung,
Lizenzangabe, gültig von/bis (UTC-Datum inklusive), Anzahl ausgeschlossener
Datensätze. Max. 60.000 Punkte / 8 MiB. Bei größerer Datei regional
eindeutig abgrenzen und Metadaten entsprechend anpassen.

Beispiel mit **Platzhaltern**, keine realen Flugdaten:

```sh
python3 tools/convert_obstacles.py eingabe.csv hindernisse.json \
  --source "QUELLE" --edition "AUSGABE" --coverage "GEBIET" \
  --license "NUTZUNGSBEDINGUNGEN" --valid-from JJJJ-MM-TT \
  --valid-through JJJJ-MM-TT
```

Optional `--input-format aixm --confirm-aixm-top-msl` für einen engen
AIXM 5.1/5.1.1-Punkt-Subset: eine BASELINE pro VerticalStructure,
explizites EPSG:4326 oder CRS84, ElevatedPoint mit MSL/EGM_96/EGM_2008
und FT/M. Vor Bestätigung anhand der gelieferten Produktspezifikation
sicherstellen, dass die Elevation die Oberkante darstellt und der
Höhenbezug geeignet ist. Keine Interpretation zeitlicher Deltas,
Linien, Flächen, fehlender CRS/Datum oder vertikaler Ausdehnung als
Oberkante. Nicht unterstützte Features/Parts verhindern standardmäßig
die Ausgabe. Nur nach fachlicher Prüfung kann mit `--allow-exclusions`
ein ausdrücklich unvollständiger Auszug erzeugt werden; Anzahl wird
übertragen. `--excluded N` dokumentiert zusätzlich bereits bei der
Quellaufbereitung ausgeschlossene Einträge. Keine Extrapolation oder
Umdeutung fehlender Datensätze. AIXM-Modell:
https://aixm.aero/sites/default/files/imce/AIXM511HTML/AIXM/Class_VerticalStructurePartGeometry.html

JSON auf das Android-Gerät kopieren, in der Prüfung lokale Nutzung
bestätigen und die Datei über den Dateiauswahldialog importieren.
Dateiauswahl/Qt-QML muss noch auf einem Android-Gerät getestet werden.
Tests: `node --test tests/route-conflicts.test.cjs tests/obstacle-converter.test.cjs`.


## Live-Konflikthinweise und Segelflugsektoren (V8, Beta)

In der bewegten Karte „Live-Hinweise AUS · Einstellungen“ öffnen.
Standardmäßig deaktiviert. Gelände, Hindernisse, Luftraum und Sprachhinweise
separat schaltbar; Luftraumklassen/-typen einzeln auswählbar. E/F/G/GLD
standardmäßig nicht ausgewählt. Einstellungen werden lokal gespeichert;
QNH ist sitzungsgebunden, muss aktuell eingegeben werden. Keine Übertragung
von Position, Kurs oder Hindernisdatei an einen Server durch dieses Modul.

Nur wenn die Karte sichtbar und die App aktiv ist. Alle fünf Sekunden
geradlinige Projektion auf GPS-Kurs mit aktueller gemeldeter Geschwindigkeit
und Vertikalgeschwindigkeit (30–120 s). Stichproben alle fünf Sekunden
(Mittellinie und links/rechts Prüfabstand; GPS-Fehler, falls vorhanden,
addiert); kein kontinuierlicher flächendeckender Korridor und kein
Kurvenmodell. Gelände und Punkt-Hindernisse werden mit GNSS-Höhe verglichen
(GNSS-Höhenfehler soweit verfügbar); Hindernisse mit sphärischer
Korridorüberschneidung aus dem gemeinsamen sitzungsgebundenen Import.
Kein vollständiger Datensatz, keine Flächen/Leitungen, keine Freigabe.
Fehlende/zu alte GPS-Daten und unplausible Druckhöhe werden nicht durch
letzte bekannte Daten ersetzt. FL in gemessener Druckhöhe; MSL/AGL-Grenzen
nur mit aktuellem manuell eingegebenem QNH (ISA-Näherung); keine GNSS-Höhe
als Luftfahrt-Druckhöhenersatz. Druckhöhenquelle nicht separat zeitlich
validierbar. Fehlende Höhen oder Grenzen ergeben ungeklärte Hinweise.
Keine Warnung ist keine Entwarnung. Die Audioausgabe ist optional,
begrenzt und kann vom Gerät oder anderen Benachrichtigungen blockiert sein.
Optische Hinweise bleiben sichtbar. Kein zertifiziertes TAWS/ACAS.

### Bestätigungen

Je konkretem Luftraum (SHA256 des vollständigen GeoJSON-Features; nicht
nur Name) „Einmal bestätigen“ oder „24 h bestätigen …“. Einmal gilt
für die aktuelle Begegnung; nach zwei vollständigen Prüfungen ohne
diesen Konflikt, bei Verlust der Prüfung/GPS oder neuem Karteninhalt
wird wieder gewarnt. 24 h gelten ab Bestätigung exakt 86.400 Sekunden
über App-Neustarts hinweg; bei Zeitrücksprung ungültig. Eine Änderung des
Features hat einen neuen Schlüssel. Bestätigte Warnungen bleiben im
Detailmenü sichtbar, können einzeln oder alle zurückgesetzt werden.
Bestätigungen lassen Kartendarstellung, Flugplanung und andere
Gelände-/Hindernis-/Luftraumhinweise unberührt. Keine Freigabe.

### Bestätigte aktivierte Segelflugsektoren

Kein verifizierter Echtzeit-Aktivierungsdienst vorhanden. Nicht allein
aus einer GLD-Geometrie, NOTAM-Bezeichnung oder Position auf Aktivierung
schließen. Nur mit aktuell bestätigter Betriebsabsprache/Freigabe
„Sektoren/Lufträume an GPS-Position laden“; konkreten GLD-Sektor und
betroffenen A–D/CTR-Luftraum wählen (Name, Kategorie, Grenzen sichtbar),
bestätigten Höhenbereich (GND, ft MSL, AGL, FL), Restdauer 1–720 Minuten
und Quelle eingeben, Zuordnung ausdrücklich bestätigen. Auswahl wird
aus einem festen Schnappschuss getroffen, nicht automatisch verschoben.
Aktivierungen bleiben nur in dieser App-Sitzung, maximal 50
Zuordnungen; jeweils widerrufbar, automatisch ablaufend. Nur die
geometrische Überschneidung einer Stichprobe innerhalb beider
identifizierter Polygone, dessen veröffentlichter und bestätigter
vertikaler Sektorgrenzen (inklusive Prüfabstand) und Zeitfenster
unterdrückt den betreffenden A–D/CTR-Hinweis. Keine Unterdrückung bei
ungeklärten Höhen, geänderten Feature-IDs, Ablauf während der
Vorhersage oder Stichproben außerhalb der Freigabe. Andere Zonen,
RMZ/TMZ, Beschränkungen, Gelände und Hindernisse unberührt. Eine separat
erteilte 24-h-Bestätigung kann den betreffenden Luftraum weiterhin
ausblenden. Bei mehreren betroffenen Zonen jede Zuordnung separat
bestätigen. Sektor selbst (GLD) ist als eigener Typ wählbar.
Die Funktion prüft nicht, ob die reale Aktivierung rechtlich wirksam ist;
kein Ersatz für Flugleiter/Tower, gültige NfL, NOTAM und Betriebsabsprache.

Tests: `node --test tests/live-conflict.test.cjs` mit synthetischen
Szenarien; einschließlich Uhr-Rücksprung, exakter 24-h-Ablauf,
unabhängiger Warnungen, begrenzter Sektorhöhen, geänderter Geometrie und
Verlassen des freigegebenen Bereichs. Android-Gerätetest, echte
Druckhöhen-/GPS-Quellen, Ton, Kartenabdeckung und tatsächlich bestätigte
Sektoraktivierung sind vor Einsatz weiter zu prüfen.

## Local aircraft profile files

In **Flugplanung → Profil**, import a versioned `.enroute-aircraft.json`
document from the system file picker, or export the active profile or all
profiles. File format: `{"format":"enroute-aircraft-profiles","version":1,"profiles":[...]}`.
Profile fields and units are those of the planning editor (kg, m, usable
litres, knots, litres/hour). A file is limited to 256 KiB and 100 profiles;
malformed fields, unknown schema versions and duplicate names inside a file
are rejected. Import previews the names and key values before changing data.
Equal names become separate copies unless replacement is explicitly chosen.
Ambiguous replacements are rejected. The complete result is saved in the
existing local settings category; imported approval flags are always cleared.
Existing saved profiles and routes are preserved. No account, server,
repository or network request is involved in this feature. Android uses the
existing native document picker and save dialog, desktop uses the existing
file dialogs; old raw JSON clipboard imports remain supported. Files contain
aircraft-specific information in plain text: use a local storage location
and share them only with intended recipients. A profile is a planning draft,
not a validated AFM or dispatch release.

## Unified aircraft library (supersedes the separate profile tab)

Flight planning now uses the current native `Navigator.aircraft`. Cruise TAS
and cruise fuel consumption come from the original native fields (m/s and
l/h in the aircraft JSON); only the additional planning data are stored in
the versioned optional `planning: {version:1,data:{...}}` extension. Existing
native aircraft files without the extension load with unknown planning data,
and are not assumed to be verified. The active aircraft is saved by Navigator;
save a snapshot explicitly to the aircraft library after editing.

**Luftfahrzeug** contains the planning editor, local file import, active
aircraft export, and full library backup. Native single aircraft JSON,
versioned library bundles and older NBG profile JSON files are supported.
Imported data are unconfirmed and go to the library without changing the
active aircraft. Different same-name entries become separate copies; use
the existing library Save dialog to explicitly replace a snapshot. Migration
copies previously saved NBG profiles to the native library on first opening
Aircraft or Flight Planning, retains the original settings as a backup,
and marks migration complete only after all copies save. An interrupted
migration can be retried. Existing native aircraft and library entries are
not overwritten. Unedited prototype defaults that were never saved are not
automatically added to the library. Select the migrated aircraft explicitly.
Switching aircraft clears flight-specific load/fuel inputs to prevent stale
values from being used on a different aircraft. Runway and altitude model
session inputs and AFM verification remain separate; this is not operational
approval. All individual aircraft documents stay local.

Local aircraft profile extensions:
- A single cruise reference point can be used only at its recorded height, with the upper point left blank. Incomplete climb or descent data remain unavailable; no invented performance.
- A complete published maximum-mass takeoff grid may explicitly opt into conservative reference selection with `reference: true` on each row. Within its axes, the unchanged row at the next higher pressure altitude and OAT and next lower headwind is offered for review; for lower mass no distance reduction is applied. No crosswind, gust, slope, other surface or out-of-range correction is inferred. Untagged rows still require exact conditions. The user must verify applicability and confirm the original handbook.
- `referenceNotes` stores historical planning values and additional sources as non-computational private documentation. Import still resets confirmation. Real aircraft profiles are local only and never included in the repository or build artifacts.
