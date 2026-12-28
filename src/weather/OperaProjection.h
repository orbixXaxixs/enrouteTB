// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <cmath>
#include <numbers>
#include <utility>
#include <limits>

namespace Weather::Opera {
// Oblique ellipsoidal Lambert azimuthal equal-area (Snyder, 1987).
// Metadata and all four corners must be validated before using this projection.
struct Projection {
    double lat0=55, lon0=10, x0=0, y0=0;
    double a=6378137, b=6356752.314245179;
    bool stereographic=false;
    double latTs=60;
    static constexpr double rad=std::numbers::pi/180.0;
    double eccentricity() const { return std::sqrt(1-b*b/(a*a)); }
    double q(double s) const {
        const double e=eccentricity();
        if(e<1e-12) return 2*s;
        return (1-e*e)*(s/(1-e*e*s*s)+std::atanh(e*s)/e);
    }
    // Ellipsoidal northern polar stereographic, EPSG variant B.
    // RY uses WGS84, lat_0=90, lat_ts=60, lon_0=10 and metadata offsets.
    std::pair<double,double> polarForward(double lat,double lon) const {
        const double nan=std::numeric_limits<double>::quiet_NaN();
        if(!std::isfinite(lat)||!std::isfinite(lon)||lat<=-90||lat>90||
           !(a>0&&b>0&&b<=a)||lat0!=90||!(latTs>0&&latTs<90))return {nan,nan};
        const double e=eccentricity(), ts=latTs*rad;
        const auto t=[&](double phi){
            const auto s=std::sin(phi);
            return std::tan(std::numbers::pi/4-phi/2)/std::pow((1-e*s)/(1+e*s),e/2);
        };
        const double s=std::sin(ts),m=std::cos(ts)/std::sqrt(1-e*e*s*s);
        const double rho=a*m*t(lat*rad)/t(ts),dl=(lon-lon0)*rad;
        return {x0+rho*std::sin(dl),y0-rho*std::cos(dl)};
    }
    std::pair<double,double> forward(double lat,double lon) const {
        if(stereographic)return polarForward(lat,lon);
        const double nan=std::numeric_limits<double>::quiet_NaN();
        if(!std::isfinite(lat)||!std::isfinite(lon)||std::abs(lat)>90||std::abs(lat0)>=90||
           !(a>0&&b>0&&b<=a)) return {nan,nan};
        const double phi0=lat0*rad, qp=q(1);
        const double beta0=std::asin(q(std::sin(phi0))/qp);
        const double beta=std::asin(q(std::sin(lat*rad))/qp);
        const double dlon=(lon-lon0)*rad;
        const double rq=a*std::sqrt(qp/2);
        const double e=eccentricity(), s0=std::sin(phi0);
        const double D=a*std::cos(phi0)/(std::sqrt(1-e*e*s0*s0)*rq*std::cos(beta0));
        const double den=1+std::sin(beta0)*std::sin(beta)+std::cos(beta0)*std::cos(beta)*std::cos(dlon);
        if(den<=1e-12) return {nan,nan};
        const double B=rq*std::sqrt(2/den);
        return {x0+B*D*std::cos(beta)*std::sin(dlon),
                y0+B/D*(std::cos(beta0)*std::sin(beta)-std::sin(beta0)*std::cos(beta)*std::cos(dlon))};
    }
};
inline double mercatorY(double lat){return std::asinh(std::tan(lat*Projection::rad));}
inline double inverseMercatorY(double y){return std::atan(std::sinh(y))/Projection::rad;}
}
