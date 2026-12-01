# MikroTik CHR on Koyeb (Tailscale + Backblaze B2 Persistence)

Deploy **MikroTik Cloud Hosted Router (CHR)** di atas platform container **Koyeb** dengan akses manajemen tertutup melalui **Tailscale** serta sistem **Auto-Backup & Auto-Restore** otomatis ke **Backblaze B2** agar seluruh konfigurasi dan identitas VPN tetap bertahan meskipun container di-restart atau di-redeploy.

---

## Fitur Utama

* **Zero Public Attack Surface:** Port manajemen MikroTik (`8291` Winbox, `22` SSH, `80` WebFig) di-bind ketat ke `127.0.0.1` dan hanya dapat diakses dari jaringan privat **Tailscale** (`chr-koyeb:8291`).
* **Full State Persistence (Backblaze B2):**
  * Menyimpan dan memulihkan konfigurasi RouterOS (`backup.rsc`) secara otomatis setiap container booting (`on-boot-restore`) serta menjadwalkan backup harian (`periodic-backup-b2`).
  * Menyimpan `tailscaled.state` di Backblaze B2 sehingga alamat IP Tailscale (`100.x.y.z`) dan pengaturan *Disable key expiry* tidak berubah setelah container restart.
* **Safe HTTP Health Check (Port 8000):** Endpoint publik Koyeb hanya membalas teks polos `200 OK` tanpa mengekspos sistem file atau halaman login router.
* **Anti-Sleep Ready:** Kompatibel dengan ping HTTP berkala dari **Uptime Kuma** untuk mencegah *scale-to-zero* pada Koyeb.

---

## Arsitektur Sistem

```text
Internet / Uptime Kuma
        │
        ▼ (HTTPS :443 -> HTTP :8000)
┌─────────────────────────────────────────────────────────────┐
│ Koyeb Container                                             │
│                                                             │
│  ├── HTTP Health Check (0.0.0.0:8000) ──► Respon "OK"       │
│  ├── Tailscale Daemon (userspace-networking)                │
│  │     └── Meneruskan trafik Tailscale ke 127.0.0.1:8291    │
│  ├── backup_bridge.py (127.0.0.1:9876)                      │
│  │     ├── GET  /restore ◄── CHR tarik backup saat boot     │
│  │     └── POST /upload  ◄── CHR kirim backup ke B2         │
│  └── QEMU x86_64 (MikroTik CHR 7.16.2)                      │
│        ├── Gateway Host : 10.0.2.2 (akses ke :9876)         │
│        └── Port Forward : 127.0.0.1:8291 / 2222 / 8080      │
└──────────────┬──────────────────────────────────┬───────────┘
               │ (rclone S3 API)                  │ (WireGuard Mesh)
               ▼                                  ▼
        Backblaze B2                       Tailscale Network
   ├── backup.rsc                        (Winbox: chr-koyeb:8291)
   └── tailscaled.state
```

---

## Struktur Repository

| File | Fungsi |
| :--- | :--- |
| `Dockerfile` | Mengunduh image resmi MikroTik CHR, menginstal QEMU, `rclone`, Python 3, Tailscale, dan menjalankan proses *baking* image. |
| `bake_chr.py` | Menjalankan QEMU saat *build time*, mengatur password awal (`admin123`), dan menyuntikkan `init.rsc` langsung melalui konsol serial. |
| `init.rsc` | Skrip RouterOS bawaan berisi `auto-backup-b2`, `periodic-backup-b2` (interval `1d`), dan `on-boot-restore`. |
| `backup_bridge.py` | Layanan HTTP lokal (`127.0.0.1:9876`) yang menjembatani proses *upload* dan *restore* file `.rsc` antara CHR dan Backblaze B2. |
| `entrypoint.sh` | Orkestrator utama saat container berjalan: menyiapkan `rclone`, health check port `8000`, memulihkan state Tailscale & backup `.rsc` terbaru dari B2, lalu menjalankan QEMU CHR. |

---

## Prasyarat

1. **Bucket Backblaze B2:**
   * Buat bucket baru dengan visibilitas **Private** dan **Object Lock: Disabled** (agar file `backup.rsc` dan `tailscaled.state` dapat ditimpa).
   * Buat **Application Key** khusus untuk bucket tersebut dengan izin **`Read and Write`**.
   * Catat `keyID`, `applicationKey`, nama bucket, dan *S3 Endpoint* (contoh: `s3.us-west-004.backblazeb2.com`).
2. **Tailscale Auth Key:**
   * Buka **Tailscale Admin Console > Settings > Keys > Generate auth key**.
   * Aktifkan opsi **Reusable** (disarankan menggunakan ACL Tag seperti `tag:router` agar *key expiry* otomatis nonaktif permanen).

