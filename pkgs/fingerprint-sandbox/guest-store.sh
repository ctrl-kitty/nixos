set -eu

uid=$1
gid=$2
shift 2
state=/work/.agent-nix

# The disk root is guest-root-owned. The application sees writes through
# the overlay, without access to the underlying upper/work directories.
mkdir -p -m 700 "$state" /run/agent
mkdir -p "$state/upper" "$state/work" "$state/var"
chown "$uid:$gid" "$state/upper" "$state/var"
cp "$AGENT_DROP_PRIVILEGES" /run/agent/drop-privileges
mount --bind "$state/var" /nix/var
mount -t overlay -o "nosuid,nodev,lowerdir=/nix/store,upperdir=$state/upper,workdir=$state/work" \
    overlay /nix/store
# No dynamically linked boot-store executable runs as root after this mount.
exec /run/agent/drop-privileges "$uid" "$gid" "$@"
