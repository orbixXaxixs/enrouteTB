// SPDX-License-Identifier: GPL-3.0-or-later
#include "weather/OperaRadarHistory.h"
#include "weather/OperaRadarPalette.h"
#include "weather/OperaRadarSampling.h"
#include <limits>
#include <cstdlib>
#include <iostream>

using namespace Weather::Opera;
static void check(bool result){if(!result){std::cerr<<"Radar history/palette assertion failed\n";std::exit(1);}}
int main(){
    constexpr std::int64_t now=1800000000;
    check(History::frameLimit(false,false)==5);
    check(History::frameLimit(false,true)==5);
    check(History::frameLimit(true,true)==5);
    check(History::frameLimit(true,false)==9);
    check(History::dwdHistoryCandidates==13);
    check(!History::fresh(0,now));
    check(!History::fresh(now+1,now));
    check(History::fresh(now,now));
    check(History::fresh(now-1800,now));
    check(!History::fresh(now-1801,now));
    check(History::historical(now-3600,now));
    check(!History::historical(now-3601,now));
    check(!History::historical(now+1,now));
    check(radarColor(0).a==0);
    check(radarColor(0.099).a==0);
    check(radarColor(0.1).b==235);
    check(radarColor(0.5).b==213);
    check(radarColor(2).g==184);
    check(radarColor(5).r==239 && radarColor(5).g==212);
    check(radarColor(10).g==145);
    check(radarColor(25).r==217);
    check(radarColor(50).r==150);
    check(radarColor(-1).r==120 && radarColor(-1).a>0);
    check(radarColor(std::numeric_limits<double>::quiet_NaN()).r==120);
    check(radarColor(std::numeric_limits<double>::infinity()).r==120);
    // Cell-centred interpolation, dry neighbours, peak preservation and coverage.
    const double grid[]={0,10,0,10};
    check(displayRate(grid,2,2,0.5,0.5)==0);
    check(displayRate(grid,2,2,0.75,0.5)==2.5);
    check(displayRate(grid,2,2,1.01,0.5)==10);
    check(displayRate(grid,2,2,1.5,1.5)==10);
    check(displayRate(grid,2,2,0.1,0.1)==0);
    check(std::isnan(displayRate(grid,2,2,-0.01,0.5)));
    check(std::isnan(displayRate(grid,2,2,2,0.5)));
    const double missing[]={0,std::numeric_limits<double>::quiet_NaN(),0,10};
    check(displayRate(missing,2,2,0.9,0.8)==0);
    check(std::isnan(displayRate(missing,2,2,1.1,0.8)));
    check(displayRate(missing,2,2,1.2,1.2)==10);
    check(detailedResolution==2560&&ecoResolution==1536);
    std::cout<<"Radar history/palette tests passed (including interpolation)\n";
}
