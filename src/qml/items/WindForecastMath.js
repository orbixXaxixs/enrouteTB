// SPDX-License-Identifier: GPL-3.0-or-later
.pragma library

var levels = [1000, 975, 950, 925, 900, 850, 800, 700, 600]
var gridSize = 5
var hour = 3600

function number(value) {
    return typeof value === "number" && Number.isFinite(value)
}

function decode(raw) {
    try {
        var data = JSON.parse(raw)
        if (data.version !== 1 || !number(data.downloaded) ||
                ["icon_eu", "ecmwf_ifs025"].indexOf(data.model) < 0 ||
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

function column(location, index, feet) {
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
    for (var i = 0; i < levels.length; ++i) {
        var suffix = levels[i] + "hPa"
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
        return i < 0 ? null : column(location, i, feet)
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
    return data && data.model === "icon_eu" ? "DWD ICON-EU" : "ECMWF IFS 0.25°"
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
