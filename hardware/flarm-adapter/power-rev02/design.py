# SPDX-License-Identifier: GPL-3.0-or-later
"""Bench power daughterboard: checked pin/net definitions, NOT aircraft-qualified."""
# ref, value, footprint, PCB position (mm), rotation, pin names/nets
PARTS=[
 ('J1','3-5V_AUX_ONLY','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical',(53,55),0,[('VIN','AUX_IN'),('GND','GND')]),
 ('Q1','AO3401A','Package_TO_SOT_SMD:SOT-23',(60,55),0,[('G','GND'),('S','POL_OK'),('D','AUX_IN')]),
 ('U1','TPS2553DBV-1','Package_TO_SOT_SMD:SOT-23-6',(68,55),0,[('IN','POL_OK'),('GND','GND'),('EN','POL_OK'),('FAULT',None),('ILIM','ILIM'),('OUT','LIMITED')]),
 ('C1','1uF 16V','Capacitor_SMD:C_0805_2012Metric',(64,50),0,[('1','POL_OK'),('2','GND')]),
 ('R1','210k 1%','Resistor_SMD:R_0805_2012Metric',(73,54.95),0,[('1','ILIM'),('2','GND')]),
 ('C2','1uF 16V','Capacitor_SMD:C_0805_2012Metric',(73,50),0,[('1','LIMITED'),('2','GND')]),
 ('J2','S7V8F5_INPUT','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical',(80,55),0,[('VIN','LIMITED'),('GND','GND')]),
 ('J3','S7V8F5_OUTPUT','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical',(65,64),0,[('VOUT','5V_BENCH'),('GND','GND')]),
 ('J4','FEATHER_USB_POWER','Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical',(77,64),0,[('5V','5V_BENCH'),('GND','GND')]),
]
