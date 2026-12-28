#!/usr/bin/env python3
"""Download the latest public OPERA RATE composite, produce an atomic map snapshot."""
# SPDX-License-Identifier: GPL-3.0-or-later
import argparse
import base64
import datetime as dt
import io
import json
import os
import pathlib
import re
import tempfile
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

BUCKET = "https://s3.r1.cloud.eumetsat.int/openradar-24h/"
KEY = re.compile(r"(\d{4}/\d{2}/\d{2})/OPERA/COMP/OPERA@(\d{8}T\d{4})@0@RATE\.h5")
MAX_AGE = 30 * 60
MAX_DOWNLOAD = 64 * 1024 * 1024
BOUNDS = (-25.0, 28.0, 45.0, 73.0) # lon/lat outer edges
SHAPE = (960, 960) # north-up EPSG:3857, deliberately downsampled

def fetch(url, limit):
    req = urllib.request.Request(url, headers={"User-Agent": "EnrouteTB-OPERA/1"})
    with urllib.request.urlopen(req, timeout=40) as response:
        if not response.geturl().startswith(BUCKET):
            raise ValueError("unexpected redirect from OPERA bucket")
        body = response.read(limit+1)
    if len(body) > limit:
        raise ValueError("download exceeds size limit")
    return body

def keys_for(day):
    prefix = day.strftime("%Y/%m/%d/OPERA/COMP/")
    token = None
    for _ in range(8):
        query = {"list-type":"2", "prefix":prefix}
        if token:
            query["continuation-token"] = token
        root = ET.fromstring(fetch(BUCKET+"?"+urllib.parse.urlencode(query), 4*1024*1024))
        for item in root.findall(".//{*}Contents/{*}Key"):
            yield item.text or ""
        if root.findtext("{*}IsTruncated") != "true":
            return
        token = root.findtext("{*}NextContinuationToken")
        if not token:
            raise ValueError("invalid bucket pagination")
    raise ValueError("too many bucket pages")

def newest(keys, now):
    choices = []
    for key in keys:
        match = KEY.fullmatch(key)
        if not match:
            continue
        try:
            stamp = dt.datetime.strptime(match[2],"%Y%m%dT%H%M").replace(tzinfo=dt.timezone.utc)
        except ValueError:
            continue
        if stamp.strftime("%Y/%m/%d") != match[1]:
            continue
        age = (now-stamp).total_seconds()
        if 0 <= age <= MAX_AGE:
            choices.append((stamp,key))
    if not choices:
        raise ValueError("no sufficiently recent RATE composite")
    return max(choices)

def colorize(values):
    import numpy as np
    # Valid dry cells are transparent; missing coverage explicitly grey.
    rgba = np.zeros((*values.shape,4),dtype=np.uint8)
    missing = ~np.isfinite(values) | (values < 0)
    rgba[missing] = (120,120,120,95)
    colors = [(0.1,(67,160,230,145)),(0.5,(31,150,103,170)),
              (2,(239,207,67,180)),(5,(240,129,46,195)),
              (10,(218,52,66,210)),(25,(146,56,162,220))]
    for threshold,color in colors:
        rgba[~missing & (values>=threshold)] = color
    return rgba

