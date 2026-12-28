// SPDX-License-Identifier: GPL-3.0-or-later
#include "flightlog/EngineTime.h"
using Flightlog::EngineTime;

static_assert(EngineTime::parse("", true) == -1);
static_assert(EngineTime::parse("  ", false) == -1);
static_assert(EngineTime::parse("0", true) == 0);
static_assert(EngineTime::parse("45", true) == 45);
static_assert(EngineTime::parse("0:45", true) == 45);
static_assert(EngineTime::parse("25:10", true) == 1510);
static_assert(EngineTime::parse("1234:15", false) == 74055);
static_assert(EngineTime::parse("1234:45", false) == 74085);
static_assert(EngineTime::parse("9999:59", false) == EngineTime::maximum);
static_assert(EngineTime::parse("10000:00", false) == -2);
static_assert(EngineTime::parse("999999999999999999999", true) == -2);
static_assert(EngineTime::parse("1:60", true) == -2);
static_assert(EngineTime::parse("1:5", true) == -2);
static_assert(EngineTime::parse("1.5", true) == -2);
static_assert(EngineTime::parse("-1", true) == -2);
static_assert(EngineTime::parse("1234", false) == -2);
static_assert(EngineTime{}.valid());
static_assert(EngineTime{}.duration() == -1);
static_assert(EngineTime{0}.duration() == 0);
static_assert(EngineTime{45}.valid());
static_assert(EngineTime{-1, 74055, 74085}.duration() == 30);
static_assert(EngineTime{30, 74055, 74085}.valid());
static_assert(!EngineTime{31, 74055, 74085}.valid());
static_assert(!EngineTime{-1, 74085, 74055}.valid());
static_assert(!EngineTime{-1, 74085, -1}.valid());
static_assert(!EngineTime{-1, -1, 74085}.valid());
static_assert(EngineTime{45, 74055, -1}.valid());
static_assert(EngineTime{45, 74055, -1}.resolvedEnd() == 74100);
static_assert(EngineTime{45, -1, 74100}.resolvedStart() == 74055);
static_assert(EngineTime{45}.resolvedStart() == -1);
static_assert(EngineTime{45}.resolvedEnd() == -1);
static_assert(!EngineTime{45, -1, 30}.valid());
static_assert(!EngineTime{45, EngineTime::maximum, -1}.valid());
static_assert(!EngineTime{-2}.valid());
static_assert(!EngineTime{EngineTime::maximum + 1}.valid());

int main() { return 0; }
