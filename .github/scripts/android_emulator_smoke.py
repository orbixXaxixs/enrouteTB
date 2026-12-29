#!/usr/bin/env python3
"""Exercise the actual Android app UI in a fresh, isolated CI AVD.

No private profiles, account credentials, real route data or map downloads.
Successful launch alone is NOT a passed planner test. Every required page
must expose its own distinct accessible controls after actual navigation.
Screenshots and XML are saved for both success and failure.
"""
import argparse
import json
import re
import struct
import subprocess
import time
import xml.etree.ElementTree as ET
from pathlib import Path

PACKAGE = "de.akaflieg_freiburg.enroute.niederberg.test.stable"
DUMP_PATH = "/sdcard/nbg-emulator-ui.xml"
BOUNDS = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")

def normalize(v):
    return " ".join((v or "").casefold().split())

def labels(node):
    return tuple(normalize(node.get(k)) for k in ("text", "content-desc"))

def rect(node):
    m = BOUNDS.fullmatch(node.get("bounds",""))
    if not m:
        return None
    x1, y1, x2, y2 = map(int,m.groups())
    return (x1,y1,x2,y2) if x2>x1 and y2>y1 else None

def matching(tree, names, prefix=False, click=False):
    wanted = tuple(normalize(n) for n in names)
    nodes = []
    for node in tree.iter("node"):
        if node.get("visible-to-user") == "false" or not rect(node):
            continue
        if click and node.get("enabled") == "false":
            continue
        if any((v.startswith(n) if prefix else v==n) for v in labels(node) for n in wanted):
            nodes.append(node)
    # A clickable parent is preferable. Qt virtual accessibility labels can
    # appear as non-clickable child nodes, whose center is still tappable.
    if click:
        nodes.sort(key=lambda n:(n.get("clickable")!="true",n.get("ocr_complete")=="false"))
    return nodes[0] if nodes else None

def read_png_size(data):
    if len(data)<24 or data[:8]!=b"\x89PNG\r\n\x1a\n" or data[12:16]!=b"IHDR":
        raise RuntimeError("screencap did not return a PNG")
    return struct.unpack(">II",data[16:24])

def ocr_nodes(tsv, package, y_offset=0):
    """Build bounds from the current pixels, not guessed coordinates.
    Each token span stays within one OCR line; low-confidence text is ignored.
    """
    import csv
    lines = {}
    for row in csv.DictReader(tsv.splitlines(), delimiter="\t"):
        if row.get("level") != "5" or not row.get("text", "").strip():
            continue
        try:
            confidence = float(row["conf"])
            x, y, w, h = (int(row[k]) for k in ("left", "top", "width", "height"))
        except (ValueError, KeyError):
            continue
        if confidence < 65 or w <= 0 or h <= 0:
            continue
        y+=y_offset
        key = tuple(row[k] for k in ("page_num", "block_num", "par_num", "line_num"))
        lines.setdefault(key, []).append((row["text"], x, y, x+w, y+h))
    tree = ET.Element("hierarchy", {"source": "screenshot-ocr"})
    for words in lines.values():
        for i in range(len(words)):
            for j in range(i+1, min(len(words), i+9)+1):
                group = words[i:j]
                # Do not combine words across a large horizontal gap.
                if any(b[1]-a[3] > max(45, 2*(a[4]-a[2])) for a,b in zip(group,group[1:])):
                    break
                x1=min(a[1] for a in group); y1=min(a[2] for a in group)
                x2=max(a[3] for a in group); y2=max(a[4] for a in group)
                # A word span inside a sentence is not an independent button.
                left=i==0 or words[i][1]-words[i-1][3]>max(45,2*(words[i-1][4]-words[i-1][2]))
                right=j==len(words) or words[j][1]-words[j-1][3]>max(45,2*(words[j-1][4]-words[j-1][2]))
                ET.SubElement(tree, "node", {"ocr_complete":str(left and right).lower(), "text":" ".join(a[0] for a in group),
                    "bounds":f"[{x1},{y1}][{x2},{y2}]", "package":package,
                    "enabled":"true", "visible-to-user":"true", "source":"ocr"})
    return tree

