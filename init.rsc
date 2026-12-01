# 1. Script auto-backup ke Backblaze B2 via bridge host (10.0.2.2:9876)
/system script add name="auto-backup-b2" source={
    :global restoreDone
    :if ($restoreDone != true) do={
        /log warning "B2-BACKUP: Dibatalkan karena status restore belum valid."
        :error "Restore not verified"
    }

    /export show-sensitive file=temp-backup.rsc
    :delay 8s

    :do {
        /tool fetch url="http://10.0.2.2:9876/upload" \
            http-method=post \
            http-header-field="Content-Type: text/plain" \
            http-data=[/file get temp-backup.rsc contents] \
            keep-result=no
        /log info "B2-BACKUP: Berhasil tersimpan ke Backblaze B2."
    } on-error={
        /log error "B2-BACKUP: Gagal mengirim backup ke bridge host!"
    }

    /file remove [find name="temp-backup.rsc"]
}

# 2. Scheduler Auto-Backup setiap 1 hari (jeda 120 detik setelah boot agar restore tuntas)
/system scheduler add name="periodic-backup-b2" start-time=startup interval=1d on-event=":delay 120s; /system script run auto-backup-b2"

# 3. Scheduler Auto-Restore saat container Koyeb booting
/system scheduler add name="on-boot-restore" start-time=startup interval=0s on-event={
    :delay 10s
    :if ([:len [/file find name="disk1/download_failed.flag"]] > 0) do={
        /log error "B2-RESTORE: Gagal mengunduh backup dari B2! Auto-backup dikunci."
        :global restoreDone false
    } else={
        :if ([:len [/file find name="disk1/autorun.rsc"]] > 0) do={
            /log info "B2-RESTORE: Memulihkan konfigurasi dari Backblaze B2..."
            /system script remove [find name="auto-backup-b2"]
            /system scheduler remove [find name="periodic-backup-b2"]
            /system scheduler remove [find name="on-boot-restore"]
            /system scheduler remove [find name="keep-admin-pass"]
            /import file-name=disk1/autorun.rsc
            :global restoreDone true
            /log info "B2-RESTORE: Pemulihan selesai!"
        } else={
            /log info "B2-RESTORE: Belum ada file backup di B2 (deploy perdana)."
            :global restoreDone true
        }
    }
}
