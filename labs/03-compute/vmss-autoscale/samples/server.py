"""Deliberately public, non-secret HTTP demo; Python standard library only."""
import json
import socket
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/healthz":
            body, content_type, status = b"ok\n", "text/plain", 200
        elif self.path == "/":
            body = json.dumps({
                "course": "AZ-104", "release": "v1", "instance": socket.gethostname()
            }).encode() + b"\n"
            content_type, status = "application/json", 200
        else:
            body, content_type, status = b"not found\n", "text/plain", 404
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass  # Do not fill the OS disk with health-probe access logs.


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 80), Handler).serve_forever()