def footer_ocr(png, package, language="eng+deu"):
    """Read the real footer pixels separately: sparse full-screen OCR can
    omit isolated white-on-dark Material actions. Preserve absolute bounds."""
    w,h=read_png_size(png)
    y=int(h*.78)
    crop=subprocess.run(["convert","png:-","-crop",f"{w}x{h-y}+0+{y}","+repage",
                         "-channel","G","-separate","+channel","-auto-level","png:-"],
                        input=png,capture_output=True,timeout=15,check=True).stdout
    result=subprocess.run(["tesseract","stdin","stdout","-l",language,"--psm","6","tsv"],
                          input=crop,capture_output=True,timeout=20,check=True)
    return ocr_nodes(result.stdout.decode(errors="replace"),package,y_offset=y)

def planner_tabs(tree,w,h):
    """Count tabs in the actual navigation strip, not words inside prose."""
    names=("Route","Briefing","Leistung","Navlog")
    nodes={}
    for name in names:
        candidates=[]
        for n in tree.iter("node"):
            r=rect(n)
            if (r and r[1]>=h*.75 and r[3]<=h and
                normalize(name) in labels(n) and n.get("visible-to-user")!="false"
                and n.get("ocr_complete")!="false"):
                candidates.append(n)
        # Native Qt can expose the same control and its nested label; remove
        # contained rectangles, without hiding genuinely separate buttons.
        unique={rect(n):n for n in candidates}
        outer=[n for r,n in unique.items() if not any(r!=q and q[0]<=r[0] and q[1]<=r[1]
                     and q[2]>=r[2] and q[3]>=r[3] for q in unique)]
        if len(outer)!=1:
            raise RuntimeError(f"Expected one {name} tab in navigation strip, got {len(outer)}")
        nodes[name]=outer[0]
    centers=[((rect(nodes[n])[0]+rect(nodes[n])[2])/2,(rect(nodes[n])[1]+rect(nodes[n])[3])/2) for n in names]
    if any(a[0]>=b[0] for a,b in zip(centers,centers[1:])) or max(y for x,y in centers)-min(y for x,y in centers)>h*.04:
        raise RuntimeError("Planner tabs must be aligned in Route/Briefing/Leistung/Navlog order")
    return nodes

