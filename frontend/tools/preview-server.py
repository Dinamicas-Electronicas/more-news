#!/usr/bin/env python3
"""Sirve el dist del frontend y hace proxy de /api al backend local.

Solo para desarrollo/pruebas visuales:

    python3 frontend/tools/preview-server.py [--port 5178] [--api http://127.0.0.1:8080]
"""
import argparse
import http.server
import os
import socketserver
import urllib.error
import urllib.request

ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "dist")
API = "http://127.0.0.1:8080"


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=ROOT, **kw)

    def log_message(self, fmt, *args):
        pass

    def _proxy(self, method):
        url = API + self.path
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else None
        req = urllib.request.Request(url, data=body, method=method)
        for key in ("Authorization", "Content-Type", "Accept"):
            if self.headers.get(key):
                req.add_header(key, self.headers[key])
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                data = resp.read()
                self.send_response(resp.status)
                for key, value in resp.getheaders():
                    if key.lower() in ("transfer-encoding", "connection", "content-length"):
                        continue
                    self.send_header(key, value)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
        except urllib.error.HTTPError as exc:
            data = exc.read()
            self.send_response(exc.code)
            self.send_header("Content-Type", exc.headers.get("Content-Type", "application/json"))
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        except Exception as exc:  # noqa: BLE001
            self.send_response(502)
            self.end_headers()
            self.wfile.write(str(exc).encode())

    def do_GET(self):
        if self.path.startswith("/api"):
            return self._proxy("GET")
        return super().do_GET()

    def do_POST(self):
        return self._proxy("POST")

    def do_PUT(self):
        return self._proxy("PUT")

    def do_DELETE(self):
        return self._proxy("DELETE")

    def do_PATCH(self):
        return self._proxy("PATCH")

    def end_headers(self):
        # SPA: cualquier ruta que no sea un fichero devuelve index.html.
        super().end_headers()

    def send_head(self):
        path = self.translate_path(self.path)
        if not os.path.exists(path) or os.path.isdir(path):
            if not self.path.startswith("/api"):
                self.path = "/index.html"
        return super().send_head()


def main():
    global API
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=5178)
    ap.add_argument("--api", default=API)
    args = ap.parse_args()
    API = args.api.rstrip("/")
    socketserver.TCPServer.allow_reuse_address = True
    with socketserver.TCPServer(("127.0.0.1", args.port), Handler) as httpd:
        print(f"http://127.0.0.1:{args.port} -> {API}", flush=True)
        httpd.serve_forever()


if __name__ == "__main__":
    main()
