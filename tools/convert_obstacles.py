#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Normalize a licensed, verified point obstacle extract; never download or infer data."""
import argparse
import csv
import datetime as dt
import json
import math
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

MAX_POINTS = 60000
MAX_FILE = 8 * 1024 * 1024
AIXM = "{http://www.aixm.aero/schema/5.1}"
AIXM511 = "{http://www.aixm.aero/schema/5.1.1}"
GML = "{http://www.opengis.net/gml/3.2}"
CRS_LATLON = {"urn:ogc:def:crs:EPSG::4326", "http://www.opengis.net/def/crs/EPSG/0/4326"}
CRS_LONLAT = {"urn:ogc:def:crs:OGC:1.3:CRS84", "http://www.opengis.net/def/crs/OGC/1.3/CRS84"}

def point(ident, lat, lon, top):
    ident = str(ident).strip()
    if not ident or len(ident) > 160 or any(ord(c) < 32 for c in ident):
        raise ValueError("invalid point ID")
    lat, lon, top = map(float, (lat, lon, top))
    if not all(map(math.isfinite, (lat, lon, top))) or abs(lat)>90 or abs(lon)>180 or not -2000<=top<=40000:
        raise ValueError("invalid coordinate or top elevation")
    return dict(id=ident, lat=lat, lon=lon, topFtMSL=top)

def csv_points(path):
    if path.stat().st_size>128*1024*1024:
        raise ValueError("CSV file > 128 MiB; use a regional extract")
    with path.open(encoding="utf-8-sig", newline="") as stream:
        r = csv.DictReader(stream)
        if r.fieldnames != ["id", "lat", "lon", "top_ft_msl"]:
            raise ValueError("expected exact header: id,lat,lon,top_ft_msl")
        result = []
        for i, row in enumerate(r, 2):
            try:
                if None in row or None in row.values():
                    raise ValueError("wrong number of columns")
                result.append(point(row["id"], row["lat"], row["lon"], row["top_ft_msl"]))
                if len(result)>MAX_POINTS: raise ValueError("too many points")
            except (TypeError, ValueError) as e:
                raise ValueError(f"CSV line {i}: {e}") from e
        return result, 0

def only(elements, desc):
    if len(elements) != 1:
        raise ValueError(f"expected exactly one {desc}")
    return elements[0]

def aixm_points(path):
    # Strict subset: one BASELINE per feature, explicit supported CRS, point-only
    # representation, explicit supported units and datum. Exclusions counted.
    if path.stat().st_size>128*1024*1024:
        raise ValueError("AIXM file > 128 MiB; use a licensed regional extract")
    raw=path.read_bytes()
    if b"\x00" in raw or b"<!DOCTYPE" in raw.upper() or b"<!ENTITY" in raw.upper():
        raise ValueError("only UTF-8 XML without DTD/entities is supported")
    raw.decode("utf-8-sig")
    root=ET.fromstring(raw)
    points,excluded=[],0
    features=[el for el in root.iter() if el.tag in (AIXM+"VerticalStructure",AIXM511+"VerticalStructure")]
    if not features:
        raise ValueError("no inline AIXM 5.1/5.1.1 VerticalStructure features")
    for f in features:
        ns=f.tag.split("}")[0]+"}"
        ident=f.findtext(GML+"identifier") or f.get(GML+"id") or ""
        slices=f.findall(".//"+ns+"VerticalStructureTimeSlice")
        if len(slices)!=1 or slices[0].findtext(ns+"interpretation")!="BASELINE":
            excluded+=1
            continue
        parts=slices[0].findall(".//"+ns+"VerticalStructurePart")
        if not parts:
            excluded+=1
            continue
        for i,p in enumerate(parts):
            try:
                projections=p.findall(ns+"horizontalProjection")
                projection=only(projections,"horizontalProjection")
                geom=only(list(projection),"projection geometry")
                if geom.tag!=ns+"VerticalStructurePartGeometry":
                    raise ValueError("unsupported geometry")
                loc=only(list(geom),"point location")
                if loc.tag!=ns+"location":
                    raise ValueError("not a point")
                ep=only(list(loc),"ElevatedPoint")
                if ep.tag!=ns+"ElevatedPoint":
                    raise ValueError("not ElevatedPoint")
                pos=only(ep.findall(GML+"pos"),"position")
                crs=pos.get("srsName") or ep.get("srsName")
                if pos.get("srsName") and ep.get("srsName") and pos.get("srsName")!=ep.get("srsName"):
                    raise ValueError("conflicting CRS")
                pair=list(map(float,(pos.text or "").split()))
                if len(pair)!=2 or (pos.get("srsDimension") or ep.get("srsDimension") or "2")!="2":
                    raise ValueError("not a two-dimensional position")
                if crs in CRS_LATLON: lat,lon=pair
                elif crs in CRS_LONLAT: lon,lat=pair
                else: raise ValueError("unknown CRS/axis order")
                elev=only(ep.findall(ns+"elevation"),"elevation")
                datum=ep.findtext(ns+"verticalDatum")
                if datum not in {"MSL","EGM_96","EGM_2008"}:
                    raise ValueError("unsupported or unspecified vertical datum")
                ht=float(elev.text)
                if elev.get("uom")=="M": ht/=0.3048
                elif elev.get("uom")!="FT": raise ValueError("unsupported elevation unit")
                # No use of verticalExtent: it is not top elevation by itself.
                points.append(point(f"{ident}:{i+1}" if ident else "",lat,lon,ht))
            except (ValueError,TypeError):
                excluded+=1
    return points,excluded

