from http.server import HTTPServer, BaseHTTPRequestHandler
import subprocess
import shutil
import os

BUCKET = os.environ.get("B2_BUCKET", "")
LOCAL_BACKUP = "/tmp/latest_backup.rsc"
AUTORUN_FILE = "/tmp/autorun.rsc"
FAILED_FLAG = "/tmp/download_failed.flag"

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/restore":
            self.send_response(404)
            self.end_headers()
            return

        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.end_headers()

        if os.path.exists(FAILED_FLAG):
            self.wfile.write(b"# DOWNLOAD_FAILED\n")
        elif os.path.exists(AUTORUN_FILE):
            with open(AUTORUN_FILE, "rb") as f:
                self.wfile.write(f.read())
        else:
            self.wfile.write(b"# EMPTY_BACKUP\n")

    def do_POST(self):
        if self.path != "/upload":
            self.send_response(404)
            self.end_headers()
            return

        length = int(self.headers.get("Content-Length", 0))
        print(f"B2-BRIDGE: Menerima POST /upload ({length} bytes)...", flush=True)
        if length == 0:
            print("B2-BRIDGE: Payload kosong ditolak.", flush=True)
            self.send_response(400)
            self.end_headers()
            return

        data = self.rfile.read(length)
        with open(LOCAL_BACKUP, "wb") as f:
            f.write(data)

        res = subprocess.run(
            ["rclone", "copyto", LOCAL_BACKUP, f"b2:{BUCKET}/backup.rsc"],
            capture_output=True, text=True
        )

        if res.returncode == 0:
            shutil.copyfile(LOCAL_BACKUP, AUTORUN_FILE)
            if os.path.exists(FAILED_FLAG):
                os.remove(FAILED_FLAG)
            print(f"B2-BRIDGE: Backup berhasil di-upload ke B2 ({length} bytes).", flush=True)
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"OK")
        else:
            print(f"B2-BRIDGE: Gagal upload ke B2 (rc={res.returncode}): {res.stderr}", flush=True)
            self.send_response(500)
            self.end_headers()
            self.wfile.write(res.stderr.encode())

    def log_message(self, *args):
        pass

if __name__ == "__main__":
    print("B2-BRIDGE: Listening on 0.0.0.0:9876", flush=True)
    HTTPServer(("0.0.0.0", 9876), Handler).serve_forever()
