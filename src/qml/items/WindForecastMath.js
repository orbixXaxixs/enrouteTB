// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

var levels = [1000, 975, 950, 925, 900, 850, 800, 700, 600, 500]
var ecmwfLevels = [1000, 925, 850, 700, 600, 500]
var gridSize = 5
var hour = 3600

function number(value) {
    return typeof value === "number" && Number.isFinite(value)
}

function decode(raw) {
    try {
        var data = JSON.parse(raw)
        if (data.version !== 1 || !number(data.downloaded) ||
                ["icon_eu", "ecmwf_ifs025", "dwd_icon_d2"].indexOf(data.model) < 0 ||
                !Array.isArray(data.grid) || data.grid.length !== 25 ||
                !Array.isArray(data.locations) || data.locations.length !== 25)
            return null
        for (var i = 0; i < 25; ++i) {
            var p = data.grid[i]
            if (!Array.isArray(p) || !number(p[0]) || !number(p[1]) ||
                    !data.locations[i] || !data.locations[i].hourly)
                return null
        }
        var dy = (data.grid[20][0] - data.grid[0][0]) / 4
        var dx = (data.grid[4][1] - data.grid[0][1]) / 4
        if (!(dy > 0) || !(dx > 0))
            return null
        for (var j = 0; j < 25; ++j) {
            if (Math.abs(data.grid[j][0] - data.grid[0][0] - Math.floor(j/5)*dy) > 0.0001 ||
                    Math.abs(data.grid[j][1] - data.grid[0][1] - (j%5)*dx) > 0.0001)
                return null
        }
        return data
    } catch (e) {
        return null
    }
}

// Meteorological FROM direction (degrees true) -> east/north motion in knots.
function vector(speed, direction) {
    if (!number(speed) || speed < 0 || !number(direction) || direction < 0 || direction > 360)
        return null
    var rad = direction * Math.PI / 180
    return {u: -speed * Math.sin(rad), v: -speed * Math.cos(rad)}
}

function polar(w) {
    if (!w) return null
    var speed = Math.hypot(w.u, w.v)
    return {speed: speed, direction: speed < 0.001 ? 0 :
            (Math.atan2(-w.u, -w.v) * 180 / Math.PI + 360) % 360}
}

function mix(a, b, t) {
    if (!a || !b || !number(t) || t < 0 || t > 1) return null
    return {u: a.u + (b.u-a.u)*t, v: a.v + (b.v-a.v)*t}
}

function column(location, index, feet, model) {
    var h = location.hourly
    var units = location.hourly_units || {}
    function read(name) {
        var values = h[name]
        return Array.isArray(values) && number(values[index]) ? values[index] : NaN
    }
    function wind(suffix) {
        if (units["wind_speed_" + suffix] !== "kn" || units["wind_direction_" + suffix] !== "°")
            return null
        return vector(read("wind_speed_" + suffix), read("wind_direction_" + suffix))
    }
    if (feet === 0) return wind("10m")
    var z = feet * 0.3048
    if (!number(location.elevation) || z < location.elevation + 10) return null
    var previous = {z: location.elevation + 10, w: wind("10m")}
    var pressureLevels = model === "icon_eu" ? levels : ecmwfLevels
    for (var i = 0; i < pressureLevels.length; ++i) {
        var suffix = pressureLevels[i] + "hPa"
        if (units["geopotential_height_" + suffix] !== "m") return null
        var height = read("geopotential_height_" + suffix)
        if (!number(height)) return null
        if (height <= location.elevation + 10) continue
        if (height <= previous.z) return null
        var current = {z: height, w: wind(suffix)}
        if (z <= height)
            return mix(previous.w, current.w, (z-previous.z)/(height-previous.z))
        previous = current
    }
    return null // no extrapolation above highest pressure surface
}

function validTime(now, leadHours) {
    return Math.floor(now/hour)*hour + leadHours*hour
}

function usable(data, now, maxAgeHours) {
    return data && number(now) && data.downloaded <= now &&
            now - data.downloaded <= maxAgeHours * hour
}

function field(data, time, feet) {
    if (!data) return []
    return data.locations.map(function(location) {
        var times = location.hourly.time
        if (!Array.isArray(times)) return null
        var i = times.indexOf(time)
        return i < 0 ? null : column(location, i, feet, data.model)
    })
}

