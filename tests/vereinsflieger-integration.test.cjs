// SPDX-License-Identifier: GPL-3.0-or-later
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const read = p => fs.readFileSync(path.join(root,p),'utf8');

test('Vereinsflieger upload is enabled for normal NBG builds and explicitly opted-in manual-device tests only', () => {
    const cmake = read('src/CMakeLists.txt');
    assert.match(cmake, /if\(NOT "\$ENV\{ENROUTE_ANDROID_TEST_BUILD\}" STREQUAL "1" OR "\$ENV\{ENROUTE_VF_MANUAL_TEST_UPLOAD\}" STREQUAL "1"\)\s*(?:#[^\n]*\n\s*)*add_compile_definitions\(ENROUTE_VF_UPLOAD_ENABLED\)\s*endif\(\)/);
    assert.equal((cmake.match(/add_compile_definitions\(ENROUTE_VF_UPLOAD_ENABLED\)/g) || []).length, 1, 'no unconditional upload enablement');
    const manual = read('.github/workflows/android-niederberg-test.yml');
    const emulator = read('.github/workflows/android-nbg-emulator.yml');
    assert.match(manual, /^\s*ENROUTE_ANDROID_TEST_BUILD: '1'\s*$/m);
    assert.match(manual, /^\s*ENROUTE_VF_MANUAL_TEST_UPLOAD: '1'\s*$/m);
    assert.match(emulator, /^\s*ENROUTE_ANDROID_TEST_BUILD: '1'\s*$/m);
    assert.doesNotMatch(emulator, /ENROUTE_VF_MANUAL_TEST_UPLOAD/, 'automated emulator must remain read-only');
    assert.match(read('src/flightlog/VereinsfliegerClient.cpp'), /#ifdef ENROUTE_VF_UPLOAD_ENABLED\s+false\s+#else\s+true/);
    const page = read('src/qml/pages/FlightLogPage.qml');
    assert.match(page, /Vereinsflieger-Einstellungen/);
    assert.doesNotMatch(page, /Sendetest|Vorprüfung \(ohne Übertragung\)/);
    assert.match(page, /Vereinsflieger: Meine Flüge importieren/);
    assert.match(page, /Vereinsflieger: Flug übertragen/);
    assert.match(page, /Flugweg wiedergeben/);
    assert.match(page, /Flugsimulator/);
    assert.match(read('src/flightlog/VereinsfliegerClient.cpp'), /u"meiersberg"_s, u"Meiersberg"_s/);
});

test('credentials are stored in a private Android Keystore encrypted file; UI owns no persistent secrets', () => {
    const java = read('src/android/src/de/akaflieg_freiburg/enroute/MobileAdaptor.java');
    assert.match(java, /AndroidKeyStore/);
    assert.match(java, /AES\/GCM\/NoPadding/);
    assert.match(java, /getNoBackupFilesDir/);
    assert.match(java, /setRandomizedEncryptionRequired\(true\)/);
    assert.match(java, /AtomicFile/);
    assert.match(java, /deleteEntry\(VF_KEY\)/);
    const settings = read('src/qml/pages/VereinsfliegerSettingsPage.qml');
    assert.match(settings, /vfClient.configure/);
    assert.match(settings, /vfClient.disconnectProfile/);
    assert.match(settings, /onProfileSaved/);
    assert.doesNotMatch(settings, /Settings\s*\{/);
    const page = read('src/qml/pages/FlightLogPage.qml');
    assert.match(page, /vfClient.ensureConnected/);
    assert.match(page, /vfClient\.submitFlight\(c.flight, c.charge, c.omit, true\)/);
    assert.match(page, /vfClient.transferStatus/);
    assert.doesNotMatch(page, /id: vfPassword|id: vfAppKey/);
});

// Regression guards for the two Android compiler failures in builds 28/29.
test('no Qt slots macro collision in DWD radar and no semicolon after QML validator object', () => {
    const radar = read('src/weather/OperaRadarProvider.cpp');
    assert.doesNotMatch(radar, /\b(?:int|auto)\s+slots\b/);
    assert.match(radar, /const int frameCount=m_history\?Opera::History::dwdHistoryCandidates:4;/);
    const settings = read('src/qml/pages/VereinsfliegerSettingsPage.qml');
    assert.match(settings, /validator:\s*IntValidator\s*\{/);
    assert.doesNotMatch(settings, /validator:\s*IntValidator\s*\{[^}]*\}\s*;/);
});

test('inline upload confirmation calls the client exactly once, or displays an explicit reason', () => {
    const page = read('src/qml/pages/FlightLogPage.qml');
    assert.doesNotMatch(page, /id: vfSendConfirm/);
    const match = page.match(/text: qsTr\("Jetzt verbindlich übertragen"\)[\s\S]*?onClicked: \{([\s\S]*?)\n                            \}\n                        \}/);
    assert.ok(match, 'final explicit confirmation handler exists');
    const click = new Function('vereinsfliegerDialog','confirmTransfer','vfClient','chargeMode','omitMeters','qsTr', match[1]);
    const flight = {uuid:'synthetic',departure:'MEIERSBERG',arrival:'EDTL',launch:'self'};
    function trial(overrides = {}) {
        const calls = [];
        const dialog = {selectedDraft: flight, pendingConfirmation:{flight:{...flight},club:23,account:'Test Pilot',departureName:'Meiersberg',arrivalName:'EDTL',charge:2,omit:false},confirmationError:''};
        const consent = {checked:true};
        const client = {connected:true,busy:false,readOnly:false,configured:true,clubId:23,accountName:'Test Pilot',
            mappedAirfield: s => s === 'MEIERSBERG' ? 'Meiersberg' : s, transferStatus:()=>'', submitFlight:(...args)=>calls.push(args), ...overrides};
        click(dialog,consent,client,{currentIndex:2},{checked:false},s=>s);
        return {calls,dialog,consent};
    }
    const ok = trial();
    assert.deepEqual(ok.calls, [[flight,2,false,true]]);
    assert.equal(ok.dialog.pendingConfirmation,null);
    assert.equal(ok.consent.checked,false);
    for (const change of [{connected:false},{clubId:24},{accountName:'Other Pilot'},{transferStatus:()=> 'pending'},{busy:true}]) {
        const failure = trial(change);
        assert.equal(failure.calls.length,0);
        assert.match(failure.dialog.confirmationError,/Nicht übertragen/);
    }
    assert.match(page, /BusyIndicator\s*\{/);
});
