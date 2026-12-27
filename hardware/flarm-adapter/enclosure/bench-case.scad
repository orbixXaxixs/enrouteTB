// SPDX-License-Identifier: GPL-3.0-or-later
// Concept case for carrier and two loose modules; not aircraft material qualified.
// Internal layout: carrier 23 x 31 mm; ESP32 and receiver secured separately.
part="base"; // change to "lid" for separate export
length=85; width=58; height=25; wall=2;
module base() {
    difference() {
        cube([length,width,height]);
        translate([wall,wall,wall]) cube([length-2*wall,width-2*wall,height]);
        // generic harness and USB slots; adapt to measured parts
        translate([-1,12,6]) cube([wall+2,15,12]);
        translate([length-wall-1,20,6]) cube([wall+2,15,12]);
    }
    // carrier mounting hole centres measured relative to PCB (11.5,2.5/29)
    for (p=[[19.5,10.5],[19.5,37]])
        translate([p[0],p[1],wall]) difference() {
            cylinder(h=5,d=5,$fn=32);
            translate([0,0,-0.1]) cylinder(h=5.2,d=1.8,$fn=32);
        }
}
module lid() {
    cube([length,width,wall]);
    translate([wall+0.35,wall+0.35,wall]) difference() {
        cube([length-2*wall-0.7,width-2*wall-0.7,2]);
        translate([1,1,-1]) cube([length-2*wall-2.7,width-2*wall-2.7,4]);
    }
}
if(part=="base") base(); else lid();
