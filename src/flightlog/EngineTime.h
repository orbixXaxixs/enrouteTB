// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <string_view>

namespace Flightlog {

// All values are whole minutes, -1 means unknown (not zero).
// Keep manually entered duration distinct from meter-derived duration.
struct EngineTime
{
    static constexpr int unknown = -1;
    static constexpr int invalid = -2;
    static constexpr int maximum = 9999 * 60 + 59;

    int manual = unknown;
    int start = unknown;
    int end = unknown;

    [[nodiscard]] constexpr bool valid() const
    {
        const auto inRange = [](int v) { return v >= unknown && v <= maximum; };
        if (!inRange(manual) || !inRange(start) || !inRange(end)) return false;
        if (start == unknown && end == unknown) return true;
        if (start >= 0 && end >= 0)
            return end >= start && (manual == unknown || manual == end - start);
        if (manual < 0) return false;
        // An actual reading plus a manually supplied duration can determine
        // the other reading; no fictitious absolute reading is generated.
        return start >= 0 ? manual <= maximum - start : manual <= end;
    }

    [[nodiscard]] constexpr int duration() const
    {
        if (!valid()) return unknown;
        return manual != unknown ? manual : (start == unknown ? unknown : end - start);
    }

    [[nodiscard]] constexpr int resolvedStart() const
    {
        if (!valid()) return unknown;
        if (start >= 0) return start;
        return end >= 0 && manual >= 0 ? end - manual : unknown;
    }
    [[nodiscard]] constexpr int resolvedEnd() const
    {
        if (!valid()) return unknown;
        if (end >= 0) return end;
        return start >= 0 && manual >= 0 ? start + manual : unknown;
    }

    [[nodiscard]] constexpr bool operator==(const EngineTime&) const = default;

    // Accept h:mm (up to 9999 hours) or, for duration only, whole minutes.
    // Blank means unknown. A meter is never interpreted as a time of day.
    [[nodiscard]] static constexpr int parse(std::string_view text, bool allowMinutes)
    {
        while (!text.empty() && text.front() == ' ') text.remove_prefix(1);
        while (!text.empty() && text.back() == ' ') text.remove_suffix(1);
        if (text.empty()) return unknown;
        const auto number = [](std::string_view s, int maximumValue) {
            if (s.empty()) return invalid;
            int value = 0;
            for (const char c : s) {
                if (c < '0' || c > '9') return invalid;
                const int digit = c - '0';
                if (value > maximumValue / 10
                    || (value == maximumValue / 10 && digit > maximumValue % 10)) return invalid;
                value = value * 10 + digit;
            }
            return value;
        };
        const auto colon = text.find(':');
        if (colon == std::string_view::npos)
            return allowMinutes ? number(text, maximum) : invalid;
        const auto hours = text.substr(0, colon);
        const auto minutes = text.substr(colon + 1);
        if (hours.size() > 4 || minutes.size() != 2) return invalid;
        const int h = number(hours, 9999);
        const int m = number(minutes, 59);
        return (h < 0 || m < 0) ? invalid : h * 60 + m;
    }
};

} // namespace Flightlog
