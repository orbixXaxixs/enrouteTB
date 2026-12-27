#!/bin/sh
# Generate review-only fab artifacts. No order or authorization implied.
set -eu
cd "$(dirname "$0")"
mkdir -p review-gerbers
kicad-cli sch erc --exit-code-violations -o erc.rpt flarm-power-rev02.kicad_sch
kicad-cli pcb drc --exit-code-violations -o drc.rpt flarm-power-rev02.kicad_pcb
kicad-cli sch export netlist -o netlist.net flarm-power-rev02.kicad_sch
/usr/bin/python3 check_nets.py
kicad-cli pcb export gerbers --layers F.Cu,B.Cu,F.Mask,B.Mask,F.Silkscreen,B.Silkscreen,Edge.Cuts --output review-gerbers/ flarm-power-rev02.kicad_pcb
kicad-cli pcb export drill --output review-gerbers/ flarm-power-rev02.kicad_pcb
kicad-cli pcb export pos --format csv --units mm --side front -o review-gerbers/placement.csv flarm-power-rev02.kicad_pcb