// Bilinear interpolation of vector components; never extrapolate or fill gaps.
function sample(data, values, lat, lon) {
    if (!data || values.length !== 25 || !number(lat) || !number(lon)) return null
    var y = (lat-data.grid[0][0]) / (data.grid[20][0]-data.grid[0][0])*4
    var x = (lon-data.grid[0][1]) / (data.grid[4][1]-data.grid[0][1])*4
    if (x < 0 || x > 4 || y < 0 || y > 4) return null
    var col = Math.min(3, Math.floor(x)), row = Math.min(3, Math.floor(y))
    var i = row*gridSize+col
    return mix(mix(values[i], values[i+1], x-col),
               mix(values[i+5], values[i+6], x-col), y-row)
}

function modelName(data) {
    return data && data.model === "dwd_icon_d2" ? "DWD ICON-D2" : data && data.model === "icon_eu" ? "DWD ICON-EU" : "ECMWF IFS 0.25°"
}

function color(speed) {
    if (speed < 10) return "#2476cf"
    if (speed < 20) return "#138d81"
    if (speed < 30) return "#7a9d24"
    if (speed < 40) return "#c58a16"
    return "#cf3c59"
}


// Distance-weighted uniform wind for Enroute's existing single-wind planner.
// Coordinates must be QGeoCoordinate objects (or compatible test doubles).
function routeMean(data, values, path) {
    if (!path || path.length < 2) return null
    var u = 0, v = 0, total = 0
    var count = 0
    for (var i = 1; i < path.length; ++i) {
        var a = path[i-1], b = path[i]
        if (!a.isValid || !b.isValid) return null
        var distance = a.distanceTo(b)
        if (!number(distance)) return null
        if (distance <= 0) continue
        var bearing = a.azimuthTo(b)
        var steps = Math.max(1, Math.ceil(distance/10000))
        count += steps
        if (count > 500) return null
        // Check endpoints too, so no partly uncovered route is accepted.
        if (!sample(data,values,a.latitude,a.longitude) || !sample(data,values,b.latitude,b.longitude))
            return null
        for (var j = 0; j < steps; ++j) {
            var c = a.atDistanceAndAzimuth(distance*(j+0.5)/steps,bearing)
            var w = sample(data,values,c.latitude,c.longitude)
            if (!w) return null
            var weight = distance/steps
            u += w.u*weight
            v += w.v*weight
            total += weight
        }
    }
    return total > 0 ? polar({u:u/total,v:v/total}) : null
}


// Time interpolation in vector space, strictly within two available UTC hours.
function sampleAt(data, epoch, feet, lat, lon, cache) {
    if (!number(epoch)) return null
    var t = Math.floor(epoch/hour)*hour
    function at(utc) {
        var key = utc + ":" + feet
        if (!cache[key]) cache[key] = field(data, utc, feet)
        return sample(data, cache[key], lat, lon)
    }
    var a = at(t)
    return epoch === t ? a : mix(a, at(t+hour), (epoch-t)/hour)
}

// Track is true; u/v are wind motion toward east/north, all speeds in knots.
function triangle(w, track, tas) {
    if (!w || !number(track) || !number(tas) || tas <= 0 ||
            !number(w.u) || !number(w.v)) return null
    var a = track*Math.PI/180
    var along = w.u*Math.sin(a)+w.v*Math.cos(a)
    var cross = w.u*Math.cos(a)-w.v*Math.sin(a)
    if (Math.abs(cross) >= tas) return null
    var gs = Math.sqrt(tas*tas-cross*cross)+along
    if (gs <= 0 || !number(gs)) return null
    var correction = Math.asin(-cross/tas)*180/Math.PI
    return {gs:gs, heading:(track+correction+360)%360, correction:correction}
}

