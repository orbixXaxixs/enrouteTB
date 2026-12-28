// SPDX-License-Identifier: GPL-3.0-or-later
#include "positioning/PressureSource.h"
#include <limits>
#include <iostream>

int main()
{
    using namespace Positioning::PressureSource;
    const auto nan = std::numeric_limits<double>::quiet_NaN();
    const auto inf = std::numeric_limits<double>::infinity();
    const bool ok =
        select(200, true, 100) == Source::Receiver &&
        select(200, false, 100) == Source::Receiver &&
        select(nan, true, 100) == Source::Device &&
        select(nan, false, 100) == Source::None &&
        select(nan, true, nan) == Source::None &&
        select(inf, true, -50) == Source::Device &&
        validDeviceSample(101325, true, 0) &&
        validDeviceSample(101325, true, 9999) &&
        !validDeviceSample(101325, true, 10000) &&
        !validDeviceSample(101325, false, 0) &&
        !validDeviceSample(101325, true, -1) &&
        !validDeviceSample(nan, true, 0) &&
        !validDeviceSample(inf, true, 0) &&
        !validDeviceSample(1013, true, 0) &&
        !validDeviceSample(120001, true, 0);
    if (!ok) std::cerr << "Pressure source or sample validation failed\n";
    return ok ? 0 : 1;
}
