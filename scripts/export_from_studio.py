# รับสคริปต์จาก Roblox Studio (HttpService:PostAsync) แล้วเขียนลงดิสก์
# ใช้ครั้งเดียวตอน export โค้ดออกจากเพลส — ปิดทันทีหลังใช้เสร็จ
import json, os, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 34873
count = {"n": 0, "bytes": 0}

class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        raw = self.rfile.read(length)
        try:
            data = json.loads(raw.decode("utf-8"))
            rel = data["path"].replace("\\", "/").lstrip("/")
            dest = os.path.normpath(os.path.join(ROOT, rel))
            if not dest.startswith(os.path.normpath(ROOT)):
                raise ValueError("path escapes root")
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            src = data["source"]
            with open(dest, "w", encoding="utf-8", newline="\n") as f:
                f.write(src)
            count["n"] += 1
            count["bytes"] += len(src)
            body = json.dumps({"ok": True, "written": count["n"]}).encode()
            self.send_response(200)
        except Exception as e:
            body = json.dumps({"ok": False, "error": str(e)}).encode()
            self.send_response(500)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        body = json.dumps({"ok": True, "written": count["n"], "bytes": count["bytes"]}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass

if __name__ == "__main__":
    print(f"export server: root={ROOT} port={PORT}", flush=True)
    HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
