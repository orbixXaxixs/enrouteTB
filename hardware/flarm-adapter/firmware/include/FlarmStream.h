// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <cstddef>
#include <cstdint>
#include <cstring>

namespace flarm {
inline int hex(char c) {
    if (c >= '0' && c <= '9') return c-'0';
    if (c >= 'A' && c <= 'F') return c-'A'+10;
    if (c >= 'a' && c <= 'f') return c-'a'+10;
    return -1;
}
// Bounded framing, strict XOR checksum, no synthetic messages.
class Stream {
    char buffer[256]{};
    size_t size = 0;
public:
    void reset() { size = 0; }
    template<class Sink> void feed(char c, Sink sink) {
        if (c == '$') { size = 0; buffer[size++] = c; return; }
        if (!size) return;
        if (c == '\n') {
            if (size && buffer[size-1] == '\r') --size;
            if (valid()) {
                buffer[size++] = '\r';
                buffer[size++] = '\n';
                sink(buffer, size);
            }
            reset(); return;
        }
        if (size >= sizeof(buffer)-2 || (c != '\r' && (c < 32 || c > 126))) {
            reset(); return;
        }
        buffer[size++] = c;
    }
private:
    bool valid() const {
        if (size < 9 || buffer[size-3] != '*') return false;
        int a=hex(buffer[size-2]), b=hex(buffer[size-1]);
        if (a<0 || b<0) return false;
        unsigned char sum=0;
        for (size_t i=1;i<size-3;++i) {
            if (buffer[i]=='*' || buffer[i]<' ' || buffer[i]>'~') return false;
            sum ^= static_cast<unsigned char>(buffer[i]);
        }
        return sum == ((a<<4)|b);
    }
};
inline bool known(const char* s, size_t n) {
    if (n<10 || s[6]!=',') return false;
    return !std::memcmp(s,"$PFLAU",6) || !std::memcmp(s,"$PFLAA",6)
        || !std::memcmp(s,"$PFLAE",6) || !std::memcmp(s,"$PFLAV",6)
        || !std::memcmp(s,"$PGRMZ",6)
        || (s[1]=='G' && (!std::memcmp(s+3,"RMC",3) || !std::memcmp(s+3,"GGA",3)));
}
class BaudSearch {
public:
    static constexpr uint32_t rates[] = {19200,38400,57600,115200,9600,4800};
    static constexpr uint32_t dwell = 3500, silence = 5000;
    uint32_t baud() const { return rates[index]; }
    bool locked() const { return hits>=2; }
    void start(uint32_t now) { index=0; hits=0; since=last=now; }
    void observe(uint32_t now) { if (hits<2) ++hits; last=now; }
    bool tick(uint32_t now) {
        if (locked() ? uint32_t(now-last)<silence : uint32_t(now-since)<dwell) return false;
        index=(index+1)%(sizeof(rates)/sizeof(rates[0]));
        hits=0; since=last=now; return true;
    }
private:
    size_t index=0;
    unsigned hits=0;
    uint32_t since=0,last=0;
};
}
