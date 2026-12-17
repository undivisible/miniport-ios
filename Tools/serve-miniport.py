#!/usr/bin/env python3
"""Miniport local development fixture server.

Serves only the Examples/ directory over plain HTTP on a loopback port, so
MPResolver can exercise developer-mode (allowLocalHTTP) resolution locally.

Endpoints:
    /Store/tally.json  Signed native counter manifest for the minimal host
    /Store/pack.json   Signed web packing-list manifest for the minimal host
    /tally.json        Pocket Tally manifest (runtime: crepus)
    /pack.json         Pack Light manifest (runtime: crepus)
    /tally/ir.json     Pocket Tally Crepus IR (real schema, version 3)
    /pack/ir.json      Pack Light Crepus IR (real schema, version 3)
    /expo-notes.json   Expo Notes manifest (runtime: expo, exp:// devURL)
    /__changes         poll endpoint returning {"changed": bool, "rev": int}

Primary discovery mechanism is Bonjour advertisement:
    _miniport._tcp local.  port <PORT>, TXT path=/Store/tally.json

Run:
    python3 Tools/serve-miniport.py [--host 127.0.0.1] [--port 8787] [--no-bonjour]

Notes:
- The server defaults to loopback. Opt in to LAN access with --host 0.0.0.0.
- For Miniport.xcodeproj, use registry http://127.0.0.1:8787/Store and codes tally or pack.
- The root manifests and IR endpoints are retained for the legacy reference project.
- Changing any file under Examples/ bumps the revision served by /__changes;
  clients can long-poll /__changes for live IR updates.
- No third-party dependencies: Python stdlib only.
"""

import argparse
import json
import subprocess
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

EXAMPLES_DIR = Path(__file__).resolve().parent.parent / "Examples"
SERVICE_TYPE = "_miniport._tcp"
SERVICE_NAME = "miniport-dev"

_state_lock = threading.Lock()
_state = {"rev": 0}


def _bump_rev():
    with _state_lock:
        _state["rev"] += 1
        return _state["rev"]


def _current_rev():
    with _state_lock:
        return _state["rev"]


class MiniportHandler(BaseHTTPRequestHandler):
    server_version = "MiniportDevServer/1.0"

    def do_GET(self):
        path = self.path.split("?")[0]

        if path == "/__changes":
            self._handle_changes()
            return

        # Restrict serving to the Examples directory; no traversal.
        try:
            resolved = (EXAMPLES_DIR / path.lstrip("/")).resolve()
            resolved.relative_to(EXAMPLES_DIR.resolve())
        except ValueError:
            self._send_json(404, {"error": "not found"})
            return
        except OSError:
            self._send_json(400, {"error": "bad path"})
            return
        if not resolved.is_file():
            self._send_json(404, {"error": "not found"})
            return

        body = resolved.read_bytes()
        ctype = (
            "application/json"
            if resolved.suffix == ".json"
            else "application/octet-stream"
        )
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _handle_changes(self):
        # Long-poll: reply immediately when rev changes, or after 25s.
        timeout_at = time.time() + 25.0
        client_rev = 0
        try:
            client_rev = int(self.path.split("rev=")[-1].split("&")[0])
        except (ValueError, IndexError):
            client_rev = 0
        while time.time() < timeout_at:
            if _current_rev() != client_rev:
                self._send_json(200, {"changed": True, "rev": _current_rev()})
                return
            time.sleep(0.25)
        self._send_json(200, {"changed": False, "rev": _current_rev()})

    def _send_json(self, status: int, payload: dict):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        print(f"[miniport-dev] {self.address_string()} {fmt % args}")


class Watcher(threading.Thread):
    """Bumps the revision whenever any Examples file changes."""

    def __init__(self):
        super().__init__(daemon=True)
        self._snapshot = self._scan()

    def _scan(self):
        snap = {}
        for p in EXAMPLES_DIR.rglob("*"):
            if p.is_file():
                st = p.stat()
                snap[str(p)] = (st.st_mtime_ns, st.st_size)
        return snap

    def run(self):
        while True:
            time.sleep(1.0)
            now = self._scan()
            if now != self._snapshot:
                self._snapshot = now
                rev = _bump_rev()
                print(f"[miniport-dev] Examples changed; rev={rev}")


def advertise_bonjour(port: int):
    try:
        process = subprocess.Popen(
            ["/usr/bin/dns-sd", "-R", SERVICE_NAME, SERVICE_TYPE, "local.",
             str(port), "path=/Store/tally.json"]
        )
    except OSError as error:
        print(f"[miniport-dev] Bonjour unavailable: {error}; use the HTTP URL directly.")
        return None
    print(f"[miniport-dev] Bonjour registration started: {SERVICE_NAME}.{SERVICE_TYPE}")
    return process


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--port", type=int, default=8787)
    ap.add_argument("--host", default="127.0.0.1", help="Bind address; use 0.0.0.0 for LAN access")
    ap.add_argument("--no-bonjour", action="store_true")
    args = ap.parse_args()

    if not EXAMPLES_DIR.is_dir():
        raise SystemExit(f"Examples directory missing: {EXAMPLES_DIR}")

    server = ThreadingHTTPServer((args.host, args.port), MiniportHandler)
    port = server.server_address[1]

    bonjour = None
    if not args.no_bonjour:
        bonjour = advertise_bonjour(port)

    Watcher().start()
    print(f"[miniport-dev] Serving {EXAMPLES_DIR} on http://{args.host}:{port}")
    print("[miniport-dev] Minimal host: /Store/tally.json /Store/pack.json")
    print("[miniport-dev] Legacy endpoints: /tally.json /pack.json /expo-notes.json "
          "/tally/ir.json /pack/ir.json /__changes?rev=N")

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        if bonjour:
            bonjour.terminate()
            bonjour.wait()


if __name__ == "__main__":
    main()
