#!/bin/bash
set -e

# 1. Buat file konfigurasi rclone permanen di dalam container
mkdir -p /root/.config/rclone
cat <<EOF > /root/.config/rclone/rclone.conf
[b2]
type = s3
provider = Other
access_key_id = ${B2_KEY_ID}
secret_access_key = ${B2_APP_KEY}
endpoint = ${B2_ENDPOINT}
EOF

# 2. HTTP Health Check aman (port 8000) - membalas "OK" tanpa mengekspos folder
python3 -c '
from http.server import HTTPServer, BaseHTTPRequestHandler
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(b"OK")
    def do_HEAD(self):
        self.send_response(200)
        self.end_headers()
    def log_message(self, *args):
        pass
HTTPServer(("0.0.0.0", 8000), H).serve_forever()
' &

# 3. Jalankan bridge penerima backup dari CHR ke Backblaze B2 (lokal 127.0.0.1:9876)
python3 /chr/backup_bridge.py &

# 4. Jalankan Tailscale (IP tetap sama selama tailscaled.state ada di B2)
mkdir -p /var/lib/tailscale
STATE_RESTORED=0
if [ -n "$B2_BUCKET" ] && [ -n "$B2_KEY_ID" ]; then
    if rclone copyto "b2:${B2_BUCKET}/tailscaled.state" /var/lib/tailscale/tailscaled.state 2>/dev/null; then
        STATE_RESTORED=1
        echo "State Tailscale berhasil dipulihkan dari Backblaze B2."
    fi
fi

tailscaled --tun=userspace-networking --state=/var/lib/tailscale/tailscaled.state >/var/log/tailscaled.log 2>&1 &
sleep 5

if [ "$STATE_RESTORED" -eq 1 ]; then
    timeout 20s tailscale up --hostname="chr-koyeb" --accept-dns=false >/dev/null 2>&1 || true
elif [ -n "$TS_AUTHKEY" ]; then
    timeout 20s tailscale up --authkey="$TS_AUTHKEY" --hostname="chr-koyeb" --accept-dns=false >/dev/null 2>&1 || true
    if tailscale status >/dev/null 2>&1 && [ -n "$B2_BUCKET" ] && [ -n "$B2_KEY_ID" ]; then
        rclone copyto /var/lib/tailscale/tailscaled.state "b2:${B2_BUCKET}/tailscaled.state"
        echo "State Tailscale perdana disimpan ke Backblaze B2."
    fi
fi

# 5. Siapkan virtual drive FAT32 untuk CHR (terbaca sebagai disk1)
mkdir -p /tmp/config_drive

# 6. Cari dan unduh file .rsc terbaru (berdasarkan waktu modifikasi) dari Backblaze B2
if [ -n "$B2_BUCKET" ] && [ -n "$B2_KEY_ID" ]; then
    echo "Mencari file .rsc terbaru di Backblaze B2..."
    if RSC_LIST=$(rclone lsf --files-only --include "*.rsc" --format "tp" "b2:${B2_BUCKET}"); then
        LATEST_RSC=$(echo "$RSC_LIST" | sort -r | head -n 1 | cut -d';' -f2-)
        if [ -n "$LATEST_RSC" ]; then
            echo "Mengunduh backup terbaru: $LATEST_RSC"
            if ! rclone copyto "b2:${B2_BUCKET}/${LATEST_RSC}" /tmp/config_drive/autorun.rsc; then
                echo "Gagal mengunduh $LATEST_RSC dari B2!"
                touch /tmp/config_drive/download_failed.flag
            fi
        else
            echo "Belum ada file .rsc di bucket B2 (deploy perdana)."
        fi
    else
        echo "Gagal membaca daftar file dari Backblaze B2!"
        touch /tmp/config_drive/download_failed.flag
    fi
fi

# 7. Jalankan QEMU CHR + forward port Winbox (8291), SSH (2222->22), WebFig (8080->80)
exec qemu-system-x86_64 \
    -nographic \
    -m 256M \
    -smp 1 \
    -cpu qemu64 \
    -drive file=/chr/chr.img,format=raw,index=0,media=disk \
    -drive file=fat:rw:/tmp/config_drive,format=raw \
    -netdev user,id=net0,hostfwd=tcp:127.0.0.1:8291-:8291,hostfwd=tcp:127.0.0.1:2222-:22,hostfwd=tcp:127.0.0.1:8080-:80 \
    -device virtio-net-pci,netdev=net0
