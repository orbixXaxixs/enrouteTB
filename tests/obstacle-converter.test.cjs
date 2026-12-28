// SPDX-License-Identifier: GPL-3.0-or-later
const test=require('node:test'),assert=require('node:assert/strict')
const fs=require('node:fs'),os=require('node:os'),path=require('node:path')
const {spawnSync}=require('node:child_process')
const script=path.join(__dirname,'../tools/convert_obstacles.py')
const meta=['--source','synthetic','--edition','fixture','--coverage','test','--license','test','--valid-from','2026-01-01','--valid-through','2026-12-31']
function convert(t,content,options=[]){
    const dir=fs.mkdtempSync(path.join(os.tmpdir(),'obstacles-'))
    t.after(()=>fs.rmSync(dir,{recursive:true,force:true}))
    const input=path.join(dir,'source'),out=path.join(dir,'result.json')
    fs.writeFileSync(input,content)
    const proc=spawnSync(process.env.PYTHON||'python3',[script,input,out,...meta,...options],{encoding:'utf8'})
    assert.ifError(proc.error)
    return {proc,data:fs.existsSync(out)?JSON.parse(fs.readFileSync(out,'utf8')):null}
}
test('CSV conversion and invalid input rejection',t=>{
    let x=convert(t,'id,lat,lon,top_ft_msl\na,51.3,6.9,1000\n')
    assert.equal(x.proc.status,0,x.proc.stderr);assert.equal(x.data.points[0].topFtMSL,1000)
    x=convert(t,'id,lat,lon,top_ft_msl\na,51.3,6.9,NaN\n')
    assert.notEqual(x.proc.status,0);assert.equal(x.data,null)
})
const xml=(extra='',datum='MSL')=>`<root xmlns:a="http://www.aixm.aero/schema/5.1.1" xmlns:g="http://www.opengis.net/gml/3.2"><a:VerticalStructure g:id="one"><a:timeSlice><a:VerticalStructureTimeSlice><a:interpretation>BASELINE</a:interpretation><a:part><a:VerticalStructurePart><a:horizontalProjection><a:VerticalStructurePartGeometry><a:location><a:ElevatedPoint srsName="urn:ogc:def:crs:EPSG::4326"><g:pos>51.3 6.9</g:pos><a:elevation uom="M">304.8</a:elevation><a:verticalDatum>${datum}</a:verticalDatum></a:ElevatedPoint></a:location></a:VerticalStructurePartGeometry></a:horizontalProjection></a:VerticalStructurePart></a:part>${extra}</a:VerticalStructureTimeSlice></a:timeSlice></a:VerticalStructure></root>`
test('AIXM point conversion, missing source confirmation and partial data',t=>{
    let x=convert(t,xml(),['--input-format','aixm','--confirm-aixm-top-msl'])
    assert.equal(x.proc.status,0,x.proc.stderr);assert.equal(x.data.points[0].lat,51.3);assert.equal(x.data.points[0].lon,6.9);assert.equal(x.data.points[0].topFtMSL,1000)
    x=convert(t,xml(),['--input-format','aixm']);assert.notEqual(x.proc.status,0)
    let extra='<a:part><a:VerticalStructurePart><a:horizontalProjection/></a:VerticalStructurePart></a:part>'
    x=convert(t,xml(extra),['--input-format','aixm','--confirm-aixm-top-msl']);assert.notEqual(x.proc.status,0)
    x=convert(t,xml(extra),['--input-format','aixm','--confirm-aixm-top-msl','--allow-exclusions']); assert.equal(x.proc.status,0,x.proc.stderr);assert.equal(x.data.excluded,1)
    x=convert(t,xml('','UNKNOWN'),['--input-format','aixm','--confirm-aixm-top-msl']);assert.notEqual(x.proc.status,0)
})
