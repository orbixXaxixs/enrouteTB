#!/usr/bin/env python3
"""Generate embedded KiCad schematic symbols from installed KiCad libraries."""
from pathlib import Path
import uuid
U=lambda: str(uuid.uuid4())
root=U()
s=Path('/usr/share/kicad/symbols/Connector_Generic.kicad_sym').read_text()
lib=[]
for n in (2,3):
    key=f'Conn_01x0{n}'
    a=s.index(f'(symbol "{key}"'); b=s.index('\n\t(symbol "',a+1)
    lib.append(s[a:b].replace(f'(symbol "{key}"',f'(symbol "Connector_Generic:{key}"',1))
result=[f'(kicad_sch (version 20250114) (generator "eeschema") (uuid "{root}") (paper "A4") (title_block (title "enrouteTB bench-only RX carrier") (rev "0.1")) (lib_symbols {" ".join(lib)})']
for ref,value,x,y,labels in [
 ('J1','FLARM_RX_ONLY',63.5,63.5,['RS232_RX','GND']),
 ('J2','MODULE_RS232',127,63.5,['RS232_RX','GND']),
 ('J3','MODULE_LOGIC',63.5,101.6,['GND','3V3','UART_RX']),
 ('J4','ESP32_LOGIC',127,101.6,['GND','3V3','UART_RX'])]:
    n=len(labels)
    result.append(f'(symbol (lib_id "Connector_Generic:Conn_01x0{n}") (at {x} {y} 0) (unit 1) (in_bom yes) (on_board yes) (dnp no) (uuid "{U()}")')
    for key,val,py in [('Reference',ref,y-7.62),('Value',value,y+7.62),('Footprint',f'Connector_PinHeader_2.54mm:PinHeader_1x0{n}_P2.54mm_Vertical',y)]:
        result.append(f'(property "{key}" "{val}" (at {x} {py} 0) (effects (font (size 1.27 1.27)) {"(hide yes)" if key=="Footprint" else ""}))')
    for j,label in enumerate(labels):
        yy=round(y+(j-(1 if n==3 else 0))*2.54,2)
        result.append(f'(pin "{j+1}" (uuid "{U()}"))')
        # wires and labels belong to root, after closing symbol
    result.append(f'(instances (project "flarm-carrier" (path "/{root}" (reference "{ref}") (unit 1)))))')
    for j,label in enumerate(labels):
        yy=round(y+(j-(1 if n==3 else 0))*2.54,2)
        result.append(f'(wire (pts (xy {x-22.86:.2f} {yy}) (xy {x-5.08:.2f} {yy})) (stroke (width 0) (type default)) (uuid "{U()}"))')
        result.append(f'(label "{label}" (at {x-22.86:.2f} {yy} 0) (effects (font (size 1.27 1.27)) (justify left bottom)) (uuid "{U()}"))')
for line,y in [('External RS232 receiver module: J2 R1IN / GND; J3 GND / VCC / R1OUT.',127),('J4: ESP32 GND / 3V3 / GPIO4. USB power only. No TX, no aircraft bus power.',132.08),('BENCH ONLY. Verify module ratings, pinouts and electrical compatibility before use.',137.16)]:
    result.append(f'(text "{line}" (at 40.64 {y} 0) (effects (font (size 1.27 1.27)) (justify left)) (uuid "{U()}"))')
result.append('(sheet_instances (path "/" (page "1"))))')
Path(__file__).with_name('flarm-carrier.kicad_sch').write_text('\n'.join(result))
