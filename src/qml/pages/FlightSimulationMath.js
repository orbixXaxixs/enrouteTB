.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// IGC B-record replay. Never sends a position to the real GPS provider.
function parse(text){
    if(typeof text!=="string"||text.length>8*1024*1024)return {error:"Datei zu groß/ungültig"}
    var day=NaN,last=-1,fixes=[],invalid=0,malformed=0,datum="unknown"
    for(var line of text.split(/\r?\n/)){
        if(/^H[FP]ALGALTGPS:/i.test(line))datum=line.slice(line.indexOf(":")+1).trim().slice(0,80)
        var d=line.match(/^H[FP]DTE(?:\s*DATE:)?(\d{2})(\d{2})(\d{2})(?:,|$)/)
        if(d){
            if(fixes.length)return {error:"Datumswechsel im Header nach Fix"}
            var y=2000+Number(d[3]);if(y>2090)y-=100
            var date=new Date(Date.UTC(y,Number(d[2])-1,Number(d[1])))
            if(date.getUTCDate()!==Number(d[1])||date.getUTCMonth()!==Number(d[2])-1)return {error:"Ungültiges Datum"}
            day=date.getTime()
        }
        if(line[0]!=="B")continue
        var b=line.match(/^B(\d{2})(\d{2})(\d{2})(\d{2})(\d{5})([NS])(\d{3})(\d{5})([EW])([AV])(-\d{4}|\d{5})(-\d{4}|\d{5})/)
        if(!b){malformed++;continue}
        if(!Number.isFinite(day))return {error:"IGC-Datum fehlt"}
        var h=Number(b[1]),m=Number(b[2]),s=Number(b[3]),lat=Number(b[4])+Number(b[5])/60000,lon=Number(b[7])+Number(b[8])/60000
        if(h>23||m>59||s>59||Number(b[5])>=60000||Number(b[8])>=60000||lat>90||lon>180){malformed++;continue}
        var sec=h*3600+m*60+s
        if(last>=0&&sec<last){
            if(last>=22*3600&&sec<2*3600)day+=86400000
            else return {error:"Zeitfolge im IGC ungültig"}
        }
        if(sec===last){malformed++;continue}
        last=sec
        var valid=b[10]==="A";if(!valid)invalid++
        fixes.push({t:day+sec*1000,lat:lat*(b[6]==="S"?-1:1),lon:lon*(b[9]==="W"?-1:1),
            valid:valid,gps:valid?Number(b[12])/0.3048:NaN,baro:valid?Number(b[11])/0.3048:NaN})
        if(fixes.length>100000||fixes[fixes.length-1].t-fixes[0].t>48*3600000)return {error:"IGC zu lang"}
    }
    if(fixes.length<2||!fixes.some(f=>f.valid))return {error:"Zu wenige gültige Fixes"}
    for(var i=1;i<fixes.length;i++){
        var a=fixes[i-1],b=fixes[i],dt=(b.t-a.t)/1000
        if(!a.valid||!b.valid||dt<=0||dt>10)continue
        var r=Math.PI/180,p=a.lat*r,q=b.lat*r,dl=(b.lon-a.lon)*r
        var x=Math.sin((q-p)/2)**2+Math.cos(p)*Math.cos(q)*Math.sin(dl/2)**2
        var dist=2*6371008.8*Math.asin(Math.sqrt(Math.min(1,x)))
        var speed=dist/dt*3600/1852
        if(speed>400)continue
        b.speed=speed;b.track=(Math.atan2(Math.sin(dl)*Math.cos(q),Math.cos(p)*Math.sin(q)-Math.sin(p)*Math.cos(q)*Math.cos(dl))/r+360)%360
        b.vs=(b.gps-a.gps)*60/dt
    }
    return {fixes:fixes,invalid:invalid,malformed:malformed,datum:datum}
}

// Constructed motor-flight test (not a recording or a real navigation route).
// Includes a low-speed touch-and-go, a go-around without slow evidence,
// then a full stop lasting more than 60 seconds.
function synthetic(){
    var fixes=[],t=Date.UTC(2026,0,1,12),lat=51.3,lon=6.9
    function phase(duration,speed,alt0,alt1,track){
        for(var i=0;i<duration;i++){
            var h=alt0+(alt1-alt0)*i/Math.max(1,duration-1)
            var bearing=track*Math.PI/180,dist=speed*1852/3600
            lat+=dist*Math.cos(bearing)/111195;lon+=dist*Math.sin(bearing)/(111195*Math.cos(lat*Math.PI/180))
            fixes.push({t:t,lat:lat,lon:lon,valid:true,gps:h,baro:h,speed:speed,track:track,vs:(alt1-alt0)*60/Math.max(1,duration-1)})
            t+=1000
        }
    }
    phase(10,0,500,500,90);phase(20,65,500,850,90);phase(20,80,850,850,180)
    phase(20,70,850,550,270);phase(8,40,550,500,270);phase(20,65,500,850,0)
    phase(20,80,850,850,90);phase(20,75,850,550,180);phase(10,75,550,850,180)
    phase(15,80,850,850,270);phase(25,65,850,500,0);phase(75,0,500,500,0)
    return {fixes:fixes,invalid:0,malformed:0,datum:"synthetic MSL"}
}
