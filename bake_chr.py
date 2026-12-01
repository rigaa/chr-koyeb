import subprocess
import time
import sys

proc = subprocess.Popen(
    [
        "qemu-system-x86_64",
        "-nographic",
        "-vga", "none",
        "-machine", "pc,accel=tcg,usb=off,vmport=off",
        "-m", "128M",
        "-smp", "1",
        "-cpu", "max",
        "-drive", "file=/chr/chr.img,if=virtio,format=raw,cache=unsafe,aio=threads",
        "-netdev", "user,id=net0",
        "-device", "virtio-net-pci,netdev=net0,romfile=",
        "-object", "rng-random,id=rng0,filename=/dev/urandom",
        "-device", "virtio-rng-pci,rng=rng0",
    ],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    bufsize=0
)

buf = b""
step = 0
start = time.time()

HARDENING_CMDS = [
    "/system package disable wireless,ipv6,hotspot,mpls",
    "/ip service disable telnet,ftp,www,api-ssl",
    "/ip neighbor discovery-settings set discover-interface-list=none",
    "/tool mac-server set allowed-interface-list=none",
    "/tool mac-server mac-winbox set allowed-interface-list=none",
    "/system logging set [find action=disk] action=memory",
]

while time.time() - start < 180:
    ch = proc.stdout.read(1)
    if not ch:
        break
    sys.stdout.buffer.write(ch)
    sys.stdout.buffer.flush()
    buf += ch

    if step == 0 and b"MikroTik Login:" in buf:
        time.sleep(0.5)
        proc.stdin.write(b"admin\r")
        proc.stdin.flush()
        step = 1
        buf = b""
    elif step == 1 and b"Password:" in buf:
        time.sleep(0.5)
        proc.stdin.write(b"\r")
        proc.stdin.flush()
        step = 2
        buf = b""
    elif step == 2 and b"software license" in buf:
        time.sleep(0.5)
        proc.stdin.write(b"n\r")
        proc.stdin.flush()
        step = 3
        buf = b""
    elif step == 3 and b"new password>" in buf:
        time.sleep(0.5)
        proc.stdin.write(b"admin123\r")
        proc.stdin.flush()
        step = 4
        buf = b""
    elif step == 4 and b"repeat new password>" in buf:
        time.sleep(0.5)
        proc.stdin.write(b"admin123\r")
        proc.stdin.flush()
        step = 5
        buf = b""
    elif step == 5 and b"] >" in buf:
        time.sleep(1.5)
        for cmd in HARDENING_CMDS:
            proc.stdin.write((cmd + "\r").encode())
            proc.stdin.flush()
            time.sleep(0.2)
        with open("/chr/init_drive/init.rsc", "r") as f:
            for raw_line in f:
                line = raw_line.strip()
                if not line or line.startswith("#"):
                    continue
                proc.stdin.write((line + "\r").encode())
                proc.stdin.flush()
                time.sleep(0.15)
        time.sleep(2)
        proc.stdin.write(b"/system shutdown\r")
        proc.stdin.flush()
        step = 6
        buf = b""
    elif step == 6 and b"Shutdown, yes?" in buf:
        time.sleep(0.5)
        proc.stdin.write(b"y\r")
        proc.stdin.flush()
        step = 7

proc.wait(timeout=30)
print("\nCHR image siap digunakan!")