def convert(raw, expected):
    import h5py
    import numpy as np
    import rasterio
    from rasterio.crs import CRS
    from rasterio.transform import from_bounds
    from rasterio.warp import transform, reproject, Resampling
    from PIL import Image

    def text(value):
        return value.decode("ascii") if isinstance(value,bytes) else str(value)

    with h5py.File(io.BytesIO(raw),"r") as src:
        meta=src["what"].attrs
        stamp=dt.datetime.strptime(text(meta["date"])+text(meta["time"]),"%Y%m%d%H%M%S").replace(tzinfo=dt.timezone.utc)
        if abs((stamp-expected).total_seconds()) > 60:
            raise ValueError("ODIM observation timestamp disagrees with object key")
        where=src["where"].attrs
        crs=CRS.from_string(text(where["projdef"]))
        found=[]
        for dataset in src:
            if not re.fullmatch(r"dataset\d+",dataset):
                continue
            for name in src[dataset]:
                if not re.fullmatch(r"data\d+",name):
                    continue
                group=src[dataset][name]
                if text(group["what"].attrs.get("quantity",""))=="RATE":
                    found.append(group)
        if len(found)!=1:
            raise ValueError("expected exactly one RATE plane")
        group=found[0]
        attrs=group["what"].attrs
        ds=group["data"]
        if ds.ndim!=2 or ds.size>30_000_000 or ds.shape!=(int(where["ysize"]),int(where["xsize"])):
            raise ValueError("unexpected ODIM dimensions")
        counts=ds[:]
        rain=counts.astype(np.float32)*float(attrs["gain"])+float(attrs["offset"])
        rain[counts==attrs["undetect"]]=0
        rain[counts==attrs["nodata"]]=np.nan
        rain[(rain<0)|(~np.isfinite(rain))]=np.nan

        # ODIM corner coordinates are geographic, transformed to the stated
        # native projection. Validate rectangularity and known pixel dimensions.
        corners=["LL","UL","UR","LR"]
        xs,ys=transform(CRS.from_epsg(4326),crs,
            [float(where[c+"_lon"]) for c in corners],
            [float(where[c+"_lat"]) for c in corners])
        left,bottom,right,top=min(xs),min(ys),max(xs),max(ys)
        xscale,yscale=float(where["xscale"]),float(where["yscale"])
        if xscale<=0 or yscale<=0 or not np.isfinite(xs+ys).all():
            raise ValueError("invalid ODIM projection")
        if (abs(xs[0]-xs[1])>2*xscale or abs(xs[2]-xs[3])>2*xscale or
            abs(ys[0]-ys[3])>2*yscale or abs(ys[1]-ys[2])>2*yscale or
            abs(right-left-ds.shape[1]*xscale)>2*xscale or
            abs(top-bottom-ds.shape[0]*yscale)>2*yscale):
            raise ValueError("ODIM corner and scale mismatch")
        src_transform=from_bounds(left,bottom,right,top,ds.shape[1],ds.shape[0])

    dst_crs=CRS.from_epsg(3857)
    west,south,east,north=BOUNDS
    xx,yy=transform(CRS.from_epsg(4326),dst_crs,[west,east],[south,north])
    dst_transform=from_bounds(xx[0],yy[0],xx[1],yy[1],SHAPE[1],SHAPE[0])
    out=np.full(SHAPE,np.nan,dtype=np.float32)
    reproject(rain,out,src_transform=src_transform,src_crs=crs,src_nodata=np.nan,
              dst_transform=dst_transform,dst_crs=dst_crs,dst_nodata=np.nan,
              resampling=Resampling.nearest)
    if not np.isfinite(out).any():
        raise ValueError("composite has no valid coverage")
    stream=io.BytesIO()
    Image.fromarray(colorize(out),"RGBA").save(stream,format="PNG",optimize=True)
    return {"version":1,"source":"EUMETNET OPERA RATE","license":"CC BY 4.0",
            "observed":int(stamp.timestamp()),"bounds":list(BOUNDS),
            "image":base64.b64encode(stream.getvalue()).decode("ascii")}

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out",type=pathlib.Path,required=True)
    args=parser.parse_args()
    now=dt.datetime.now(dt.timezone.utc)
    keys=list(keys_for(now))+list(keys_for(now-dt.timedelta(days=1)))
    stamp,key=newest(keys,now)
    snapshot=convert(fetch(BUCKET+urllib.parse.quote(key,safe="/@"),MAX_DOWNLOAD),stamp)
    args.out.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w",dir=args.out.parent,delete=False) as file:
        tmp=pathlib.Path(file.name)
        try:
            json.dump(snapshot,file,separators=(",",":"))
            file.flush()
            os.fsync(file.fileno())
        except Exception:
            tmp.unlink(missing_ok=True)
            raise
    try:
        os.replace(tmp,args.out)
    finally:
        tmp.unlink(missing_ok=True)
    print("Published OPERA RATE observation",stamp.isoformat())

if __name__=="__main__":
    main()
