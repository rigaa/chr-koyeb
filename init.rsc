# 1. Script auto-backup ke Backblaze B2 via bridge host (mendukung file > 4KB)
/system script add name="auto-backup-b2" source={
:if ([:len [/file find name="restore_ok.txt"]] = 0) do={
/log warning "B2-BACKUP: Dibatalkan karena file restore_ok.txt belum ada."
:error "Restore not verified"
}
/export terse show-sensitive file=temp-backup.rsc
:delay 6s
:do {
/tool fetch url="http://10.0.2.2:9876/upload" http-method=post src-path=temp-backup.rsc http-header-field="Content-Type: text/plain" keep-result=no
/log info "B2-BACKUP: Berhasil tersimpan ke Backblaze B2."
} on-error={
/log error "B2-BACKUP: Gagal mengirim backup ke bridge host!"
}
/file remove [find name="temp-backup.rsc"]
}

# 2. Scheduler Auto-Backup setiap 1 hari
/system scheduler add name="periodic-backup-b2" start-time=startup interval=1d on-event=":delay 120s; /system script run auto-backup-b2"

# 3. Scheduler Auto-Restore saat booting via HTTP bridge (timeout hingga 120 detik)
/system scheduler add name="on-boot-restore" start-time=startup interval=0s on-event={
:local tries 0
:local fetched false
:while (($fetched = false) && ($tries < 30)) do={
:delay 4s
:set tries ($tries + 1)
:do {
/tool fetch url="http://10.0.2.2:9876/restore" dst-path=autorun.rsc
:set fetched true
} on-error={}
}
:if ($fetched = false) do={
/log error "B2-RESTORE: Bridge host tidak merespons! Auto-backup dikunci."
/file remove [find name="restore_ok.txt"]
} else={
:local content ""
:do { :set content [/file get autorun.rsc contents] } on-error={}
:if ([:find $content "# DOWNLOAD_FAILED"] = 0) do={
/log error "B2-RESTORE: Gagal mengunduh backup dari B2! Auto-backup dikunci."
/file remove [find name="autorun.rsc"]
/file remove [find name="restore_ok.txt"]
} else={
:if ([:find $content "# EMPTY_BACKUP"] = 0) do={
/log info "B2-RESTORE: Belum ada file backup di B2 (deploy perdana)."
/file remove [find name="autorun.rsc"]
/file print file=restore_ok
} else={
/log info "B2-RESTORE: Memulihkan konfigurasi dari Backblaze B2..."
/system script remove [find name="auto-backup-b2"]
/system scheduler remove [find name="periodic-backup-b2"]
/system scheduler remove [find name="on-boot-restore"]
:do {
/import file-name=autorun.rsc
:if ([:len [/system scheduler find name="keep-admin-pass"]] > 0) do={
/system scheduler run [find name="keep-admin-pass"]
}
/file print file=restore_ok
/log info "B2-RESTORE: Pemulihan selesai!"
} on-error={
/log error "B2-RESTORE: Terjadi error saat mengimpor autorun.rsc!"
/file remove [find name="restore_ok.txt"]
}
/file remove [find name="autorun.rsc"]
}
}
}
}
