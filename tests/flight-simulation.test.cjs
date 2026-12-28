// SPDX-License-Identifier: GPL-3.0-or-later
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path')
const assert=require('node:assert/strict'),test=require('node:test')
const S=vm.createContext({})
vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/FlightSimulationMath.js'),'utf8').replace(/^\.pragma library\s*/,''),S)
const b=(time,lat='5118000',lng='00654000',valid='A',baro='00100',gps='00110')=>'B'+time+lat+'N'+lng+'E'+valid+baro+gps
test('strict B-record parsing, midnight, separate altitudes, validity and gap',()=>{
    let p=S.parse(['HFDTE241225','HFALGALTGPS:WGS84 ELLIPSOID',b('235958'),b('235959','5118001'),b('000000','5118002','00654000','V'),b('000001'),b('000015'),b('000016','5118001')].join('\n'))
    assert.equal(p.fixes.length,6);assert.equal(p.invalid,1);assert.equal(p.datum,'WGS84 ELLIPSOID')
    assert.equal(p.fixes[2].t-p.fixes[1].t,1000);assert.ok(Number.isNaN(p.fixes[2].gps))
    assert.ok(p.fixes[1].speed>0);assert.equal(p.fixes[3].speed,undefined);assert.equal(p.fixes[4].speed,undefined)
    assert.equal(p.fixes[0].gps,110/.3048);assert.equal(p.fixes[0].baro,100/.3048)
})
test('date and time invalidity errors, no header or fake EOF fixes',()=>{
    assert.ok(S.parse([b('120000'),b('120001')].join('\n')).error)
    assert.ok(S.parse(['HFDTE310225',b('120000'),b('120001')].join('\n')).error)
    assert.ok(S.parse(['HFDTE241225',b('120010'),b('120009')].join('\n')).error)
    assert.equal(S.parse(['HFDTE241225',b('120000'),b('120001')].join('\n')).fixes.length,2)
})
test('negative altitude and duplicate/malformed records',()=>{
    let p=S.parse(['HFDTE241225',b('120000','5118000','00654000','A','-0001','-0002'),b('120000'),b('120001','5160000'),b('120002')].join('\n'))
    assert.equal(p.fixes.length,2);assert.equal(p.malformed,2);assert.equal(p.fixes[0].gps,-2/.3048)
})
test('synthetic powered-flight recording has touch-and-go, go-around and full stop segments',()=>{
    let p=S.synthetic(),a=p.fixes
    assert.ok(a.every((f,i)=>f.valid&&(!i||f.t-a[i-1].t===1000)))
    assert.ok(a.some(f=>f.gps<=550&&f.speed===40))
    assert.ok(a.some(f=>f.gps<=550&&f.speed===75))
    assert.ok(a.slice(-75).every(f=>f.speed===0&&f.gps===500))
})
