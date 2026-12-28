#!/usr/bin/env python3
"""Development/club service: serve one bounded cached snapshot behind an HTTPS proxy."""
# SPDX-License-Identifier: GPL-3.0-or-later
import argparse
import http.server
import json
import pathlib
import subprocess
import sys
import threading
import time

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out",type=pathlib.Path,default=pathlib.Path("/data/opera.json"))
    parser.add_argument("--port",type=int,default=8080)
    args=parser.parse_args()
    stop=threading.Event()
    def refresh():
        while not stop.is_set():
            try:
                subprocess.run([sys.executable,str(pathlib.Path(__file__).with_name("publish.py")),
                                "--out",str(args.out)],timeout=240,check=True)
            except (subprocess.SubprocessError,OSError) as exc:
                print("OPERA refresh failed:",exc,flush=True)
            stop.wait(300)
    worker=threading.Thread(target=refresh,daemon=True)
    worker.start()
    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path!="/opera.json":
                self.send_error(404)
                return
            try:
                with args.out.open("rb") as file:
                    body=file.read(4*1024*1024+1)
                if len(body)>4*1024*1024:
                    raise ValueError("oversized")
                stamp=json.loads(body)["observed"]
                if not 0<=time.time()-stamp<=1800:
                    raise ValueError("stale")
            except (OSError,ValueError,TypeError,KeyError):
                self.send_error(503,"No current radar observation")
                return
            self.send_response(200)
            self.send_header("Content-Type","application/json")
            self.send_header("Content-Length",str(len(body)))
            self.send_header("Cache-Control","no-store")
            self.end_headers()
            self.wfile.write(body)
    server=http.server.HTTPServer(("0.0.0.0",args.port),Handler)
    try:
        server.serve_forever()
    finally:
        stop.set()
        server.server_close()
if __name__=="__main__":
    main()
