// Quantized, location/date-free landing profiles derived from supplied IGC logs.
// Not certified recordings; deliberately omit ENL, aircraft identity and route.
#pragma once
#include <array>
#include <span>

namespace Flightlog::Replay {
struct Sample { int seconds; int heightM; int speedKMH; };
inline constexpr std::array<Sample, 20> rollout_truncated {{
    {0, 76, 102},
    {4, 56, 102},
    {8, 48, 98},
    {12, 40, 94},
    {16, 32, 92},
    {20, 22, 90},
    {24, 16, 86},
    {28, 12, 80},
    {32, 8, 74},
    {36, 6, 68},
    {40, 4, 54},
    {44, 4, 42},
    {48, 4, 36},
    {52, 2, 32},
    {56, 0, 28},
    {60, 0, 22},
    {64, 0, 16},
    {68, 0, 10},
    {72, 0, 6},
    {76, -2, 4},
}};
inline constexpr std::array<Sample, 30> rollout_long {{
    {0, 96, 108},
    {4, 80, 106},
    {8, 62, 102},
    {12, 48, 102},
    {16, 32, 100},
    {20, 26, 98},
    {24, 16, 98},
    {28, 10, 96},
    {32, 8, 90},
    {36, 4, 84},
    {40, 2, 76},
    {44, 0, 70},
    {48, -2, 56},
    {52, -4, 46},
    {56, 2, 38},
    {60, -2, 26},
    {64, 0, 16},
    {68, -2, 10},
    {72, -2, 4},
    {76, -2, 0},
    {80, -2, 0},
    {88, -2, 0},
    {96, -2, 0},
    {104, 0, 0},
    {112, 0, 0},
    {120, 0, 0},
    {128, 0, 0},
    {136, 0, 0},
    {144, 0, 0},
    {152, 0, 0},
}};
inline std::span<const Sample> landing(bool truncated)
{
    if (truncated) return rollout_truncated;
    return rollout_long;
}
}
