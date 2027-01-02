"""Television for the tests. Raw channels /name.ts run in real time and allow one connection only, like many services.
HLS channels are at /name/live.m3u8. Usage: channels.py folder port, with folder/name/0.ts, 1.ts ... of 4 seconds each."""
import http.server, os, sys, threading, time
root, began, lock, busy = sys.argv[1], time.time(), threading.Lock(), {}
def parts(name): return sorted((f for f in os.listdir(os.path.join(root, name)) if f.endswith(".ts")), key=lambda f: int(f[:-3]))
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def give(self, code, d=b"", kind="video/mp2t"):
        self.send_response(code); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d)
    def do_GET(self):
        path = self.path.strip("/").split("/")
        if len(path) == 2:
            name, file = path; all = parts(name); last = int((time.time() - began) / 4) + 5
            if file == "live.m3u8":
                s = f"#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:5\n#EXT-X-MEDIA-SEQUENCE:{last - 5}\n"
                for n in range(last - 5, last): s += ("#EXT-X-DISCONTINUITY\n" if n % len(all) == 0 and n else "") + f"#EXTINF:4.0,\n{n}.ts\n"
                return self.give(200, s.encode(), "application/vnd.apple.mpegurl")
            return self.give(200, open(os.path.join(root, name, all[int(file[:-3]) % len(all)]), "rb").read())
        name = path[0][:-3]
        if not os.path.isdir(os.path.join(root, name)): return self.give(404)
        with lock:
            if time.time() < busy.get(name, 0): print("refused", name, flush=True); return self.give(403)
            busy[name] = time.time() + 1e9
        try:
            self.send_response(200); self.send_header("Content-Type", "video/mp2t"); self.send_header("Connection", "close"); self.end_headers()
            t, sent = time.time(), 0
            while True:
                for f in parts(name):
                    self.wfile.write(open(os.path.join(root, name, f), "rb").read()); self.wfile.flush(); sent += 4
                    while sent - (time.time() - t) > 6: # notice at once when the viewer leaves
                        time.sleep(0.2); self.connection.settimeout(0.01)
                        try:
                            if not self.connection.recv(1): return
                        except TimeoutError: pass
                        finally: self.connection.settimeout(20)
        except OSError: pass
        finally:
            self.close_connection = True; busy[name] = time.time() + 0.7 # the service needs a moment to notice
class S(http.server.ThreadingHTTPServer):
    daemon_threads = True
    def handle_error(self, *a): pass
S(("127.0.0.1", int(sys.argv[2])), H).serve_forever()
