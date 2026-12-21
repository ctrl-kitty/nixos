set -eu

mkdir -p /dev /proc /sys /etc /nix/var /var/lib/dbus /var/log /tmp /work /workspace
mount -t devtmpfs devtmpfs /dev
mount -t proc proc /proc
mount -t sysfs sysfs /sys

. /sandbox-settings
guest_home=/work/home
guest_directory=/work

finish() {
    printf '%s\n' "$1" > /dev/ttyS1
    sync
    poweroff -f
}

setup() {
    chmod 600 /dev/ttyS1 || return
    mkdir -p /dev/pts /dev/shm || return
    mount -t devpts -o mode=0620,ptmxmode=0666 devpts /dev/pts || return
    mount -t tmpfs -o mode=1777 tmpfs /dev/shm || return
    ln -s /proc/self/fd /dev/fd &&
        ln -s /dev/fd/0 /dev/stdin &&
        ln -s /dev/fd/1 /dev/stdout &&
        ln -s /dev/fd/2 /dev/stderr || return
    chmod 1777 /tmp || return
    "$GUEST_MODPROBE" ahci && "$GUEST_MODPROBE" sd_mod &&
        "$GUEST_MODPROBE" ext4 && "$GUEST_MODPROBE" e1000 || return
    for attempt in 1 2 3 4 5; do
        [ -b /dev/sda1 ] && break
        sleep 1
    done
    mount -t ext4 -o nosuid,nodev /dev/sda1 /work || return
    mkdir -p -m 700 "$guest_home" || return
    chown "$app_uid:$app_gid" "$guest_home" || return
    printf 'root:x:0:0:root:/root:/bin/sh\napp:x:%s:%s:app:%s:/bin/zsh\n' \
        "$app_uid" "$app_gid" "$guest_home" > /etc/passwd || return
    printf 'root:x:0:\napp:x:%s:\n' "$app_gid" > /etc/group || return
    chmod 444 /etc/machine-id || return
    ln -s /etc/machine-id /var/lib/dbus/machine-id || return
    hostname "$(cat /etc/hostname)" || return
    printf '127.0.0.1 localhost\n127.0.1.1 %s\n::1 localhost\n' "$(hostname)" > /etc/hosts || return
    if [ "$share_workspace" = 1 ]; then
        "$GUEST_MODPROBE" overlay || return
        mkdir -p -m 700 /work/data || return
        chown "$app_uid:$app_gid" /work/data || return
        "$GUEST_MODPROBE" virtio_pci && "$GUEST_MODPROBE" 9pnet_virtio && "$GUEST_MODPROBE" 9p || return
        mount -t 9p -o trans=virtio,version=9p2000.L,cache=none,nosuid,nodev workspace /workspace || return
        guest_directory=/workspace
    else
        chown "$app_uid:$app_gid" /work || return
    fi
    if [ "$proxy_network" = 1 ]; then
        setup_network || return
    elif [ "$gui_enabled" = 1 ]; then
        setup_link || return
    fi
    cd "$guest_directory"
}

setup_link() {
    ip link set lo up || return
    ip address add 10.0.2.15/24 dev eth0 || return
    ip link set eth0 up
}

setup_network() {
    "$GUEST_MODPROBE" tun && "$GUEST_MODPROBE" nft_reject_inet || return
    setup_link || return
    "$GUEST_TUN" --proxy http://10.0.2.2:2080 --tun agent-tun \
        --dns direct --verbosity warn --exit-on-fatal-error &
    tunnel_pid=$!
    for attempt in 1 2 3 4 5; do
        ip link show agent-tun >/dev/null 2>&1 && break
        kill -0 "$tunnel_pid" || return
        sleep 1
    done
    ip address add 192.0.2.1/32 dev agent-tun || return
    ip link set agent-tun up || return
    "$GUEST_NFT" -f - <<'RULES' || return
table inet agent_network {
    chain output {
        type filter hook output priority filter; policy accept;
        oifname "agent-tun" meta l4proto udp reject with icmpx type port-unreachable
    }
}
RULES
    ip route replace default dev agent-tun || return
    printf 'nameserver 127.0.0.1\noptions timeout:4 attempts:2\n' > /etc/resolv.conf || return
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt \
        "$GUEST_DNS" --listen=127.0.0.1 --port=53 --ipv6-disabled \
        --upstream=https://1.1.1.1/dns-query --cache >/var/log/dnsproxy.log 2>&1 &
    resolver_pid=$!
    for attempt in 1 2 3 4 5; do
        ss -H -lun 'sport = :53' | grep -q '127.0.0.1:53' && return 0
        kill -0 "$resolver_pid" 2>/dev/null || break
        sleep 1
    done
    cat /var/log/dnsproxy.log >&2
    return 1
}

if ! setup; then
    echo "Guest setup failed" >&2
    finish error
fi

status=0
set -- /usr/bin/env -i HOME="$guest_home" USER=app LOGNAME=app SHELL=/bin/zsh LANG=C.UTF-8 \
    TZ=Europe/Berlin TZDIR="$GUEST_ZONEINFO" \
    TERM="$terminal_type" TERMINFO=/usr/share/terminfo PATH="$GUEST_TOOLS" \
    AGENT_PERSISTENT="$share_workspace" \
    AGENT_GUI="$gui_enabled" AGENT_READY="$signal_ready" \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt GIT_SSL_CAINFO=/etc/ssl/certs/ca-certificates.crt \
    /bin/sh /agent-session
if [ "$share_workspace" = 1 ]; then
    export AGENT_DROP_PRIVILEGES="$GUEST_DROP_PRIVILEGES"
    set -- "$GUEST_UNSHARE" --mount --propagation private /bin/sh /agent-store "$app_uid" "$app_gid" "$@"
else
    set -- "$GUEST_SETPRIV" --reuid="$app_uid" --regid="$app_gid" --clear-groups --no-new-privs "$@"
fi
if [ "$interactive_console" = 1 ]; then
    stty rows "$terminal_rows" cols "$terminal_cols" </dev/ttyS0 || finish error
    "$GUEST_SETSID" -c -w "$@" </dev/ttyS0 >/dev/ttyS0 2>&1 || status=$?
else
    "$@" </dev/null >/dev/ttyS0 2>&1 || status=$?
fi
finish "$status"
