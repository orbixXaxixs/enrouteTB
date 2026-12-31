#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""One-shot, local obstacle catalogue builder; non-authoritative planning aid."""
import argparse, csv, datetime as dt, json, math, re, sys, xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from pathlib import Path

LIMITS={"Windrad":0,"Funkmast":50,"Schornstein":50,"Turm":50,"Gebäude":100,"Strommast":60}
MAX_POINTS=60000
MAX_FILE=8*1024*1024

def metres(value):
    if value is None: return None
    m=re.fullmatch(r"\s*(\d+(?:[.,]\d+)?)\s*(m|ft)?\s*",str(value))
    if not m: return None
    v=float(m[1].replace(",","."))
    if m[2]=="ft": v*=0.3048
    return v if 0<v<=1000 else None

def osm_type(t):
    if t.get("generator:source")=="wind" and t.get("power")=="generator":return "Windrad"
    if t.get("power")=="tower":return "Strommast"
    if t.get("man_made")=="chimney":return "Schornstein"
    if t.get("man_made") in ("mast","communications_tower") or t.get("tower:type")=="communication":return "Funkmast"
    if t.get("man_made")=="tower" or t.get("building") in ("tower","bell_tower","water_tower"):return "Turm"
    if t.get("building") not in (None,"no","roof","construction"):return "Gebäude"
    return None

def osm_height(t,kind):
    if kind=="Windrad":
        a,b=metres(t.get("height:hub")),metres(t.get("rotor:diameter"))
        if a is not None and b is not None and a+b/2<=1000:return a+b/2
        # The generic height tag can denote hub height; don't assume rotor tip.
        return metres(t.get("height:tip"))
    return metres(t.get("height"))

def valid_coord(lat,lon):
    return math.isfinite(lat) and math.isfinite(lon) and 47<=lat<=56 and 5<=lon<=16

def record(ident,kind,lat,lon,height,source,geom="point"):
    return dict(id=ident,kind=kind,lat=lat,lon=lon,height_agl_m=height,source=source,geometry=geom)

def read_mastr(path,stats):
    # Status values from the same export's official catalogue: 35 operating,
    # 37 temporarily out of service (physical structure may remain).
    for _,el in ET.iterparse(path,events=("end",)):
        if el.tag!="EinheitWind":continue
        stats["MaStR inspected"]+=1
        status=el.findtext("EinheitBetriebsstatus")
        if status not in {"35","37"}:
            stats["MaStR other status"]+=1;el.clear();continue
        try: lat=float(el.findtext("Breitengrad",""));lon=float(el.findtext("Laengengrad",""))
        except (ValueError,TypeError):
            stats["MaStR no coordinates"]+=1;el.clear();continue
        if not valid_coord(lat,lon):
            stats["MaStR outside coordinate bounds"]+=1;el.clear();continue
        a,b=metres(el.findtext("Nabenhoehe")),metres(el.findtext("Rotordurchmesser"))
        h=a+b/2 if a is not None and b is not None and a+b/2<=1000 else None
        ident=el.findtext("EinheitMastrNummer","")
        if not re.fullmatch(r"SEE\d+",ident):
            stats["MaStR missing ID"]+=1;el.clear();continue
        yield record(ident,"Windrad",lat,lon,h,"MaStR")
        el.clear()

def read_osm(path,stats):
    import osmium
    class Handler(osmium.SimpleHandler):
        def __init__(self):super().__init__();self.rows=[]
        def add(self,obj,lat,lon,geom):
            t=obj.tags;kind=osm_type(t)
            if not kind:return
            if not valid_coord(lat,lon):stats["OSM coordinate invalid"]+=1;return
            h=osm_height(t,kind)
            if h is None and kind=="Gebäude" and not t.get("height"):
                # Don't count all houses with no height as actual tall buildings.
                return
            stats["OSM candidates"]+=1
            if h is not None and h<LIMITS[kind]:stats["Below threshold"]+=1;return
            if h is None and kind!="Windrad":
                # These are unclassified as to whether they meet the height filter.
                stats["OSM unknown height "+kind]+=1
                return
            self.rows.append(record(("n" if geom=="point" else "w")+str(obj.id),kind,lat,lon,h,"OSM",geom))
        def node(self,n):
            if n.location.valid() and osm_type(n.tags):self.add(n,n.location.lat,n.location.lon,"point")
        def way(self,w):
            k=osm_type(w.tags)
            if not k or k in ("Windrad","Strommast") or not w.is_closed() or osm_height(w.tags,k) is None:return
            if osm_height(w.tags,k)<LIMITS[k]:return
            try:
                pts=[(n.lat,n.lon) for n in w.nodes]
                # Representative point only, not a surveyed footprint.
                lat=(min(p[0] for p in pts)+max(p[0] for p in pts))/2
                lon=(min(p[1] for p in pts)+max(p[1] for p in pts))/2
                self.add(w,lat,lon,"footprint representative")
            except (osmium.InvalidLocationError,ValueError):stats["OSM invalid footprint"]+=1
    h=Handler();h.apply_file(str(path),locations=True,idx="flex_mem")
    return h.rows

def nearby(a,b):
    return math.hypot((a["lat"]-b["lat"])*111195,(a["lon"]-b["lon"])*111195*math.cos(math.radians((a["lat"]+b["lat"])/2)))

