#!/usr/bin/env python3
"""Synthetic bench-only NMEA playback. Never connect to an installed FLARM."""
import argparse
import datetime
import sys
import time

def frame(body):
    checksum = 0
    for byte in body.encode("ascii"):
        checksum ^= byte
    return f"${body}*{checksum:02X}\r\n".encode("ascii")

def records(tick=0, alarm=False):
    now = datetime.datetime.now(datetime.timezone.utc)
    timestamp = now.strftime("%H%M%S")
    date = now.strftime("%d%m%y")
    yield frame(f"GPGGA,{timestamp},5120.000,N,00655.000,E,1,08,1.0,250.0,M,0.0,M,,")
    yield frame(f"GPRMC,{timestamp},A,5120.000,N,00655.000,E,40.0,90.0,{date},,,A")
    yield frame(f"PFLAU,1,1,2,1,{2 if alarm else 0},45,{2 if alarm else 0},40,500")
    yield frame(f"PFLAA,{2 if alarm else 0},{400-tick%20*10},300,40,2,ABCDEF,225,,30,1.2,1")

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", help="USB-to-RS232 simulator output; omit for stdout")
    parser.add_argument("--baud", type=int, default=19200)
    parser.add_argument("--seconds", type=int, default=15)
    parser.add_argument("--alarm", action="store_true")
    parser.add_argument("--drop-after", type=int, default=-1)
    args=parser.parse_args()
    output=sys.stdout.buffer
    if args.port:
        import serial
        output=serial.Serial(args.port,args.baud,write_timeout=1)
    try:
        for tick in range(args.seconds):
            if args.drop_after<0 or tick<args.drop_after:
                for record in records(tick,args.alarm):
                    output.write(record)
                output.flush()
            time.sleep(1)
    finally:
        if args.port:
            output.close()
if __name__=="__main__":
    main()
