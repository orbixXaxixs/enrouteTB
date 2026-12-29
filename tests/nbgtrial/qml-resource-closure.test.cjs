const test=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path");
const root=path.resolve(__dirname,"../..","src");
const cmake=fs.readFileSync(path.join(root,"CMakeLists.txt"),"utf8");
const manifest=new Set(Array.from(cmake.matchAll(/^\s*(qml\/[^\s]+\.(?:qml|js))\s*$/gm),m=>m[1]));
test("every registered planner QML/JS relative script import is embedded in the application resources",()=>{
    const checked=new Set(),pending=[...manifest].filter(p=>p.startsWith("qml/pages/nbgtrial/")||p==="qml/pages/FlightPlanningPage.qml");
    assert.ok(pending.includes("qml/pages/nbgtrial/TrialRunwayDialog.qml"));
    assert.ok(pending.includes("qml/pages/nbgtrial/RunwayReference.js"));
    while(pending.length){
        const p=pending.pop();
        if(checked.has(p))continue;
        checked.add(p);
        const source=fs.readFileSync(path.join(root,p),"utf8");
        for(const m of source.matchAll(/^\s*\.?import\s+["']([^"']+\.js)["']/gm)){
            const dep=path.posix.normalize(path.posix.join(path.posix.dirname(p),m[1]));
            assert.ok(manifest.has(dep),p+" imports "+dep+" but that dependency is missing from CMake QML_FILES");
            pending.push(dep);
        }
    }
    assert.ok(checked.size>=15,"Expected complete planner resource set");
});
