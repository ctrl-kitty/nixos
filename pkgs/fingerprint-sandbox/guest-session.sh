set -eu

if [ "$AGENT_PERSISTENT" = 1 ]; then
    export NIX_REMOTE=local NIX_SSL_CERT_FILE="$SSL_CERT_FILE"
    export PATH="$HOME/.nix-profile/bin:$HOME/.local/state/nix/profile/bin:$PATH"
    for metadata in /etc/agent-base-closure /etc/agent-gui-closure; do
        [ -d "$metadata" ] || continue
        pins="/nix/var/nix/gcroots/${metadata##*/}"
        mkdir -p "$pins"
        nix-store --load-db < "$metadata/registration"
        for link in "$pins"/*; do
            if [ -L "$link" ]; then
                rm "$link"
            fi
        done
        while IFS= read -r path; do
            ln -s "$path" "$pins/${path##*/}"
        done < "$metadata/store-paths"
    done
fi

if [ "$AGENT_GUI" = 1 ]; then
    . /agent-gui-commands
    export DISPLAY=:1 XDG_SESSION_TYPE=x11
    export XDG_RUNTIME_DIR="/tmp/agent-runtime-$(id -u)"
    mkdir -m 700 "$XDG_RUNTIME_DIR"
    "$AGENT_XVNC" :1 -geometry 1600x900 -depth 24 -fp "$AGENT_X_FONTS" \
        -nolisten tcp -ac -rfbport 5900 -localhost no -SecurityTypes None \
        -AcceptCutText=0 -SendCutText=0 -noclipboard \
        -MaxDisconnectionTime 15 \
        >/tmp/agent-xvnc.log 2>&1 &
    display_pid=$!
    for attempt in 1 2 3 4 5; do
        "$AGENT_XCHECK" -display "$DISPLAY" >/dev/null 2>&1 && break
        kill -0 "$display_pid" 2>/dev/null || break
        sleep 1
    done
    if ! "$AGENT_XCHECK" -display "$DISPLAY" >/dev/null 2>&1; then
        cat /tmp/agent-xvnc.log >&2
        exit 125
    fi
    "$AGENT_WM" >/tmp/agent-openbox.log 2>&1 &
fi

if [ "$AGENT_READY" = 1 ]; then
    printf '\n[agent-vm-ready]\n'
fi

exec /bin/sh /sandbox-command
