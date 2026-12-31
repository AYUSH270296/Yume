# A web server that answers requests for a part of a file.
import http.server, os, re, sys
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def do_GET(self):
        f = os.path.join(sys.argv[1], os.path.basename(self.path))
        if not os.path.exists(f): self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers(); return
        d = open(f, "rb").read(); m = re.match(r"bytes=(\d+)-(\d+)", self.headers.get("Range", "")); n = len(d)
        a, b = (int(m[1]), min(int(m[2]), n - 1)) if m else (0, n - 1)
        self.send_response(206 if m else 200); self.send_header("Content-Type", "application/vnd.apple.mpegurl" if self.path.endswith("m3u8") else "video/mp2t" if self.path.endswith("ts") else "video/mp4"); self.send_header("Content-Range", f"bytes {a}-{b}/{n}"); self.send_header("Content-Length", str(b - a + 1)); self.end_headers(); self.wfile.write(d[a:b + 1])
class S(http.server.ThreadingHTTPServer):
    def handle_error(self, *a): pass  # players hang up all the time
S(("127.0.0.1", 8125), H).serve_forever()
