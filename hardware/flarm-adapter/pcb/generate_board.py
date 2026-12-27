#!/usr/bin/env python3
"""KiCad 10 pcbnew: reproduce the bench-only module carrier."""
import pcbnew as p
from pathlib import Path
out=Path(__file__).parent
board=p.BOARD()
def pos(x,y): return p.VECTOR2I(p.FromMM(x),p.FromMM(y))
nets={}
for name in ("RS232_RX","GND","3V3","UART_RX"):
    net=p.NETINFO_ITEM(board,"/"+name); board.Add(net); nets[name]=net
pins={}
def connector(ref,value,x,y,names):
    lib="/usr/share/kicad/footprints/Connector_PinHeader_2.54mm.pretty"
    fp=p.FootprintLoad(lib,f"PinHeader_1x{len(names):02d}_P2.54mm_Vertical")
    fp.SetReference(ref); fp.SetValue(value); fp.SetPosition(pos(x,y)); fp.Value().SetVisible(False)
    board.Add(fp)
    for pad in fp.Pads():
        i=int(pad.GetNumber())-1; pad.SetNet(nets[names[i]])
        pins[ref,i+1]=pad.GetPosition()
connector("J1","FLARM_RX_ONLY",55,55,["RS232_RX","GND"])
connector("J2","MODULE_RS232",68,55,["RS232_RX","GND"])
connector("J3","MODULE_LOGIC",55,70,["GND","3V3","UART_RX"])
connector("J4","ESP32_LOGIC",68,70,["GND","3V3","UART_RX"])
def track(a,b,name,layer=p.F_Cu):
    t=p.PCB_TRACK(board); t.SetStart(a); t.SetEnd(b); t.SetWidth(p.FromMM(.5)); t.SetLayer(layer); t.SetNet(nets[name]); board.Add(t)
for a,b,n in [(("J1",1),("J2",1),"RS232_RX"),(("J1",2),("J2",2),"GND"),(("J3",1),("J4",1),"GND"),(("J3",2),("J4",2),"3V3"),(("J3",3),("J4",3),"UART_RX")]:
    track(pins[a],pins[b],n)
track(pins["J1",2],pins["J3",1],"GND",p.B_Cu)
for a,b in [((50,50),(73,50)),((73,50),(73,81)),((73,81),(50,81)),((50,81),(50,50))]:
    edge=p.PCB_SHAPE(board); edge.SetShape(p.SHAPE_T_SEGMENT); edge.SetStart(pos(*a)); edge.SetEnd(pos(*b)); edge.SetLayer(p.Edge_Cuts); edge.SetWidth(p.FromMM(.05)); board.Add(edge)
for x,y in [(61.5,52.5),(61.5,79)]:
    fp=p.FootprintLoad("/usr/share/kicad/footprints/MountingHole.pretty","MountingHole_2.2mm_M2")
    fp.SetReference("H"+str(len([f for f in board.GetFootprints() if f.GetReference().startswith("H")])+1))
    fp.SetPosition(pos(x,y)); fp.Reference().SetVisible(False); fp.Value().SetVisible(False); board.Add(fp)
for label,x,y in [("BENCH ONLY - RX ONLY",61.5,63),("RS232",61.5,59),("3V3 LOGIC",61.5,67),("NO TX",61.5,76.8)]:
    t=p.PCB_TEXT(board); t.SetText(label); t.SetPosition(pos(x,y)); t.SetLayer(p.F_SilkS); t.SetTextSize(pos(.8,.8)); t.SetTextThickness(p.FromMM(.12)); board.Add(t)
p.SaveBoard(str(out/"flarm-carrier.kicad_pcb"),board)
