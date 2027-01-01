
# NixOS flake

This repo contains a flake-based NixOS configuration intended to be reused across multiple machines.

## Install / switch

1) Clone this repo onto the target machine.

2) Generate host hardware config (first time on a machine):

```bash
sudo nixos-generate-config --show-hardware-config > hosts/<host>/hardware-configuration.nix
```

Replace `<host>` with one of the flake hosts (see `hosts/`).

3) Build and switch:

```bash
sudo nixos-rebuild switch --flake .#<host>
```

Examples:

```bash
sudo nixos-rebuild switch --flake .#laptop
sudo nixos-rebuild switch --flake .#desktop
```

Optional: verify evaluation/build without switching:

```bash
nix flake show
sudo nixos-rebuild build --flake .#<host>
```

## Git on both hosts

Edit `secrets/git.yaml` with `nix shell nixpkgs#sops -c sops edit secrets/git.yaml`.
The `gitconfig` entry contains the default identity, proxy settings and conditional
includes. Keep the work includes pointing to `/run/secrets/gitconfig-work`.
The `gitconfig-work` entry holds the work identity and SSH signing settings.
Each device needs its own signing key available at the configured path.
Git aliases and Delta settings live in `modules/classic/git.nix`.

Commit the encrypted file, pull on the other device and rebuild each host.
Home Manager links `~/.gitconfig` to the read-only SOPS secret, so use SOPS
for shared edits instead of `git config --global`. Repository-local overrides
still take precedence.

On the first switch Home Manager backs up an existing `~/.gitconfig` as
`~/.gitconfig.hmbackup`. That backup and any previously included files remain
plaintext. Check `git config --get user.email` in personal and work repositories
before removing unneeded copies.

## Xray on both hosts

The system service starts at boot. Use HTTP or SOCKS5h on `127.0.0.1:2080`.
The original loopback listeners are available at `10808` (SOCKS) and `10809`
(HTTP). Applications must use a proxy to follow these routes.

The outbound and work destinations live in `secrets/xray.json`. Edit with
`nix shell nixpkgs#sops -c sops edit secrets/xray.json`. The three values
are JSON strings containing one outbound object and two arrays. SOPS renders
the config under `/run/secrets` and systemd passes it to Xray as a credential.
Work traffic requires a separate SOCKS5 service on `127.0.0.1:1080`. Use
SOCKS5h or HTTP CONNECT to let it resolve work hostnames. Matching requests
fail when that service is offline.

Docker host networking uses the loopback address. For default and Compose
bridges, map the host gateway and opt into the proxy in the client.

```bash
docker run --rm --add-host host.docker.internal:host-gateway curlimages/curl:8.11.1 \
  --proxy socks5h://host.docker.internal:2080 https://example.com/
```

In Compose, use `extra_hosts: ["host.docker.internal:host-gateway"]` and
set `HTTPS_PROXY=http://host.docker.internal:2080` for HTTP clients.

## Run an agent in a project VM

The DeskNix configuration installs `agent` as a system command. Start it
from the project you want the agent to edit:

```bash
cd /path/to/project
agent
agent git status
agent --offline
```

In a terminal, `agent` shows boot progress, then reports the workspace,
network mode, and persistent storage before opening zsh. It uses the DeskNix
Starship theme, aliases, completion, highlighting, autosuggestions, fzf bindings,
and zoxide. A purple `VM` label and cyan directory identify the guest.
Guest zsh history stays with the project. The guest uses `Europe/Berlin`.
Pass a command and its
arguments after `agent` to run it directly. The guest includes Bash, Git,
curl, and BusyBox. Use the absolute `/nix/store/.../bin/...` path for an
application built by Nix. The launcher includes its runtime closure in the
boot image. With `--file -- ./script.sh` it copies a single executable file.
Once the command is installed, the VM starts without KVM or sudo.

The current host directory mounts read-write at `/workspace`, and the
command starts there. Changes to this tree, including deletions, immediately
affect the host project. The guest home and `/work/data` persist on an 8 GiB
sparse disk under `${XDG_STATE_HOME:-$HOME/.local/state}/fingerprint-sandbox`.
The launcher selects the disk by the absolute project path and permits one
VM per project at a time. Other guest system files are recreated at boot.

