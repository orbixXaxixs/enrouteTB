// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <cstdint>
namespace Weather::Opera::History {
inline constexpr int maxFrames=5; // OPERA and eco mode
inline constexpr int dwdDetailedFrames=9;
inline constexpr int dwdHistoryCandidates=13; // 60 minutes at five-minute intervals
constexpr int frameLimit(bool dwd,bool eco){return dwd&&!eco?dwdDetailedFrames:maxFrames;}
inline constexpr std::int64_t maxCurrentAge=30*60;
inline constexpr std::int64_t maxHistoryAge=60*60;
constexpr bool within(std::int64_t stamp,std::int64_t now,std::int64_t maxAge){
    return stamp>0 && stamp<=now && now-stamp<=maxAge;
}
constexpr bool fresh(std::int64_t stamp,std::int64_t now){return within(stamp,now,maxCurrentAge);}
constexpr bool historical(std::int64_t stamp,std::int64_t now){return within(stamp,now,maxHistoryAge);}
}
