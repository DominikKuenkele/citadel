import base64
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer

from render import Unreadable, render


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.reply(200, "application/json", b'{"status":"ok"}') if self.path == "/health" else self.reply(404, "application/json", b'{"error":"not found"}')

    def do_POST(self):
        if self.path != "/render":
            return self.reply(404, "application/json", b'{"error":"not found"}')
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        try:
            pdf = render(base64.b64decode(body["pdf"]), base64.b64decode(body["annotations"]))
        # Rendering depends on nothing but what is sent, so any failure is the input's and would
        # recur: it is refused, and Citadel moves on to other annotations.
        except Exception as problem:
            reason = str(problem) if isinstance(problem, Unreadable) else repr(problem)
            return self.reply(422, "application/json", json.dumps({"error": reason}).encode())
        self.reply(200, "application/pdf", pdf)

    def reply(self, status, content_type, data):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    HTTPServer(("", int(os.environ.get("PORT", "8000"))), Handler).serve_forever()