TCP and DNS use the HTTP proxy at `127.0.0.1:2080` on the host. A guest TUN
routes TCP automatically, including applications that ignore proxy
environment variables. The guest resolver sends DNS-over-HTTPS to Cloudflare
through the same proxy. QEMU
has a separate host network namespace, and its Unix-socket bridge accepts
HTTP CONNECT only to public IPv4 addresses. The guest rejects outbound UDP
before the TUN, so applications can fall back to TCP. The local DNS resolver
still accepts UDP and sends DNS-over-HTTPS upstream. IPv6 and ICMP have no
external route. If the proxy is unavailable at launch, the launcher exits.
Use `agent --offline` to open the same project and state without internet.
The network policy of the host proxy determines its own upstream egress.

The guest boots a Linux kernel with a Nix-built initramfs. Project VMs have
their own single-user Nix store and profile on the project disk. Install a
package inside the guest shell, for example:

```bash
nix profile add github:NixOS/nixpkgs/nixos-26.11#hello
hello
```

For graphical programs, `agent --gui` opens a guest terminal in a private VNC
window. The desktop uses Openbox and Mesa llvmpipe for software OpenGL.
The host viewer scales the fixed 1600×900 guest desktop to fit its window
without sending host window dimensions back to the guest. Clipboard sharing
is disabled, and the guest retains the same project mount and proxy policy.
For example, after installing a browser into the guest profile, run it from
the project directory with `agent --gui firefox`. Use `agent --gui --offline`
to open the desktop with external networking disabled.

The guest refreshes its Machine ID, hostname, SMBIOS identifiers, MAC, and
the virtual disk's hardware serial and WWN at launch. Filesystem and
partition UUIDs are stable for the persistent disk. Interactive output
supports colors and cursor movement. Terminal-specific sequences are filtered,
so some full-screen interfaces may render differently.

### Disposable offline runs

When running `fingerprint-sandbox` directly without `--agent`, the guest uses
a fresh disk and runs without a shared directory, internet access, or
interactive input.

```bash
cd ~/.dotfiles/nixos
nix run 'path:.#fingerprint-sandbox' -- -- sh -c 'hostname; cat /etc/machine-id; ip link'
nix run 'path:.#fingerprint-sandbox' -- --file -- ./example.sh first-argument
```

The disposable disk's filesystem and partition UUIDs change every run.
Both modes run the application as an unprivileged guest user and return its
exit status. An application can identify QEMU and measure timing.

## Login screen and Xwayland

Both hosts use GDM with Niri as the default session. The login screen has a plain
graphite background, Inter typography, a compact form, and a 24-hour clock.
Form dimensions use font-relative units and follow each display's scaling.
English and Russian keyboard layouts are available. Customize it in
`modules/graphic/gdm.nix`; GNOME's high-contrast theme remains available through
the accessibility menu.

The desktop's GDM monitor layout is defined in `hosts/desktop/graphics.nix`:
the right 4K monitor is primary at 100 Hz / 150%, and the left 1080p monitor runs
at 60 Hz / 100%, with their bottom edges aligned. Current connections are `DP-2`
(MQ2719-B) and `HDMI-A-2` (PHL 243V7). GDM uses its own `monitors.xml` in logical
coordinates and matches connector names as well as monitor identities; update
its connectors after moving cables. Niri's separate
`home/modules/niri/desktop-outputs.kdl` matches monitor identities only, so its
layout follows port changes and the 4K monitor receives focus at startup.

The MQ2719-B can stay black after boot even while the GPU reports it active;
lowering the refresh rate to 60 Hz did not resolve this. On the desktop, GDM
now runs `hosts/desktop/gdm_monitor_wake.py` once when its compositor starts.
It disables only that monitor for three seconds, then restores its mode,
scaling, position and primary status. The Philips remains active. This repeats
the software reconnect that recovered a live black screen without using the
monitor's power button. The helper uses temporary Mutter configurations,
matches the monitor's identity, and skips the cycle if no other display is
active. It is a startup workaround; its effect across GDM and Niri still needs
confirmation after applying the configuration and rebooting.

