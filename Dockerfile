FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    qemu-system-x86 \
    qemu-utils \
    curl \
    unzip \
    python3 \
    rclone \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Install Tailscale static binary
RUN curl -fsSL https://pkgs.tailscale.com/stable/tailscale_latest_amd64.tgz -o /tmp/ts.tgz && \
    tar -xzf /tmp/ts.tgz -C /tmp && \
    mv /tmp/tailscale_*_amd64/tailscale /usr/local/bin/tailscale && \
    mv /tmp/tailscale_*_amd64/tailscaled /usr/local/bin/tailscaled && \
    rm -rf /tmp/ts.tgz /tmp/tailscale_*_amd64

# Download MikroTik CHR 7.16.2
WORKDIR /chr
RUN curl -L -o chr.img.zip https://download.mikrotik.com/routeros/7.16.2/chr-7.16.2.img.zip && \
    unzip chr.img.zip && \
    mv chr-7.16.2.img chr.img && \
    rm chr.img.zip

# Tanamkan script auto-restore & auto-backup ke dalam chr.img
RUN mkdir -p /chr/init_drive
COPY init.rsc /chr/init_drive/init.rsc
COPY bake_chr.py /chr/bake_chr.py
RUN python3 /chr/bake_chr.py && rm -rf /chr/init_drive /chr/bake_chr.py

COPY backup_bridge.py /chr/backup_bridge.py
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 8000
ENTRYPOINT ["/entrypoint.sh"]
