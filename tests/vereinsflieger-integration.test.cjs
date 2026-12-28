// SPDX-License-Identifier: GPL-3.0-or-later
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const read = p => fs.readFileSync(path.join(root,p),'utf8');

test('normal NBG Android build explicitly enables Vereinsflieger upload, not temporary test build', () => {
    const cmake = read('src/CMakeLists.txt');
    assert.match(cmake, /if\("\$ENV\{ENROUTE_ANDROID_TEST_BUILD\}" STREQUAL "1"\)[\s\S]*?else\(\)[\s\S]*?add_compile_definitions\(ENROUTE_VF_UPLOAD_ENABLED\)[\s\S]*?endif\(\)/);
    assert.match(read('src/flightlog/VereinsfliegerClient.cpp'), /#ifdef ENROUTE_VF_UPLOAD_ENABLED\s+false\s+#else\s+true/);
    const page = read('src/qml/pages/FlightLogPage.qml');
    assert.match(page, /Vereinsflieger-Integration aktivieren/);
    assert.match(page, /Vereinsflieger: Meine Flüge importieren/);
    assert.match(page, /Vereinsflieger: Flug übertragen/);
    assert.match(page, /Flugweg wiedergeben/);
    assert.match(page, /Flugsimulator/);
    assert.match(read('src/flightlog/VereinsfliegerClient.cpp'), /u"meiersberg"_s, u"Meiersberg"_s/);
});
