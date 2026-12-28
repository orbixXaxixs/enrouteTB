// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <cmath>

namespace Positioning::PressureSource {
enum class Source { None, Receiver, Device };

// Phone readings are ambient/cabin pressure, never an approved static source.
// The bounds are plausibility limits, not a sensor accuracy specification.
inline bool validDeviceSample(double pascals, bool active, long long ageMs)
{
    return active && ageMs >= 0 && ageMs < 10000 &&
           std::isfinite(pascals) && pascals >= 25000 && pascals <= 120000;
}
inline Source select(double receiverMetres, bool deviceAllowed, double deviceMetres)
{
    if (std::isfinite(receiverMetres)) return Source::Receiver;
    if (deviceAllowed && std::isfinite(deviceMetres)) return Source::Device;
    return Source::None;
}
}