---

## Panduan Deployment di Koyeb

1. **Fork / Push Repository** ini ke akun GitHub Anda.
2. Buat **Web Service** baru di **Koyeb** dan hubungkan dengan repository GitHub tersebut (Builder: **Dockerfile**).
3. Tambahkan **Environment Variables** berikut pada pengaturan service Koyeb:

| Variable | Contoh Nilai | Keterangan |
| :--- | :--- | :--- |
| `B2_BUCKET` | `chr-koyeb-backup` | Nama bucket Backblaze B2 |
| `B2_KEY_ID` | `004123456789abcdef00000001` | Application Key ID (`Read and Write`) |
| `B2_APP_KEY` | `K004xxxxxxxxxxxxxxxxxxxxxxxxxxx` | Secret Application Key B2 |
| `B2_ENDPOINT` | `s3.us-west-004.backblazeb2.com` | Endpoint S3 Backblaze B2 (tanpa `https://`) |
| `TS_AUTHKEY` | `tskey-auth-kxxxxxxxxx-xxxxxxxx` | Auth Key Tailscale (`Reusable`) |

4. Pada bagian **Exposed Ports**, pastikan hanya port **`8000`** (Protokol: **HTTP**) yang diekspos.
5. Klik **Deploy** (atau saat update kode pilih **Create build** $\rightarrow$ **Trigger build**).
6. Tunggu proses *build* (~2–3 menit) dan *booting* emulasi QEMU non-KVM (~3 menit) hingga status berubah menjadi **Healthy**.

---

## Hardening & Konfigurasi Awal CHR (Wajib)

Setelah deploy perdana berstatus **Healthy**, lakukan langkah berikut satu kali untuk mengamankan router dan menyimpan backup perdana ke Backblaze B2:

1. Buka **Winbox** dan hubungkan ke **`chr-koyeb:8291`** (atau IP Tailscale `chr-koyeb`) dengan login default:
   * **User:** `admin`
   * **Password:** `admin123`
2. Buka menu **New Terminal**, ganti `PasswordKuatAnda` dengan password pilihan Anda, lalu jalankan perintah berikut:

```rsc
# 1. Ubah password admin dan kunci agar otomatis terpasang saat auto-restore
/user set admin password="PasswordKuatAnda"
/system scheduler add name="keep-admin-pass" start-time=startup interval=0s on-event="/user set admin password=\"PasswordKuatAnda\""

# 2. Matikan servis yang tidak digunakan & neighbor discovery
/ip service disable telnet,ftp,www,api,api-ssl
/ip neighbor discovery-settings set discover-interface-list=none
/tool mac-server set allowed-interface-list=none
/tool mac-server mac-winbox set allowed-interface-list=none

# 3. Simpan konfigurasi perdana ke Backblaze B2
/system script run auto-backup-b2
/log print where topics~"script"
```

3. Pastikan log menampilkan **`B2-BACKUP: Berhasil tersimpan ke Backblaze B2.`** serta file **`backup.rsc`** dan **`tailscaled.state`** sudah muncul di bucket Backblaze B2 Anda.
4. Buka **Tailscale Admin Console**, klik menu titik tiga pada node **`chr-koyeb`** $\rightarrow$ pilih **Disable key expiry**.

---

## Anti-Sleep (Keep-Alive)

Agar instance Koyeb tidak masuk ke mode tidur (*scale-to-zero*):
1. Buka dashboard **Uptime Kuma** (atau layanan monitoring HTTP lainnya).
2. Tambahkan monitor baru bertipe **HTTP(s)** yang mengarah ke URL publik Koyeb Anda (`https://<nama-service>.koyeb.app`).
3. Atur **Heartbeat Interval** ke **`60` detik**.

---

## Operasional & Troubleshooting

* **Backup Manual Setelah Mengubah Konfigurasi Router:**
  Setiap perubahan besar (firewall, VPN tunnel, routing, user) dapat langsung disimpan ke B2 tanpa menunggu jadwal harian dengan menjalankan:
  ```rsc
  /system script run auto-backup-b2
  ```
* **Memeriksa Status Backup & Restore:**
  ```rsc
  /log print where topics~"script"
  ```
* **Mengubah File di GitHub:**
  Setiap kali memperbarui `entrypoint.sh`, `bake_chr.py`, `init.rsc`, atau `backup_bridge.py`, pastikan memilih **Create build** $\rightarrow$ **Trigger build** saat melakukan *Redeploy* di Koyeb agar perubahan masuk ke dalam Docker *image*.