def dedup(rows,stats):
    # Grid lookup; only combine same-type nearby records. MaStR wind coordinates
    # are the primary source; retain the larger explicitly documented height.
    buckets=defaultdict(list);out=[]
    for r in sorted(rows,key=lambda a:(a["source"]!="MaStR",a["id"])):
        x,y=math.floor(r["lon"]*1000),math.floor(r["lat"]*1000)
        candidates=[]
        for i in (-1,0,1):
            for j in (-1,0,1):candidates.extend(buckets[(r["kind"],x+i,y+j)])
        matches=[a for a in candidates if nearby(a,r)<=(30 if a["source"]!=r["source"] and r["kind"]=="Windrad" else 3)]
        if matches:
            a=min(matches,key=lambda a:nearby(a,r));h=r["height_agl_m"]
            if h is not None and (a["height_agl_m"] is None or h>a["height_agl_m"]):
                a["height_agl_m"]=h;a["height_source"]=r["source"]
            stats["Merged nearby"]+=1;continue
        r["height_source"]=r["source"];buckets[(r["kind"],x,y)].append(r);out.append(r)
    return out

class Terrain:
    def __init__(self,paths):
        import rasterio
        from pyproj import Transformer
        self.tiles=[]
        for path in paths:
            ds=rasterio.open(path)
            if ds.crs is None or ds.count!=1 or max(ds.res)>200:raise ValueError("unsupported terrain raster")
            self.tiles.append((ds,ds.read(1,masked=True),Transformer.from_crs("EPSG:4326",ds.crs,always_xy=True)))
        self.tiles.sort(key=lambda t:max(t[0].res))
    def elevation(self,lat,lon):
        for ds,arr,tr in self.tiles:
            x,y=tr.transform(lon,lat);i,j=ds.index(x,y)
            if i<1 or j<1 or i>=ds.height-1 or j>=ds.width-1:continue
            if bool(arr.mask[i,j]) if getattr(arr.mask,"ndim",0)==2 else bool(arr.mask):continue
            section=arr[i-1:i+2,j-1:j+2]
            if section.count()!=9:continue
            # Maximum of adjacent samples is deliberately conservative, but not
            # a validated bound on terrain between samples.
            v=float(section.max())
            if math.isfinite(v) and -1000<v<5000:return v,max(ds.res)
        return None,None
    def close(self):
        for ds,_,_ in self.tiles:ds.close()

def build(args):
    stats=Counter();rows=[]
    if args.mastr:rows.extend(read_mastr(args.mastr,stats))
    for p in args.osm:rows.extend(read_osm(p,stats))
    rows=dedup(rows,stats);terrain=Terrain(args.terrain)
    points=[];details=[];excluded=0
    for r in rows:
        h=r["height_agl_m"]
        ground,res=terrain.elevation(r["lat"],r["lon"])
        top=math.ceil((ground+h)/0.3048) if ground is not None and h is not None else None
        if top is None or not -2000<=top<=40000:
            excluded+=1;stats["Unresolved altitude "+r["kind"]]+=1;top=None
        else:
            points.append(dict(id=f'{r["kind"]} {r["source"]}:{r["id"]} (ca.)',lat=round(r["lat"],7),lon=round(r["lon"],7),topFtMSL=top))
            stats["Imported "+r["kind"]]+=1
            stats[f"Terrain resolution {res:g} m"]+=1
        details.append(dict(**r,terrain_m=ground,terrain_grid_m=res,top_ft_msl=top))
    terrain.close()
    if not points or len(points)>MAX_POINTS:raise ValueError("no valid points or limit exceeded; use regional extracts")
    keys=[p["id"] for p in points]
    if len(set(keys))!=len(keys):raise ValueError("duplicate IDs")
    day=dt.date.fromisoformat(args.date)
    # This is a review deadline, not provider validity or certification.
    end=day+dt.timedelta(days=90)
    meta=dict(format="enroute-obstacles-v1",source=args.source,edition=f"Experimental {day.isoformat()}",coverage=args.coverage,
        license=args.license,validFrom=day.isoformat(),validThrough=end.isoformat(),excluded=excluded+sum(v for k,v in stats.items() if k.startswith("OSM unknown height") or k in ("MaStR no coordinates","MaStR outside coordinate bounds","OSM invalid footprint")),points=points)
    payload=json.dumps(meta,ensure_ascii=False,separators=(",",":"),allow_nan=False).encode()
    if len(payload)>MAX_FILE:raise ValueError("exceeds app size limit")
    args.output.mkdir(parents=True,exist_ok=True)
    (args.output/"obstacles.json").write_bytes(payload)
    with (args.output/"catalogue.csv").open("w",encoding="utf-8",newline="") as f:
        writer=csv.DictWriter(f,fieldnames=["id","kind","lat","lon","height_agl_m","source","geometry","height_source","terrain_m","terrain_grid_m","top_ft_msl"])
        writer.writeheader();writer.writerows(details)
    report=dict(count=len(points),excluded=meta["excluded"],coverage=args.coverage,source=args.source,license=args.license,review_by=end.isoformat(),stats=dict(stats))
    (args.output/"quality.json").write_text(json.dumps(report,ensure_ascii=False,indent=2))
    print(json.dumps(report,ensure_ascii=False,indent=2))

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--mastr",type=Path);p.add_argument("--osm",type=Path,action="append",default=[])
    p.add_argument("--terrain",type=Path,action="append",required=True);p.add_argument("--output",type=Path,required=True)
    for k in ("date","source","coverage","license"):p.add_argument("--"+k,required=True)
    a=p.parse_args()
    if not a.mastr and not a.osm:p.error("provide at least one source")
    build(a)

if __name__=="__main__":main()