class Smoke:
    def __init__(self, out):
        self.out=Path(out)
        self.out.mkdir(parents=True,exist_ok=True)
        self.results=[]
        self.last_tree=None
        self.last_xml=b""
        self.ocr_fallback=False

    def adb(self,*args, timeout=30, check=True, binary=False):
        result=subprocess.run(["adb",*args],capture_output=True,timeout=timeout)
        if check and result.returncode:
            raise RuntimeError(f"adb {args[0]} failed: {result.stderr.decode(errors='replace')[-600:]}")
        return result.stdout if binary else result.stdout.decode(errors="replace").strip()

    def shell(self,*args,**kw):
        return self.adb("shell",*args,**kw)

    def alive(self):
        if not self.shell("pidof",PACKAGE,check=False):
            raise RuntimeError("Enroute process is not running")

    def snapshot(self):
        # Remove the old dump to prevent accidentally matching stale content.
        self.shell("rm","-f",DUMP_PATH,check=False)
        self.shell("uiautomator","dump",DUMP_PATH,timeout=24)
        xml=self.adb("exec-out","cat",DUMP_PATH,binary=True)
        start=xml.find(b"<?xml")
        if start<0:
            start=xml.find(b"<hierarchy")
        if start<0:
            raise RuntimeError("Android accessibility dump not available")
        xml=xml[start:]
        tree=ET.fromstring(xml)
        nodes=list(tree.iter("node"))
        app_present=any(n.get("package")==PACKAGE for n in nodes)
        app_labels=any(n.get("package")==PACKAGE and any(labels(n)) and rect(n) for n in nodes)
        other_labels=any(n.get("package")!=PACKAGE and any(labels(n)) and rect(n) for n in nodes)
        if app_present and not app_labels and not other_labels:
            # Qt Android can expose only a SurfaceView even with accessibility enabled.
            # Read the actual screenshot; never mark an absent control as passed.
            # Preserve contrast for Material's pink action buttons by using
            # the green channel; pixel positions remain unchanged.
            png=subprocess.run(["convert","png:-","-channel","G","-separate","+channel",
                                "-auto-level","png:-"],input=self.screen(),capture_output=True,
                               timeout=15,check=True).stdout
            result=subprocess.run(["tesseract","stdin","stdout","-l","eng+deu","--psm","11","tsv"],
                                  input=png,capture_output=True,timeout=20,check=True)
            tree=ocr_nodes(result.stdout.decode(errors="replace"),PACKAGE)
            xml=ET.tostring(tree,encoding="utf-8")
            self.ocr_fallback=True
        self.last_tree=tree
        self.last_xml=xml
        return tree

    def wait(self, name, predicate, timeout=45):
        deadline=time.monotonic()+timeout
        last_error=""
        while time.monotonic()<deadline:
            self.alive()
            try:
                tree=self.snapshot()
                if predicate(tree):
                    return tree
            except (RuntimeError,ET.ParseError,subprocess.TimeoutExpired) as e:
                last_error=str(e)
            time.sleep(0.7)
        raise RuntimeError(f"Timed out waiting for {name}. {last_error}")

    def exists(self,tree,*names,prefix=False):
        return matching(tree,names,prefix=prefix) is not None

    def tap_node(self,node):
        x1,y1,x2,y2=rect(node)
        self.shell("input","tap",str((x1+x2)//2),str((y1+y2)//2))
        time.sleep(0.6)

    def tap(self,names,prefix=False,timeout=35):
        tree=self.wait("/".join(names),lambda t:matching(t,names,prefix=prefix,click=True) is not None,timeout)
        self.tap_node(matching(tree,names,prefix=prefix,click=True))

    def tap_footer(self,names):
        selected=[]
        def find(tree):
            png=self.screen()
            w,h=read_png_size(png)
            candidates=footer_ocr(png,PACKAGE) if tree.get("source")=="screenshot-ocr" else tree
            node=matching(candidates,names,click=True)
            if node is None or rect(node)[1]<h*.75:
                return False
            selected[:]=[node]
            return True
        self.wait("footer "+" / ".join(names),find,timeout=45)
        self.tap_node(selected[0])

    def tap_tab(self,name):
        selected=[]
        def find(tree):
            w,h=read_png_size(self.screen())
            selected[:]=[planner_tabs(tree,w,h)[name]]
            return True
        self.wait("tab "+name,find,timeout=45)
        self.tap_node(selected[0])

    def screen(self):
        return self.adb("exec-out","screencap","-p",binary=True,timeout=30)

    def save(self,name,orientation=None):
        self.alive()
        png=self.screen()
        w,h=read_png_size(png)
        if orientation=="portrait" and not h>w:
            raise RuntimeError(f"{name}: expected portrait but got {w}x{h}")
        if orientation=="landscape" and not w>h:
            raise RuntimeError(f"{name}: expected landscape but got {w}x{h}")
        (self.out/f"{name}.png").write_bytes(png)
        try:
            self.snapshot()
        except (RuntimeError,ET.ParseError,subprocess.TimeoutExpired):
            pass
        if self.last_xml:
            (self.out/f"{name}.xml").write_bytes(self.last_xml)
        self.results.append({"step":name,"result":"passed","width":w,"height":h})
        print("PASS:",name,w,h,flush=True)

    def onboarding_and_open_menu(self):
        # No simulated physical position or account is required. Decline
        # location/notification dialogs; accept the app's local test onboarding.
        deadline=time.monotonic()+150
        attempt=0
        while time.monotonic()<deadline:
            self.alive()
            try:
                t=self.snapshot()
            except (RuntimeError,ET.ParseError,subprocess.TimeoutExpired):
                continue
            if self.exists(t,"Flugplanung"):
                return
            node=matching(t,("Don't allow","Don’t allow","Deny","Nicht zulassen",
                            "Accept","Akzeptieren","Annehmen","Done","Fertig",
                            "OK"),click=True)
            if node is not None:
                self.tap_node(node)
                continue
            node=matching(t,("Main Menu","Main menu","Hauptmenü","Menü"),click=True)
            if node is not None:
                self.tap_node(node)
                continue
            # Map drawer icon has no text on some Qt versions. Only the drawer
            # opening may use a coordinate fallback; tests must still locate
            # the real Flugplanung entry and visible page controls afterwards.
            w,h=read_png_size(self.screen())
            # Do not tap behind an unrecognized first-run dialog. The map
            # drawer fallback is permitted only on a visible map screen.
            if t.get("source")=="screenshot-ocr" and self.exists(t,"Welcome!","Privacy","Download Maps","Willkommen!","Datenschutz","Karten herunterladen"):
                time.sleep(1)
                continue
            if t.get("source")=="screenshot-ocr" and not (
                self.exists(t,"Live-Hinweise",prefix=True) or self.exists(t,"No aviation map",prefix=True)
                or self.exists(t,"Keine Luftfahrtkarte",prefix=True)):
                time.sleep(1)
                continue
            if attempt%2==0:
                self.shell("input","tap",str(int(w*.065)),str(int(h*.16)))
            else:
                self.shell("input","swipe","2",str(h//2),str(w//2),str(h//2),"350")
            attempt+=1
            time.sleep(1.0)
        raise RuntimeError("Could not reach the application's real main menu")

    def scroll_to(self,names,prefix=False):
        for _ in range(7):
            t=self.snapshot()
            node=matching(t,names,prefix=prefix)
            if node is not None:
                # UIAutomator can expose scrolled-away nodes. Rect has to
                # intersect the realized screen, and be above nav controls.
                x1,y1,x2,y2=rect(node)
                w,h=read_png_size(self.screen())
                if x1<w and x2>0 and y1>=0 and y2<h*.91:
                    return node
            w,h=read_png_size(self.screen())
            self.shell("input","swipe",str(w//2),str(int(h*.74)),str(w//2),str(int(h*.28)),"500")
            time.sleep(0.5)
        raise RuntimeError("Could not scroll to "+"/".join(names))

    def run(self,apk):
        self.adb("logcat","-c")
        self.shell("settings","put","system","accelerometer_rotation","0")
        self.shell("settings","put","system","user_rotation","0")
        # Fresh data, no network/real aviation datasets. These commands apply
        # solely to the private CI AVD, never to the user's handset.
        self.shell("cmd","location","set-location-enabled","false",check=False)
        self.shell("svc","wifi","disable",check=False)
        self.shell("svc","data","disable",check=False)
        installed=self.adb("install","-r",str(apk),timeout=120)
        if "Success" not in installed:
            raise RuntimeError("APK install failed: "+installed)
        comp=self.shell("cmd","package","resolve-activity","--brief","-a","android.intent.action.MAIN",
                        "-c","android.intent.category.LAUNCHER","-p",PACKAGE).splitlines()[-1]
        if not comp.startswith(PACKAGE+"/"):
            raise RuntimeError("No matching launcher activity")
        started=self.shell("am","start","-W","-n",comp,timeout=90)
        if "Error" in started or "Exception" in started:
            raise RuntimeError("App launch failed")
        self.onboarding_and_open_menu()
        self.save("01_main_menu","portrait")
        self.tap(("Flugplanung",))
        t=self.wait("planner header and route",lambda t:self.exists(t,"Flugdaten") and
                    self.exists(t,"Noch keine Route") and self.exists(t,"Wegpunkt suchen"))
        self.assert_tabs(t)
        self.assert_unique(t,"Wegpunkt suchen")
        self.assert_unique(t,"Streckenprofil")
        for label in ("Strecke","Flugzeit","Reisehöhe","Bedarf"):
            if not self.exists(t,label):
                raise RuntimeError("Missing summary field: "+label)
        self.save("02_route","portrait")
        self.scroll_to(("Wegpunkte",))
        self.save("02b_route_list","portrait")
        self.tap(("Flugdaten",))
        self.wait("flight-data dialog",lambda t:self.exists(t,"Flugzeug wählen") and
                  self.exists(t,"Abflug (lokal)"))
        self.save("03_flight_data","portrait")
        self.scroll_to(("Beladung",))
        self.scroll_to(("Kraftstoff",))
        self.save("03b_flight_load_and_fuel","portrait")
        self.tap(("Close","Schließen"))
        t=self.wait("return to planner",lambda t:self.exists(t,"Noch keine Route"))
        self.assert_tabs(t)
        self.tap_tab("Briefing")
        t=self.wait("briefing body",lambda t:self.exists(t,"Streckenbriefing") and self.exists(t,"Hinweise"))
        self.assert_tabs(t)
        self.save("04_briefing","portrait")
        self.tap_tab("Leistung")
        t=self.wait("start performance",lambda t:self.exists(t,"Startleistung") and
                    self.exists(t,"Startrollstrecke / TORA") and self.exists(t,"Startstrecke / TODA"))
        self.assert_tabs(t)
        self.assert_unique(t,"Pistendaten ergänzen")
        self.save("05_start_performance","portrait")
        self.tap(("Pistendaten ergänzen",))
        self.wait("runway dialog",lambda t:self.exists(t,"Startleistung") and
                  self.exists(t,"Kein Routenendpunkt",prefix=True))
        self.save("06_runway_dialog","portrait")
        self.tap(("Close","Schließen"))
        self.scroll_to(("Kraftstoff",))
        self.save("06b_fuel","portrait")
        self.scroll_to(("Masse & Schwerpunkt",))
        self.save("06c_mass_balance","portrait")
        self.tap_tab("Navlog")
        t=self.wait("navlog body",lambda t:self.exists(t,"Navigationslog · wahre Kurse") and
                    self.exists(t,"Planungsentwurf / PDF"))
        self.assert_tabs(t)
        self.save("07_navlog","portrait")
        self.tap_tab("Leistung")
        self.shell("settings","put","system","user_rotation","1")
        deadline=time.monotonic()+30
        while time.monotonic()<deadline:
            w,h=read_png_size(self.screen())
            if w>h:
                break
            time.sleep(1)
        t=self.wait("landscape planner",lambda t:self.exists(t,"Flugdaten") and self.exists(t,"Kraftstoff"))
        self.assert_tabs(t)
        self.save("08_performance_landscape","landscape")
        self.assert_no_planner_errors()
        self.alive()

    def assert_unique(self,tree,label):
        # Deduplicate the same accessible element exposed as both text and
        # content description; distinct touch areas count as duplicates.
        bounds=set()
        w,h=read_png_size(self.screen())
        for node in tree.iter("node"):
            r=rect(node)
            if r and r[0]<w and r[1]<h and r[2]>0 and r[3]>0 and normalize(label) in labels(node) and node.get("visible-to-user")!="false" and node.get("ocr_complete")!="false":
                bounds.add(r)
        # Some Qt controls expose nested text at slightly different bounds.
        # Count only disjoint rectangles, never a containing parent + child.
        outer=[r for r in bounds if not any(r!=q and q[0]<=r[0] and q[1]<=r[1] and q[2]>=r[2] and q[3]>=r[3] for q in bounds)]
        if len(outer)!=1:
            raise RuntimeError(f"Expected one visible {label!r}, got {len(outer)} distinct bounds: {outer}")

    def assert_tabs(self,tree):
        w,h=read_png_size(self.screen())
        planner_tabs(tree,w,h)
        for label in ("enroute NBG · Demo","Reset","Flugplanung konnte nicht berechnet werden. Bitte erneut öffnen."):
            if self.exists(tree,label):
                raise RuntimeError("Unexpected planner UI: "+label)

    def assert_no_planner_errors(self):
        log=self.adb("logcat","-d","-v","brief",timeout=60)
        issue=re.compile(r"TypeError|ReferenceError|Cannot read|is not a function|Unable to assign|Binding loop|Cannot assign|NBG_PLANNER_SNAPSHOT",re.I)
        error_lines=[line for line in log.splitlines() if issue.search(line) and
                     ("nbgtrial/" in line.lower() or "NBG_PLANNER_SNAPSHOT" in line)]
        if error_lines:
            (self.out/"planner-binding-errors.txt").write_text("\n".join(error_lines),encoding="utf-8")
            raise RuntimeError("Planner runtime binding errors detected: "+error_lines[0][:300])

    def report(self,passed,error=None):
        (self.out/"test-result.json").write_text(json.dumps({
            "status":"passed" if passed else "failed",
            "checks":self.results,
            "screenshot_ocr_used":self.ocr_fallback,
            "error":error,
            "scope":"Clean x86_64 device; native UI smoke; no actual flight, private profile, PDF-save or ARM64 runtime test"
        },indent=2,ensure_ascii=False)+"\n",encoding="utf-8")

    def fail_evidence(self):
        try:
            (self.out/"failure.png").write_bytes(self.screen())
        except Exception:
            pass
        if self.last_xml:
            (self.out/"last-ui.xml").write_bytes(self.last_xml)

def self_test():
    xml="""<hierarchy><node text="Route" clickable="true" bounds="[1,2][3,4]"/>
      <node text="Flugplanung" enabled="false" bounds="[0,0][40,40]"/>
      <node content-desc="Flugplanung" clickable="true" enabled="true" bounds="[2,3][50,100]"/>
      <node text="Briefing (2)" bounds="[0,0][20,20]"/>
      <node text="Startleistung" bounds="[0,0][0,0]"/></hierarchy>"""
    t=ET.fromstring(xml)
    assert matching(t,("route",)) is not None
    assert rect(matching(t,("Flugplanung",),click=True))==(2,3,50,100)
    assert matching(t,("Briefing (",),prefix=True) is not None
    assert matching(t,("Startleistung",)) is None
    assert matching(t,("Flugdaten",)) is None
    header=b"\x89PNG\r\n\x1a\n"+struct.pack(">I",13)+b"IHDR"+struct.pack(">II",1080,1920)
    assert read_png_size(header)==(1080,1920)
    try:
        read_png_size(b"not PNG")
    except RuntimeError:
        pass
    else:
        raise AssertionError("Invalid screenshot accepted")
    tsv="level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext\n"+"5\t1\t1\t1\t1\t1\t10\t20\t50\t20\t95\tFlugplanung\n"+"5\t1\t2\t1\t1\t1\t60\t20\t50\t20\t20\tAccept\n"
    ocr=ocr_nodes(tsv,PACKAGE)
    assert matching(ocr,("Flugplanung",),click=True) is not None
    assert matching(ocr,("Accept",)) is None
    # ElementTree leaves have false truth value even if they represent a real
    # matched control. Exercise the *actual* wait/tap path on synthetic OCR.
    fake=object.__new__(Smoke)
    fake.alive=lambda: None
    fake.snapshot=lambda: ocr
    tapped=[]
    fake.tap_node=lambda node: tapped.append(rect(node))
    fake.tap(("Flugplanung",),timeout=0.1)
    assert tapped==[(10,20,60,40)], tapped
    tabs=ET.Element("hierarchy",{"source":"screenshot-ocr"})
    for n,x in zip(("Route","Briefing","Leistung","Navlog"),(10,260,510,760)):
        ET.SubElement(tabs,"node",{"text":n,"bounds":f"[{x},850][{x+90},890]","ocr_complete":"true"})
    ET.SubElement(tabs,"node",{"text":"Route","bounds":"[20,200][100,235]","ocr_complete":"true"})
    assert rect(planner_tabs(tabs,1000,1000)["Route"])==(10,850,100,890)
    ET.SubElement(tabs,"node",{"text":"Route","bounds":"[150,850][240,890]","ocr_complete":"true"})
    try:
        planner_tabs(tabs,1000,1000)
    except RuntimeError:
        pass
    else:
        raise AssertionError("duplicate actual tab was not detected")
    print("UI matcher, screenshot, OCR, wait/tap and tab-region regression self-test passed")

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--self-test",action="store_true")
    parser.add_argument("--apk",type=Path)
    parser.add_argument("--out",type=Path)
    args=parser.parse_args()
    if args.self_test:
        self_test()
        return
    if not args.apk or not args.apk.is_file() or not args.out:
        parser.error("Provide --apk and --out")
    smoke=Smoke(args.out)
    try:
        smoke.run(args.apk.resolve())
        smoke.report(True)
    except Exception as e:
        smoke.fail_evidence()
        smoke.report(False,str(e))
        raise

if __name__=="__main__":
    main()
