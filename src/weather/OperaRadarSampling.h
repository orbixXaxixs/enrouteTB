// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <limits>

namespace Weather::Opera {
inline constexpr int ecoResolution=1536;
inline constexpr int detailedResolution=2560;
inline constexpr int maxRenderedResolution=detailedResolution;

// Grid coordinates refer to cell edges (0..width, 0..height).
// Interpolate between actual cell centres for display, not for quantitative
// analysis. Never invent coverage or lower the containing cell's measured rate.
inline double displayRate(const double *rates,int width,int height,double gx,double gy){
    const auto nan=std::numeric_limits<double>::quiet_NaN();
    if(!rates||width<=0||height<=0||!std::isfinite(gx)||!std::isfinite(gy)||
       gx<0||gy<0||gx>=width||gy>=height)return nan;
    const auto at=[&](int x,int y){return rates[static_cast<std::size_t>(y)*width+x];};
    const auto valid=[](double v){return std::isfinite(v)&&v>=0;};
    const auto nearest=at(static_cast<int>(gx),static_cast<int>(gy));
    if(!valid(nearest))return nan;
    const double u=gx-0.5,v=gy-0.5;
    const int x=static_cast<int>(std::floor(u)),y=static_cast<int>(std::floor(v));
    if(x<0||y<0||x+1>=width||y+1>=height)return nearest;
    const double a=at(x,y),b=at(x+1,y),c=at(x,y+1),d=at(x+1,y+1);
    if(!valid(a)||!valid(b)||!valid(c)||!valid(d))return nearest;
    const double fx=u-x,fy=v-y;
    const double interpolated=(a*(1-fx)+b*fx)*(1-fy)+(c*(1-fx)+d*fx)*fy;
    // Conservative rendering: a strong measured cell must not be made weaker
    // by smoothing, while surrounding measured cells can blend toward it.
    return std::max(nearest,interpolated);
}
}
