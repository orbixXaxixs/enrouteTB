// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <cmath>
namespace Weather::Opera {
struct RadarColor { int r,g,b,a; };
inline RadarColor radarColor(double value){
    if(!std::isfinite(value)||value<0)return {120,120,120,130};
    if(value>=50)return {150,57,165,255};
    if(value>=25)return {217,75,85,255};
    if(value>=10)return {239,145,61,255};
    if(value>=5)return {239,212,77,255};
    if(value>=2)return {89,184,109,245};
    if(value>=0.5)return {50,154,213,225};
    if(value>=0.1)return {105,189,235,195};
    return {0,0,0,0};
}
}