`modules/graphic/niri.nix` uses xwayland-satellite from NixOS 26.11.
[Version 0.8.3](https://github.com/Supreeeme/xwayland-satellite/releases/tag/v0.8.3)
includes the Steam and Unity popup-focus fix.

To apply the display-manager change at the next boot, build a boot generation,
then reboot when convenient (use `laptop` on the laptop):

```bash
sudo nixos-rebuild boot --flake .#desktop
```

## Run Windows games from a directory

The local `proton-game` package is installed on both hosts. After rebuilding and
opening a new shell, use its `prun` alias inside a game's directory:

```bash
cd /path/to/game
prun
```

Start in the individual game's folder. **The game can read, change or delete
everything in that folder and its selected prefix**, including its own saves.
Keep backups outside both. The launcher reuses existing paths and history.
It does not move saves or reset prefixes. Only share a prefix across versions
of a game you trust equally. A symlinked legacy `.proton` directory requires
an explicit `--prefix` pointing to the verified destination.

The launcher runs offline under Bubblewrap with private network, IPC and PID
namespaces and a temporary home. It mounts the game and prefix at their
original paths, so portable saves and Windows profile saves persist. Wine's
`Z:` sees the sandbox filesystem. The Nix store, selected system files, GPU
information and required Steam client libraries are readable. Proton and
Steam Linux Runtime installations use disposable copy-on-write mounts.
Other home files, Steam account data and host session sockets stay outside
the sandbox. Saves stored elsewhere via external symlinks are unavailable.

Gamescope provides a separate 1920×1080 X display. The game has access to
GPU render nodes and sends stereo audio to the desktop through a private
PulseAudio server and a raw audio pipe. Host Wayland, direct controller
devices, microphone input, Steam online services and cloud sync are
unavailable. Games requiring these features may fail. A sandbox setup
failure stops the launch.

An `fzf` chooser lists `.exe` files in this directory and its subfolders. Press
Enter to launch, or Esc to cancel. Unity/Unreal crash handlers, uninstallers,
DirectX/Visual C++/.NET installers, and redistributable folders are hidden by
default. Normal game launchers and `start_protected_game.exe` remain selectable.
`--all` includes filtered helpers; Wine/Proton prefixes and version-control
directories are always skipped, and directory symlinks are not traversed.

```bash
prun --all                              # Also show helper executables
prun --list                             # List candidates without launching
prun --dry-run                          # Choose and inspect the launch command
prun --exe 'Retail/My Game.exe' -- -windowed
prun --proton '/path/to/GE-Proton' --log
prun --list-prefixes                     # Show existing prefixes, matching names first
prun --choose-prefix                    # Change a remembered choice
prun --new-prefix                       # Create a separate prefix
prun --game-name 'My Game'               # Help match an unusually named release
```

The launcher prefers installed Proton Experimental, then Hotfix, then other
installed Proton builds. It discovers additional Steam libraries and reads
Proton's manifest to select the required Steam Linux Runtime, using `steam-run`
for NixOS. Install Proton and its runtime through Steam first; `--proton` or
`PROTON_PATH` selects a particular build. `STEAM_DIR` and `STEAM_RUNTIME_PATH`
override discovery. This does not guarantee compatibility with every game.

New prefixes live under `~/.local/share/proton-game/prefixes/` (or
`$XDG_DATA_HOME/proton-game/prefixes/`), so deleting a game installation keeps its
prefix. Start from each game's root. On the first launch from a new directory,
the prefix chooser suggests previously used prefixes with matching game names;
you can accept one, create a separate prefix, or select another known prefix.
The choice is remembered for subsequent launches. History is stored as JSON
under `~/.local/share/proton-game/history/` (also respecting `XDG_DATA_HOME`).

Matching ignores case and common separators, and recognizes suffixes such as
`GAME_v1`/`GAME_v2`, `Game 1.2.3`, `[v1.2.3]`, `v1.0-beta.2`, `Build 123`,
`r52`, `Patch 1`, `Update 7`, and dates like `2026-10-05` or `20261005`.
It also handles version suffixes followed by `GOG`, `Steam`, `Portable`, or
`FitGirl Repack`/`DODI Repack`. Plain title numbers stay significant: `Game 2`
and `Game 3`, or `Cyberpunk 2077`, are preserved. These are name suggestions;
check the title before choosing. Use `--game-name NAME` or `--choose-prefix`
for names the helper cannot recognize.

Existing `.proton/` directories continue to work and are also discovered in
neighboring game folders. They are reused in place; keep the old folder while
using its prefix. Previously used shared or custom prefixes are discoverable
through history even when the old game folder is gone. `--prefix PATH` or
`STEAM_COMPAT_DATA_PATH` selects an explicit location; `--new-prefix` and
`--choose-prefix` take precedence over that environment variable. Without a
terminal, matching an older version requires `--prefix PATH` or `--new-prefix`.
`--list-prefixes` needs neither Steam nor a game executable. `--dry-run` and
cancellation create neither a prefix nor history.

The selected executable runs with its own parent directory as the working
directory. `--appid` sets a Steam app ID for title-specific Proton fixes;
otherwise `SteamAppId` or `0` is used. The launcher passes through `PROTON_*`,
`DXVK_*`, `VKD3D_*`, `WINEDEBUG` and basic user and locale settings.
Options that require unavailable host resources may fail. `--log` enables
`steam-<appid>.log` in the game root. A custom `PROTON_LOG_DIR` must be
inside a writable shared directory for the log to persist.

To use the package before rebuilding, run it from a game directory:

```bash
nix run path:/home/ktvsky/.dotfiles/nixos#proton-game
```

Build and validate the package without launching a game:

```bash
nix build path:.#proton-game
./result/bin/proton-game --help
```

## Desktop applications and file associations

LearnHarness is available from the application menu or as `learnharness`.
FlClashX remains installed for manual use.

### Discord on DeskNix

Vesktop still starts at login. To try the official Rust client, open
**Discord Phoenix** from the application menu or run `discord-phoenix`.
Discord controls [early access](https://support.discord.com/hc/en-us/articles/45653406599575-How-to-Try-Discord-Phoenix-with-Nitro-Early-Access).
Phoenix has its own login and does not inherit Vesktop's Nixcord plugins.

Both launchers use the same per-app TCP and UDP routing through Xray.
They wait up to about a minute for the proxy on `127.0.0.1:2080` and exit
if it is unavailable. Test voice and screen sharing before changing autostart.
The Phoenix package comes from [Nixpkgs PR 600743](https://github.com/NixOS/nixpkgs/pull/600743).
Once it reaches the stable channel, remove the extra input and overlay.

### Clipboard history

On both hosts, **Meta+V** opens Noctalia's clipboard history. It captures
text and images, shows image previews, and keeps up to 100 unpinned entries.
Click an entry or select it and press Enter to restore it to the clipboard and
paste it into the previously focused application using Ctrl+V. WezTerm's
configured Ctrl+V binding also pastes from the clipboard.
Copied content remains available after its source application closes.

The local `clipboard-single-click-paste.patch` makes one click activate the
clicked item when auto-paste is enabled. With auto-paste disabled, clicking
an unselected item still previews it first.

**Meta+Ctrl+V** toggles whether a window floats. **Meta+Shift+V** switches
focus between floating and tiled windows.

History is private local state, outside this repository. Configure its defaults
in `home/modules/noctalia/default.nix` and the shortcut in
`home/modules/niri/config.kdl`. These changes take effect on the next
configuration activation.

### File associations

Both hosts use Dolphin (`Super+E`) and Kate. LibreOffice remains installed for
office documents. Default file handlers are defined in
`modules/graphic/file-associations.nix`:

| Files | Default application |
| --- | --- |
| Directories | Dolphin |
| PDF, HTML/XHTML, SVG, HTTP/HTTPS links | Firefox |
| Plain text, Markdown, JSON, YAML, TOML, XML, shell scripts | Kate |
| DOC/DOCX, ODT, RTF and document templates | LibreOffice Writer |
| XLS/XLSX, ODS, CSV/TSV and spreadsheet templates | LibreOffice Calc |
| PPT/PPTX, ODP and presentation templates | LibreOffice Impress |
| OpenDocument drawings, databases and formulae | LibreOffice Draw/Base/Math |
| Common video formats | mpv |

Defaults live in `/etc/xdg/mimeapps.list`. Both `~/.config/mimeapps.list` and the
legacy `~/.local/share/applications/mimeapps.list` point outside the Nix store to
the writable `~/.dotfiles/nixos/home/modules/xdg/mimeapps.list`. GUI choices
therefore change this repository file directly, as with the VS Code settings.
Commit/push it and pull on the other host to transfer preferences; Git does not
synchronize them automatically. Both hosts must keep the checkout at this path.
The shared file starts empty so the system defaults apply until explicitly
overridden. Home Manager replaces its old generated links on activation; any
pre-existing regular user file is backed up using the configured `.hmbackup`
suffix, and its entries can be merged into the shared file if needed.

In Dolphin, use **Open With**, choose an application, and enable **Remember
application association** to change the default; a one-time Open With choice does
not change it. User preferences survive later switches and take precedence over
system defaults. This follows the
[XDG MIME Applications specification](https://specifications.freedesktop.org/mime-apps/latest-single/).

Dolphin includes KIO network-file support, the KDE association editor and an XDG
application menu for use outside Plasma. GTK open/save dialogs still show hidden
files. Neovim remains available through Open With and now receives the selected
file paths.

The application inventory already covers archives (Ark), images (qimgv), drawing
(Pinta/Aseprite), video (mpv), music (Elisa), recording (OBS), screenshots (Niri),
notes (Logseq/Obsidian), and system monitoring (bottom). Based on this flake,
useful additions to consider separately are:

- [`kdePackages.kcalc`](https://apps.kde.org/kcalc/): a standalone graphical calculator.
- [`kdePackages.filelight`](https://apps.kde.org/filelight/): a graphical disk-space
  map; the existing `du-dust` and `duf` cover terminal usage.
- [`keepassxc`](https://keepassxc.org/): a standalone password database if the
  browser's password manager is insufficient.
- [`restic`](https://restic.net/): scheduled backups after choosing a destination
  and retention policy; no backup service is currently configured in this flake.

These optional applications have not been added. File synchronization and
Home Manager's `.hmbackup` files are not a substitute for backups of personal data.

## Pi coding harness

Home Manager installs `pi` from the pinned nixpkgs master on both hosts. Start
`pi` in your project and use `/login` to connect a provider. Put global skills,
extensions, prompt templates and themes in `~/.pi/agent/{skills,extensions,prompts,themes}`.
Keep private local packages under `~/.pi/agent` and use paths relative to that
directory in global settings. Copy external resources into the directory so they
travel with the archive. Symlinks within the directory are supported. Pi can also
manage packages through `pi install`, `pi list` and `pi remove`.

The managed directory stays writable and private on each host. Its configuration,
including provider and MCP credentials, is saved to `secrets/pi-agent.age`.
Age encrypts the archive as a whole, including filenames and directory structure.
Each device needs a user age identity at `~/.config/sops/age/keys.txt`
with file mode `0600`. The archive is encrypted for both user keys listed
in `home/modules/pi/recipients.txt`. To check a device, run
`nix shell nixpkgs#age -c age-keygen -y ~/.config/sops/age/keys.txt` and compare
the public key it prints with that list.
Project-specific `.pi` folders belong to their projects. Session history,
project trust, logs and downloaded package copies stay on the device.

Pi checks the archive at startup and saves when the last Pi process exits.
A Home Manager user timer checks for edits and pulled archives every two minutes
while Pi is idle. After making changes, close Pi and run `pi-vault sync` if you
want an immediate check. Commit and push `secrets/pi-agent.age`, then pull on the
other device. The timer or next Pi launch restores the pulled archive, and
`pi-vault sync` applies it immediately while Pi is closed.

If both devices change the configuration before syncing, Git or `pi-vault sync`
will surface the conflict. After resolving the binary Git conflict, use
`pi-vault sync --use-local` to keep this device's configuration or
`pi-vault sync --use-repo` to restore the checkout's archive. The other version
is saved as an encrypted backup in `~/.local/state/pi-vault`. Check the timer
with `systemctl --user status pi-vault.timer` and sync errors with
`journalctl --user -u pi-vault.service`.

## Editable application configuration: guidance for agents

Before adding or changing application configuration, check whether the application
edits it through its GUI and whether the file contains sensitive or host-specific
data. If a non-sensitive configuration can reasonably be shared, **ask the user
whether it should live in this repository and move between hosts, or remain local**.
Do not silently choose host-local storage. If the user has already stated their
preference in the current task, follow it without asking again.

For non-sensitive preferences edited through a GUI, prefer a normal tracked file
in `home/modules/<application>/` with a writable link from the application's
configuration location. Use Home Manager's `config.lib.file.mkOutOfStoreSymlink`
with an **absolute string path to the checkout**, as in
`home/modules/xdg/mimeapps.nix`. A relative Nix path such as `./settings.json`
would be copied into the read-only Nix store. Keep Home Manager's generator for
that same file disabled, and avoid `force = true` so existing unmanaged settings
can be backed up instead of discarded. Check that saving through the application
updates the repository file and preserves the link.

Keep settings intended to be fully declarative in Nix options. Credentials,
tokens, cookies, private history and machine-specific state must stay out of
shared configuration files; use the existing secrets setup or local storage as
appropriate. Check the actual contents rather than assuming every settings file
is safe to track.

Explain the transfer workflow: GUI changes appear in `git diff`; commit/push on
one host and pull on the other carries those preferences across. Links are
created on the next configuration activation. Later edits to linked files need
no Nix rebuild, although the application may need to reload or restart. This
does not provide automatic synchronization or conflict resolution.

## New module creation rules
If possible - use home manager instead of system module
Use 
```
  options.programs.androidVm = {
    enable = lib.mkEnableOption "BlissOS Android 13 QEMU VM";
  };
```
to make config easier to understand. So in future we can just enable modules without addition configuration.
## Folder structure rules

- `flake.nix`
  - Entry point.
  - `nixosConfigurations.<host>` defines the supported hosts.

- `configuration.nix`
  - Shared (host-agnostic) NixOS configuration.
  - Must NOT import any host-specific `hardware-configuration.nix`.
  - Put global services/users/packages here (or in `modules/`).

- `hosts/<host>/`
  - Per-host modules only.
  - `hosts/<host>/default.nix` is the host entry module (imported by `flake.nix`).
  - `hosts/<host>/hardware-configuration.nix` is generated by `nixos-generate-config` and contains disks/filesystems/kernel module detection.
  - `hosts/<host>/graphics.nix` contains GPU/video driver settings for that host.

- `modules/`
  - Reusable NixOS modules shared by multiple hosts.
  - Keep these hardware-agnostic (no disk UUIDs, no PCI bus IDs) unless the module is explicitly host-specific and lives under `hosts/<host>/`.

- `home/`
  - Home Manager integration.
  - `home/default.nix` wires Home Manager into the NixOS config.
  - `home/modules/` contains reusable HM modules.

## flakeHost usage

`flakeHost` is injected into all modules via `specialArgs` in `flake.nix`.
Use it to keep host-specific logic inside shared modules.

Example (NixOS module):

```nix
{ lib, flakeHost, ... }:

lib.mkIf (flakeHost == "desktop") {
  services.openssh.enable = true;
}
```

Example (HM override with host-specific files):

```nix
{ lib, flakeHost, ... }:

let
  desktopConfig =
    builtins.readFile ../../home/modules/niri/config.kdl
    + "\n\n"
    + builtins.readFile ../../home/modules/niri/desktop-outputs.kdl;
in
lib.mkIf (flakeHost == "desktop") {
  home-manager.users.ktvsky.xdg.configFile."niri/config.kdl" =
    lib.mkForce { text = desktopConfig; };
}
```

## Notes

- Root-level `hardware-configuration.nix` is intentionally not used; host configs live under `hosts/<host>/`.
