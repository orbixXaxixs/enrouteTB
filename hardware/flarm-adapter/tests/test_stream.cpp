// SPDX-License-Identifier: GPL-3.0-or-later
#include "FlarmStream.h"
#include <cassert>
#include <string>
#include <vector>
#include <cstdio>
std::string sentence(std::string s) {
    unsigned char sum=0; for(char c:s) sum^=c;
    char tail[8]; snprintf(tail,sizeof(tail),"*%02X\r\n",sum);
    return "$"+s+tail;
}
int main() {
    flarm::Stream stream;
    std::vector<std::string> frames;
    auto feed=[&](std::string s){for(char c:s)stream.feed(c,[&](const char* p,size_t n){frames.emplace_back(p,n);});};
    auto good=sentence("PFLAU,0,1,2,1,0,,0,,");
    feed("garbage"+good.substr(0,7)); assert(frames.empty());
    feed(good.substr(7)); assert(frames.size()==1 && frames[0]==good);
    assert(flarm::known(frames[0].data(),frames[0].size()));
    auto other=sentence("PFLAA,0,100,-200,20,1,AABBCC,180,,30,-1.2,1");
    feed(other+good); assert(frames.size()==3);
    auto bad=good; bad[8]=(bad[8]=='1'?'2':'1'); feed(bad);
    feed("$"+std::string(300,'A')+"\n");
    feed("$PFLAU,broken*ZZ\n");
    assert(frames.size()==3);
    feed("$partial"+good); assert(frames.size()==4);
    feed(good.substr(0,8)); stream.reset(); feed(good.substr(8)); assert(frames.size()==4);
    flarm::BaudSearch b; b.start(0); assert(b.baud()==19200);
    b.observe(1000); assert(!b.locked()); b.observe(2100); assert(b.locked());
    assert(!b.tick(7099)); assert(b.tick(7100)); assert(!b.locked() && b.baud()==38400);
    assert(b.tick(10600)); assert(b.baud()==57600);
    b.start(0xFFFFFF00u); assert(b.tick(0xFFFFFF00u+3500u));
    puts("FLARM stream and baud tests passed");
}
