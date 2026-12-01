from http.server import HTTPServer, BaseHTTPRequestHandler
import subprocess
import os

BUCKET = os.environ.get("B2_BUCKET", "")
LOCAL_FILE = "/tmp/latest_backup.rsc"

class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/upload":
            self.send_response(404)
            self.end_headers()
            return

        length = int(self.headers.get("Content-Length", 0))
        if length == 0:
            self.send_response(400)
            self.end_headers()
            return

        data = self.rfile.read(length)
        with open(LOCAL_FILE, "wb") as f:
            f.write(data)

        res = subprocess.run(
            ["rclone", "copyto", LOCAL_FILE, f"b2:{BUCKET}/backup.rsc"],
            capture_output=True, text=True
        )

        if res.returncode == 0:
            print("Backup berhasil di-upload ke Backblaze B2.", flush=True)
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"OK")
        else:
            print("Gagal upload ke B2:", res.stderr, flush=True)
            self.send_response(500)
            self.end_headers()
            self.wfile.write(res.stderr.encode())

if __name__ == "__main__":
    HTTPServer(("127.0.0.1", 9876), Handler).serve_forever()
