#!/usr/bin/env python3
"""Compare exported schematic net list and PCB pad assignments to one reviewed pin map."""
import re
from pathlib import Path
import pcbnew
from design import PARTS
expected={}
for ref,_,_,_,_,pins in PARTS:
    for i,(_,net) in enumerate(pins,1):
        if net: expected.setdefault('/'+net,set()).add((ref,str(i)))
def normalized(n):
    return n.lstrip('/')
s=Path(__file__).with_name('netlist.net').read_text()
actual={}
for net in re.split(r'\(net\s*\(code ',s)[1:]:
    name=re.search(r'\(name "([^"]+)"\)',net).group(1)
    if name.startswith('unconnected-') or 'unconnected-' in name: continue
    actual[name]=set(re.findall(r'\(ref "([^"]+)"\)\s*\(pin "([^"]+)"\)',net))
assert actual==expected,(actual,expected)
board=pcbnew.LoadBoard(str(Path(__file__).with_name('flarm-power-rev02.kicad_pcb')))
pcb={}
for fp in board.GetFootprints():
    for pad in fp.Pads():
        if pad.GetNetname(): pcb.setdefault(pad.GetNetname(),set()).add((fp.GetReference(),pad.GetNumber()))
assert pcb==expected,(pcb,expected)
print('Schematic and PCB pin maps match')
