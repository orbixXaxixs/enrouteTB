// SPDX-License-Identifier: GPL-3.0-or-later
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const cp = require('node:child_process');
const root = path.resolve(__dirname, '..');

test('OPERA radar palette, age rules and history limits (native host test)', () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'opera-radar-'));
    try {
        const exe = path.join(dir, process.platform === 'win32' ? 'radar.exe' : 'radar');
        const compiler = process.env.CXX || 'g++';
        assert.doesNotThrow(() => cp.execFileSync(compiler, [
            '-std=c++17', '-Wall', '-Wextra', '-I'+path.join(root, 'src'),
            path.join(root, 'tests/tst_OperaRadarHistory.cpp'), '-o', exe
        ], {stdio: 'pipe'}));
        assert.match(cp.execFileSync(exe, {encoding: 'utf8'}), /tests passed/);
    } finally { fs.rmSync(dir, {recursive: true, force: true}); }
});

test('native radar lies below the first aviation layer, with fixed decoder bounds', () => {
    const qml = fs.readFileSync(path.join(root,'src/qml/items/FlightMap.qml'),'utf8');
    assert.ok(qml.indexOf('styleId: "nbg-weather-radar-layer"') < qml.indexOf('styleId: "FIS"'));
    assert.match(qml, /coordinates: \[\[-25,73\],\[45,73\],\[45,28\],\[-25,28\]\]/);
    assert.ok(qml.indexOf('styleId: "nbg-dwd-radar-layer"') < qml.indexOf('styleId: "FIS"'));
    assert.match(qml, /coordinates: \[\[0,57\],\[20,57\],\[20,44\],\[0,44\]\]/);
    assert.match(qml, /radarVisible && !flightMap\.rasterActive/);
    assert.match(qml, /"raster-resampling": "linear"/);
    const provider = fs.readFileSync(path.join(root,"src/weather/OperaRadarProvider.cpp"),"utf8");
    assert.match(provider, /opera-direct-v3/);
    assert.match(provider, /radar-dwd-ry-v1/);
    assert.match(provider, /raa01-ry_10000-/);
    assert.match(provider, /m_ecoMode\?Opera::ecoResolution:Opera::detailedResolution/);
    const overlay = fs.readFileSync(path.join(root,'src/qml/items/OperaRadarOverlay.qml'),'utf8');
    assert.match(overlay, /now-OperaRadarProvider\.observed <= OperaRadarProvider\.currentMaxAge/);
    assert.match(overlay, /now-selected <= 3600/);
    assert.match(overlay, /Qt\.ApplicationActive/);
    assert.doesNotMatch(overlay, /\bImage\s*\{/);
});
