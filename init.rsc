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

# 3. Scheduler Auto-Restore saat container Koyeb booting (tunggu disk1 siap hingga 45 detik)
/system scheduler add name="on-boot-restore" start-time=startup interval=0s on-event={
    :local tries 0
    :while (([:len [/file find name~"disk1"]] = 0) && ($tries < 15)) do={
        :delay 3s
        :set tries ($tries + 1)
    }
    :delay 3s

    :if ([:len [/file find name~"download_failed.flag"]] > 0) do={
        /log error "B2-RESTORE: Gagal mengunduh backup dari B2! Auto-backup dikunci."
        :global restoreDone false
    } else={
        :if ([:len [/file find name~"autorun.rsc"]] > 0) do={
            /log info "B2-RESTORE: Memulihkan konfigurasi dari Backblaze B2..."
            /system script remove [find name="auto-backup-b2"]
            /system scheduler remove [find name="periodic-backup-b2"]
            /system scheduler remove [find name="on-boot-restore"]
            /system scheduler remove [find name="keep-admin-pass"]
            :do {
                /import file-name=disk1/autorun.rsc
                /system scheduler run [find name="keep-admin-pass"]
                :global restoreDone true
                /log info "B2-RESTORE: Pemulihan selesai!"
            } on-error={
                /log error "B2-RESTORE: Terjadi error saat mengimpor disk1/autorun.rsc!"
                :global restoreDone false
            }
        } else={
            /log info "B2-RESTORE: Belum ada file backup di B2 (deploy perdana)."
            :global restoreDone true
        }
    }
}
