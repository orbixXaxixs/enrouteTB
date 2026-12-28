// SPDX-License-Identifier: GPL-3.0-or-later
#include "weather/OperaProjection.h"
#include <cassert>
#include <cmath>
#include <iostream>

int main(){
    using namespace Weather::Opera;
    // Independent PROJ WGS84 reference coordinates.
    Projection p; p.x0=1950000;p.y0=-2100000;
    const auto check=[&](double lat,double lon,double x,double y){
        const auto xy=p.forward(lat,lon);
        assert(std::abs(xy.first-x)<0.02&&std::abs(xy.second-y)<0.02);
    };
    check(55,10,1950000,-2100000);
    check(51.4,6.97,1739116.7270477957,-2496082.920513828);
    check(32,-15,-412230.43006874574,-4241588.144092673);
    check(70,30,2707283.288259022,-319041.7464096742);
    check(73,45,3045238.7274305276,195985.98445443204);
    for(double lat:{28.0,51.4,73.0})
        assert(std::abs(inverseMercatorY(mercatorY(lat))-lat)<1e-10);
    assert(!std::isfinite(p.forward(100,0).first));
    // Published DWD WGS84 grid corners (outer metadata coordinates).
    p.stereographic=true; p.lat0=90; p.latTs=60; p.lon0=10;
    p.x0=543196.83521776402; p.y0=3622588.8619310018;
    const auto dwdCheck=[&](double lat,double lon,double x,double y){
        const auto xy=p.forward(lat,lon);
        assert(std::abs(xy.first-x)<1 && std::abs(xy.second-y)<1);
    };
    dwdCheck(45.69642538,3.566994635,-500,-1199500);
    dwdCheck(45.68460578,16.58086935,1099500,-1199500);
    dwdCheck(55.86208711,1.46330151,-500,500);
    dwdCheck(55.84543856,18.73161645,1099500,500);
    std::cout<<"OPERA projection: independent PROJ reference checks passed\n";
}
