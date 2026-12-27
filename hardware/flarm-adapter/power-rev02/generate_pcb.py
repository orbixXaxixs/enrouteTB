#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import pcbnew as p
from pathlib import Path
from design import PARTS
b=p.BOARD()
def pos(x,y): return p.VECTOR2I(p.FromMM(x),p.FromMM(y))
nets={}
for _,_,_,_,_,pins in PARTS:
    for _,n in pins:
        if n and n not in nets:
            net=p.NETINFO_ITEM(b,'/'+n); b.Add(net); nets[n]=net
pads={}
for ref,val,fp,xy,rot,pins in PARTS:
    lib,name=fp.split(':')
    f=p.FootprintLoad('/usr/share/kicad/footprints/'+lib+'.pretty',name)
    f.SetReference(ref); f.SetValue(val); f.SetPosition(pos(*xy)); f.SetOrientationDegrees(rot); f.Value().SetVisible(False)
    b.Add(f)
    for pad in f.Pads():
        i=int(pad.GetNumber())-1; _,n=pins[i]
        if n: pad.SetNet(nets[n])
        pads[ref,i+1]=pad.GetPosition()
def route(n,*points,layer=p.F_Cu,width=.25):
    for a,c in zip(points,points[1:]):
        if not isinstance(a[0],str): a=pos(*a)
        else: a=pads[a]
        if not isinstance(c[0],str): c=pos(*c)
        else: c=pads[c]
        t=p.PCB_TRACK(b); t.SetStart(a); t.SetEnd(c); t.SetWidth(p.FromMM(width)); t.SetLayer(layer); t.SetNet(nets[n]); b.Add(t)
def via(n,xy):
    v=p.PCB_VIA(b); v.SetPosition(pos(*xy)); v.SetWidth(p.FromMM(.65)); v.SetDrill(p.FromMM(.3)); v.SetViaType(p.VIATYPE_THROUGH); v.SetNet(nets[n]); b.Add(v)
# Explicit routes appended below.
route('AUX_IN',('Q1',3),(62.3,55)); via('AUX_IN',(62.3,55))
route('AUX_IN',('J1',1),(62.3,55),layer=p.B_Cu)
route('POL_OK',('Q1',2),(57.4,55.95),(57.4,59),(65,59),(65,55.95),('U1',3))
route('POL_OK',(65,55.95),(65,54.05),('U1',1))
route('POL_OK',('C1',1),(63.05,52),(65,52),(65,54.05))
route('ILIM',('U1',5),('R1',1))
route('LIMITED',('U1',6),(70.5,54.05),(70.5,51.55),('C2',1))
route('LIMITED',('C2',1),(72.05,48.5),(80,48.5),('J2',1))
route('5V_BENCH',('J3',1),('J4',1),width=.4)
for pad,xy in [(('Q1',1),(57.4,54.05)),(('U1',2),(65.9,55)),(('C1',2),(64.95,48.5)),(('C2',2),(75.2,50)),(('R1',2),(75.2,54.95))]:
    route('GND',pad,xy); via('GND',xy)
outline=[(50,46),(83,46),(83,70),(50,70)]
for a,c in zip(outline,outline[1:]+outline[:1]):
    e=p.PCB_SHAPE(b); e.SetShape(p.SHAPE_T_SEGMENT); e.SetStart(pos(*a)); e.SetEnd(pos(*c)); e.SetLayer(p.Edge_Cuts); e.SetWidth(p.FromMM(.05)); b.Add(e)
zone=p.ZONE(b); zone.SetLayer(p.B_Cu); zone.SetNet(nets['GND']); zone.SetLocalClearance(p.FromMM(.25)); zone.SetMinThickness(p.FromMM(.2)); poly=zone.Outline(); poly.NewOutline()
for x,y in outline: poly.Append(int(p.FromMM(x)),int(p.FromMM(y)))
b.Add(zone); p.ZONE_FILLER(b).Fill(b.Zones())
for label,x,y in [('AUX 3-5V ONLY',58,48),('BENCH ONLY',72,60),('5V USB',71,68.5)]:
    t=p.PCB_TEXT(b); t.SetText(label); t.SetPosition(pos(x,y)); t.SetLayer(p.F_SilkS); t.SetTextSize(pos(.8,.8)); t.SetTextThickness(p.FromMM(.12)); b.Add(t)
p.SaveBoard(str(Path(__file__).with_name('flarm-power-rev02.kicad_pcb')),b)