def convert(args):
    if args.input_format=="aixm":
        if not args.confirm_aixm_top_msl:
            raise ValueError("confirm from the source specification that ElevatedPoint elevations are obstacle TOP elevations in an accepted MSL datum")
        points,excluded=aixm_points(args.input)
    else:
        points,excluded=csv_points(args.input)
    if not points or len(points)>MAX_POINTS or len({p["id"] for p in points})!=len(points):
        raise ValueError("empty, duplicate IDs, or >60000 points; prepare smaller verified regional extracts")
    if excluded and not args.allow_exclusions:
        raise ValueError(f"{excluded} unsupported feature/part(s). Review source and explicitly use --allow-exclusions for a partial extract.")
    dates=[dt.date.fromisoformat(x) for x in (args.valid_from,args.valid_through)]
    if [d.isoformat() for d in dates]!=[args.valid_from,args.valid_through] or dates[0]>dates[1]:
        raise ValueError("invalid validity dates")
    metadata={"source":args.source,"edition":args.edition,"coverage":args.coverage,"license":args.license}
    for key,value in metadata.items():
        limit=120 if key=="edition" else 300
        if not value.strip() or len(value)>limit or any(ord(c)<32 for c in value):
            raise ValueError(f"invalid metadata: {key}")
    if args.excluded<0 or args.excluded+excluded>9007199254740991:
        raise ValueError("excluded count must be nonnegative")
    d=dict(format="enroute-obstacles-v1",**metadata,validFrom=args.valid_from,validThrough=args.valid_through,
           excluded=excluded+args.excluded,points=points)
    payload=json.dumps(d,ensure_ascii=False,separators=(",",":"),allow_nan=False).encode("utf-8")
    if len(payload)>MAX_FILE: raise ValueError("output >8 MiB; prepare smaller regional extracts")
    # Exclusive creation prevents accidental replacement of the original.
    with args.output.open("xb") as f: f.write(payload)
    return len(points),d["excluded"]

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("input",type=Path);p.add_argument("output",type=Path)
    p.add_argument("--input-format",choices=("csv","aixm"),default="csv")
    for flag in ("source","edition","coverage","license","valid-from","valid-through"):
        p.add_argument("--"+flag,required=True)
    p.add_argument("--confirm-aixm-top-msl",action="store_true")
    p.add_argument("--allow-exclusions",action="store_true")
    p.add_argument("--excluded",type=int,default=0,help="Preexisting excluded/unsupported input records")
    args=p.parse_args()
    try:
        n,excluded=convert(args)
        print(f"{n} points; {excluded} explicitly excluded. Verify actual coverage and source.")
    except (OSError,ValueError,ET.ParseError,csv.Error) as e:
        print(f"Error: {e}",file=sys.stderr);return 1
    return 0
if __name__=="__main__": raise SystemExit(main())