function planRoute(data, path, departure, feet, overrides, tas, fuelLPH, now) {
    function fail(reason, leg) { return {ok:false, reason:reason, leg:leg} }
    // A planning calculation is tied to the selected forecast and departure,
    // not to the moving wall clock. Actual forecast time/area coverage is
    // checked at every sample below. Age is reported separately, not erased.
    if (!data || !number(data.downloaded)) return fail("stale",0)
    if (!path || path.length < 2) return fail("route",0)
    if (!number(departure) || departure<=0) return fail("departure",0)
    if (!number(tas) || tas <= 0) return fail("tas",0)
    var rows=[], elapsed=0, cache={}, count=0
    for (var i=1;i<path.length;i++) {
        var a=path[i-1], b=path[i]
        var altitude = overrides && Object.prototype.hasOwnProperty.call(overrides,i-1) ? overrides[i-1] : feet
        if (!number(altitude) || altitude <= 0 || altitude > 15000) return fail("altitude",i)
        if (!a.isValid || !b.isValid) return fail("route",i)
        var distance=a.distanceTo(b), track=a.azimuthTo(b)
        if (!number(distance) || distance <= 0 || !number(track)) return fail("route",i)
        var steps=Math.max(1,Math.ceil(distance/10000)), nm=distance/1852/steps
        count+=steps
        if (count>500) return fail("limit",i)
        var start=departure+elapsed, legSeconds=0, sumU=0, sumV=0, headingX=0, headingY=0
        if (!sampleAt(data,start,altitude,a.latitude,a.longitude,cache)) return fail("coverage",i)
        for (var j=0;j<steps;j++) {
            var c=a.atDistanceAndAzimuth(distance*(j+0.5)/steps,track)
            var end=a.atDistanceAndAzimuth(distance*(j+1)/steps,track)
            // Local great-circle tangent, not the initial bearing of a long leg.
            var localTrack=c.azimuthTo(end)
            var seconds=nm/tas*hour, solution=null, w=null, converged=false
            for (var iteration=0;iteration<12;iteration++) {
                w=sampleAt(data,start+legSeconds+seconds/2,altitude,c.latitude,c.longitude,cache)
                if (!w) return fail("coverage",i)
                solution=triangle(w,localTrack,tas)
                if (!solution) return fail("wind",i)
                var next=nm/solution.gs*hour
                if (Math.abs(next-seconds)<0.5) { seconds=next; converged=true; break }
                seconds=next
            }
            if (!converged) return fail("convergence",i)
            legSeconds+=seconds
            if (!sampleAt(data,start+legSeconds,altitude,end.latitude,end.longitude,cache))
                return fail("coverage",i)
            sumU+=w.u; sumV+=w.v
            headingX+=Math.sin(solution.heading*Math.PI/180)
            headingY+=Math.cos(solution.heading*Math.PI/180)
        }
        elapsed+=legSeconds
        var wind=polar({u:sumU/steps,v:sumV/steps})
        rows.push({leg:i,altitude:altitude,departure:start,arrival:departure+elapsed,
                   minutes:legSeconds/60,distanceNM:distance/1852,
                   gs:distance/1852/(legSeconds/hour),heading:(Math.atan2(headingX,headingY)*180/Math.PI+360)%360,
                   wind:wind,fuelL:number(fuelLPH)&&fuelLPH>=0?fuelLPH*legSeconds/hour:null})
    }
    return {ok:true, rows:rows, minutes:elapsed/60, arrival:departure+elapsed,
            fuelL:number(fuelLPH)&&fuelLPH>=0?fuelLPH*elapsed/hour:null}
}

// These are display/briefing warnings, not triggers for a network request
// or invalidation of the previously calculated planning draft.
function planningWarnings(data, departure, now) {
    var warnings=[]
    if (!data || !number(data.downloaded) || !number(now)) return warnings
    if (!usable(data,now,3)) warnings.push("stale")
    if (number(departure) && departure<now-60) warnings.push("past")
    return warnings
}
function planningWarningText(code) {
    return code==="stale"?"Winddaten älter als 3 Stunden oder Abrufzeit ungültig. Nur gespeicherter Entwurf – vor dem Flug aktualisieren.":
           code==="past"?"Geplante Abflugzeit liegt zurück. Entwurf bleibt erhalten – Abflugzeit vor dem Flug prüfen.":""
}
function routeKey(path) {
    return path&&path.length>=2?JSON.stringify(Array.from(path).map(c=>[c.latitude,c.longitude])):""
}
// Bounding grid for all waypoints. The existing provider downloads a 5x5 grid.
// Round the bounding centre, limit coverage and refuse oversized/polar routes.
function requestArea(path) {
    if(!path||path.length<2)return null
    var lats=[],lons=[]
    for(var c of path){if(!c.isValid||!Number.isFinite(c.latitude)||!Number.isFinite(c.longitude))return null;lats.push(c.latitude);lons.push(c.longitude)}
    var lat=Math.round((Math.min(...lats)+Math.max(...lats))*50)/100
    var lon=Math.round((Math.min(...lons)+Math.max(...lons))*50)/100
    var spread=Math.max(...lats.map(x=>Math.abs(x-lat)),...lons.map(x=>Math.abs(x-lon)))
    var spacing=Math.max(0.1,Math.ceil((spread/2+0.1)*10)/10)
    if(spacing>4||Math.abs(lat)+2*spacing>80||Math.abs(lon)+2*spacing>180)return null
    return {lat:lat,lon:lon,spacing:spacing}
}
function localDeparture(date,time) {
    var a=/^(\d{2})\.(\d{2})\.(\d{4})$/.exec(date),b=/^(\d{2}):(\d{2})$/.exec(time)
    if(!a||!b)return NaN
    var d=new Date(+a[3],+a[2]-1,+a[1],+b[1],+b[2],0,0)
    if(d.getFullYear()!==+a[3]||d.getMonth()!==+a[2]-1||d.getDate()!==+a[1]||d.getHours()!==+b[1]||d.getMinutes()!==+b[2])return NaN
    return d.getTime()/1000
}
function errorText(reason) {
    return ({stale:"Winddaten fehlen oder sind abgelaufen.",route:"Route mit mindestens zwei Wegpunkten erforderlich.",
        departure:"Abflugzeit prüfen (innerhalb der Vorhersage).",tas:"Reisegeschwindigkeit im Flugzeugprofil fehlt.",
        altitude:"Flughöhe außerhalb der unterstützten Daten.",coverage:"Windvorhersage deckt Route, Höhe oder Zeit nicht vollständig ab.",
        wind:"Winddreieck nicht lösbar.",convergence:"Flugzeitberechnung nicht konvergiert.",limit:"Route überschreitet die Berechnungsgrenze."})[reason]||"Windberechnung nicht vollständig."
}

