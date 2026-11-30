#!/bin/bash
set -e

# 1. Konfigurasi rclone otomatis dari Environment Variables Koyeb
export RCLONE_CONFIG_B2_TYPE="s3"
export RCLONE_CONFIG_B2_PROVIDER="Other"
export RCLONE_CONFIG_B2_ACCESS_KEY_ID="$B2_KEY_ID"
export RCLONE_CONFIG_B2_SECRET_ACCESS_KEY="$B2_APP_KEY"
export RCLONE_CONFIG_B2_ENDPOINT="$B2_ENDPOINT"

# 2. Dummy HTTP server (port 8000) agar Health Check Koyeb selalu Healthy
python3 -m http.server 8000 &

# 3. Jalankan bridge penerima backup dari CHR ke Backblaze B2 (port 9876)
python3 /chr/backup_bridge.py &

# 4. Jalankan Tailscale (userspace networking + restore state agar IP permanen)
mkdir -p /var/lib/tailscale
if [ -n "$B2_BUCKET" ] && [ -n "$B2_KEY_ID" ]; then
    rclone copyto "b2:${B2_BUCKET}/tailscaled.state" /var/lib/tailscale/tailscaled.state 2>/dev/null || true
fi

tailscaled --tun=userspace-networking --state=/var/lib/tailscale/tailscaled.state &
sleep 3

if [ -n "$TS_AUTHKEY" ]; then
    if [ -f /var/lib/tailscale/tailscaled.state ]; then
        tailscale up --hostname="chr-koyeb" --accept-dns=false || \
        tailscale up --authkey="$TS_AUTHKEY" --hostname="chr-koyeb" --accept-dns=false
    else
        tailscale up --authkey="$TS_AUTHKEY" --hostname="chr-koyeb" --accept-dns=false
    fi

    if [ -n "$B2_BUCKET" ] && [ -n "$B2_KEY_ID" ]; then
        rclone copyto /var/lib/tailscale/tailscaled.state "b2:${B2_BUCKET}/tailscaled.state" || true
    fi
fi

# 5. Siapkan virtual drive FAT32 untuk CHR (terbaca sebagai disk1)
mkdir -p /tmp/config_drive

# 6. Cek dan unduh backup.rsc terbaru dari Backblaze B2
if [ -n "$B2_BUCKET" ] && [ -n "$B2_KEY_ID" ]; then
    echo "Memeriksa backup.rsc di Backblaze B2..."
    if rclone lsf "b2:${B2_BUCKET}/backup.rsc" | grep -q "backup.rsc"; then
        if ! rclone copyto "b2:${B2_BUCKET}/backup.rsc" /tmp/config_drive/autorun.rsc; then
            echo "Gagal mengunduh backup dari B2!"
            touch /tmp/config_drive/download_failed.flag
        fi
    else
        echo "Belum ada file backup.rsc di bucket B2 (deploy perdana)."
    fi
fi

# 7. Jalankan QEMU CHR + forward port Winbox (8291), SSH (2222->22), WebFig (8080->80)
exec qemu-system-x86_64 \
    -nographic \
    -m 256M \
    -smp 1 \
    -cpu qemu64 \
    -hda /chr/chr.img \
    -drive file=fat:rw:/tmp/config_drive,format=raw \
    -netdev user,id=net0,hostfwd=tcp:127.0.0.1:8291-:8291,hostfwd=tcp:127.0.0.1:2222-:22,hostfwd=tcp:127.0.0.1:8080-:80 \
    -device virtio-net-pci,netdev=net0
