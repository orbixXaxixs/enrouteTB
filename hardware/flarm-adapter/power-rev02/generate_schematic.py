#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Custom pin-labelled blocks, same connectivity as PCB in design.py."""
from pathlib import Path
from uuid import uuid4
from design import PARTS
U=lambda: str(uuid4())
root=U()
def effects(size=1.27,more=''): return f'(effects (font (size {size} {size})) {more})'
def sym(ref,val,fp,pins):
    n=len(pins); name='Part_'+ref
    block=f'(symbol "{name}" (pin_names (offset 0.508)) (in_bom yes) (on_board yes) (property "Reference" "{ref[0]}" (at 0 7.62 0) {effects()}) (property "Value" "{val}" (at 0 -{(n+1)*2.54:.2f} 0) {effects()}) (property "Footprint" "{fp}" (at 0 0 0) {effects(more="(hide yes)")})'
    block+=f'(symbol "{name}_0_1" (rectangle (start -2.54 2.54) (end 15.24 -{n*2.54:.2f}) (stroke (width 0.254) (type default)) (fill (type background)))) (symbol "{name}_1_1"'
    for i,(pin,_) in enumerate(pins):
        block+=f'(pin passive line (at -7.62 {-i*2.54:.2f} 0) (length 5.08) (name "{pin}" {effects()}) (number "{i+1}" {effects()}))'
    return block+'))'
symbols=[sym(ref,val,fp,pins) for ref,val,fp,_,_,pins in PARTS]
Path(__file__).with_name('flarm-power.kicad_sym').write_text('(kicad_symbol_lib (version 20231120) (generator kicad_symbol_editor)\n'+'\n'.join(symbols)+')')
Path(__file__).with_name('sym-lib-table').write_text('(sym_lib_table (version 7) (lib (name "flarm-power")(type "KiCad")(uri "${KIPRJMOD}/flarm-power.kicad_sym")(options "")(descr "Bench power blocks")))\n')
embedded=' '.join(s.replace('(symbol "Part_', '(symbol "flarm-power:Part_',1) for s in symbols)
result=[f'(kicad_sch (version 20250114) (generator "eeschema") (uuid "{root}") (paper "A4") (title_block (title "enrouteTB AUX 3-5 V bench power protection") (rev "0.2")) (lib_symbols {embedded})']
for i,(ref,val,fp,_,_,pins) in enumerate(PARTS):
    x=63.5+i%3*76.2; y=35.56+i//3*45.72
    result.append(f'(symbol (lib_id "flarm-power:Part_{ref}") (at {x} {y} 0) (unit 1) (in_bom yes) (on_board yes) (dnp no) (uuid "{U()}")')
    for key,value,py in [('Reference',ref,y-5.08),('Value',val,y+len(pins)*2.54+2.54),('Footprint',fp,y)]:
        result.append(f'(property "{key}" "{value}" (at {x+6.35:.2f} {py:.2f} 0) {effects(more="(hide yes)" if key=="Footprint" else "")})')
    for j in range(len(pins)): result.append(f'(pin "{j+1}" (uuid "{U()}"))')
    result.append(f'(instances (project "flarm-power-rev02" (path "/{root}" (reference "{ref}") (unit 1)))))')
    for j,(_,net) in enumerate(pins):
        yy=y+j*2.54
        if net is None:
            result.append(f'(no_connect (at {x-7.62:.2f} {yy:.2f}) (uuid "{U()}"))')
            continue
        result.append(f'(wire (pts (xy {x-25.4:.2f} {yy:.2f}) (xy {x-7.62:.2f} {yy:.2f})) (stroke (width 0) (type default)) (uuid "{U()}"))')
        result.append(f'(label "{net}" (at {x-25.4:.2f} {yy:.2f} 0) {effects(more="(justify left bottom)")} (uuid "{U()}"))')
for line,y in [('J1 regulated AUX only. No raw 12/24V. Q1 reverse polarity, U1 latch-off current limit.',155),('J2 feeds external S7V8F5 VIN/GND. J3 receives 5V converter output/GND. J4 to USB power-only harness.',160),('R1 210k: 110-150mA datasheet threshold, NOT a Classic FLARM allowable load. Bench verification mandatory.',165),('Passive pin symbols for physical net checks; no full component electrical simulation or qualification.',170)]:
    result.append(f'(text "{line}" (at 38.1 {y} 0) {effects(more="(justify left)")} (uuid "{U()}"))')
result.append('(sheet_instances (path "/" (page "1"))))')
Path(__file__).with_name('flarm-power-rev02.kicad_sch').write_text('\n'.join(result))