function germanProviderStatus(status) {
    var s=String(status||"")
    if(s.indexOf("Cached forecast")===0)return "Gespeicherte Vorhersage – Alter und Gültigkeit prüfen.";
    if(s.indexOf("Forecast downloaded")===0)return s.indexOf("cache not saved")>=0?"Winddaten geladen – Offline-Cache nicht gespeichert.":"Winddaten geladen."
    if(s.indexOf("Downloading forecast")===0)return "Winddaten werden geladen…"
    if(s.indexOf("Wait one minute")===0)return "Bitte eine Minute bis zum nächsten Abruf warten."
    if(s.indexOf("Forecast cache cleared")===0)return "Winddaten-Cache geleert."
    if(s.indexOf("Unsupported forecast")===0)return "Vorhersagegebiet oder Modell nicht unterstützt."
    if(s.indexOf("ICON-D2")===0)return "ICON-D2: regionales Gebiet wählen oder ICON-EU verwenden."
    if(s.indexOf("Invalid forecast")===0||s.indexOf("Incomplete")===0||s.indexOf("Missing forecast")===0||s.indexOf("Forecast response")===0)
        return "Vorhersage unvollständig oder ungültig. Vorhandener Cache unverändert."
    if(s.indexOf("Forecast download failed")===0)return "Windabruf fehlgeschlagen – bisheriger Cache unverändert. "+s.slice("Forecast download failed".length)
    if(s.indexOf("Forecast network error")===0)return "Netzwerkfehler beim Windabruf – bisheriger Cache unverändert."
    return s
}



// Temperature from the same UTC/grid/height forecast; unknown units, missing
// samples or extrapolation return NaN. feet=0 explicitly means model 2 m AGL.
function temperatureColumn(location,index,feet,model) {
    var units=location.hourly_units||{},h=location.hourly
    function read(name,unit){return units[name]===unit&&Array.isArray(h[name])&&number(h[name][index])?h[name][index]:NaN}
    var surface=read("temperature_2m","°C")
    if(feet===0)return surface
    var z=feet*0.3048,base=location.elevation+2
    if(!number(base)||z<base)return NaN
    var prev={z:base,t:surface}
    var lev=model==="icon_eu"?levels:ecmwfLevels
    for(var l of lev){
        var suffix=l+"hPa",height=read("geopotential_height_"+suffix,"m")
        if(!number(height))return NaN
        if(height<=base)continue
        if(height<=prev.z)return NaN
        var t=read("temperature_"+suffix,"°C")
        if(z<=height)return number(t)&&number(prev.t)?prev.t+(t-prev.t)*(z-prev.z)/(height-prev.z):NaN
        prev={z:height,t:t}
    }
    return NaN
}
function temperatureAt(data,epoch,feet,lat,lon){
    if(!data||!number(epoch)||!number(feet)||feet<0)return NaN
    var t=Math.floor(epoch/hour)*hour
    function at(utc){
        var values=data.locations.map(l=>{
            var i=Array.isArray(l.hourly.time)?l.hourly.time.indexOf(utc):-1,v=i<0?NaN:temperatureColumn(l,i,feet,data.model)
            return number(v)?{u:v,v:0}:null
        })
        return sample(data,values,lat,lon)
    }
    var a=at(t),w=epoch===t?a:mix(a,at(t+hour),(epoch-t)/hour)
    return w?w.u:NaN
}
