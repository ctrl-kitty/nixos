{
  bash,
  bubblewrap,
  busybox,
  cacert,
  closureInfo,
  coreutils,
  cpio,
  curl,
  dnsproxy,
  duf,
  dust,
  e2fsprogs,
  eza,
  fd,
  font-misc-misc,
  formats,
  fzf,
  gitMinimal,
  gobject-introspection,
  gtk3,
  gtk-vnc,
  iproute2,
  kmod,
  lib,
  linuxPackages,
  makeInitrd,
  makeModulesClosure,
  mesa,
  ncurses,
  nftables,
  nix,
  openbox,
  pkgsStatic,
  python3,
  qemu_kvm,
  ripgrep,
  runCommand,
  socat,
  starship,
  stdenvNoCC,
  tigervnc,
  tun2proxy,
  tzdata,
  util-linux,
  wrapGAppsHook3,
  writeScript,
  writeShellApplication,
  writeShellScript,
  writeText,
  xdpyinfo,
  xterm,
  dejavu_fonts,
  zoxide,
  zsh,
  zsh-autosuggestions,
  zsh-syntax-highlighting,
}:
let
  shellProfile = import ../../modules/classic/zsh-profile.nix { inherit lib zoxide; };
  zshrc = writeText "agent-zshrc" ''
    setopt ${lib.concatStringsSep " " shellProfile.setOptions}
    HISTSIZE=${toString shellProfile.histSize}
    SAVEHIST=$HISTSIZE
    HISTFILE="${shellProfile.histFile}"
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "alias ${name}=${lib.escapeShellArg value}") shellProfile.shellAliases)}
    autoload -Uz compinit
    compinit -d "$HOME/.zcompdump"
    ${shellProfile.interactiveShellInit}
    source ${fzf}/share/fzf/completion.zsh
    source ${fzf}/share/fzf/key-bindings.zsh
    source ${zsh-autosuggestions}/share/zsh-autosuggestions/zsh-autosuggestions.zsh
    export STARSHIP_CONFIG=/etc/starship.toml
    eval "$(${lib.getExe starship} init zsh)"
    source ${zsh-syntax-highlighting}/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
  '';
  starshipConfig = (formats.toml { }).generate "agent-starship.toml" (
    lib.recursiveUpdate shellProfile.starshipSettings {
      format = "[VM](bold bright-purple) " + shellProfile.starshipSettings.format;
      directory.style = "bold bright-cyan";
      character.success_symbol = "[➜](bold bright-cyan)";
    }
  );
  osRelease = writeText "agent-os-release" ''
    NAME="Agent VM"
    ID=agent-vm
    PRETTY_NAME="Agent VM (Nix-built Linux)"
  '';
  kernel = linuxPackages.kernel;
  modules = makeModulesClosure {
    kernel = lib.getOutput "modules" kernel;
    rootModules = [
      "ahci"
      "sd_mod"
      "ext4"
      "e1000"
      "tun"
      "9p"
      "9pnet_virtio"
      "virtio_pci"
      "overlay"
      "nft_reject_inet"
    ];
    firmware = runCommand "fingerprint-sandbox-empty-firmware" { } "mkdir -p $out";
    allowMissing = false;
  };
  guestTools = lib.makeBinPath [
    iproute2 gitMinimal curl zsh bash eza fd ripgrep dust duf fzf zoxide nix busybox
  ];
  dropPrivileges = pkgsStatic.stdenv.mkDerivation {
    name = "agent-drop-privileges";
    dontUnpack = true;
    buildPhase = "$CC -static -O2 -Wall -o drop-privileges ${./drop-privileges.c}";
    installPhase = "install -Dm755 drop-privileges $out/bin/drop-privileges";
  };
  init = writeScript "fingerprint-sandbox-init" ''
    #!${busybox}/bin/sh
    export PATH=${guestTools}
    export GUEST_TOOLS=${guestTools}
    export GUEST_MODPROBE=${lib.getExe' kmod "modprobe"}
    export GUEST_SETPRIV=${lib.getExe' util-linux "setpriv"}
    export GUEST_SETSID=${lib.getExe' util-linux "setsid"}
    export GUEST_TUN=${lib.getExe' tun2proxy "tun2proxy-bin"}
    export GUEST_DNS=${lib.getExe dnsproxy}
    export GUEST_NFT=${lib.getExe nftables}
    export GUEST_UNSHARE=${lib.getExe' util-linux "unshare"}
    export GUEST_DROP_PRIVILEGES=${dropPrivileges}/bin/drop-privileges
    export GUEST_ZONEINFO=${tzdata}/share/zoneinfo
    ${builtins.readFile ./guest-init.sh}
  '';
  baseContents = [
      { object = init; symlink = "/init"; }
      { object = "${modules}/lib"; symlink = "/lib"; }
      { object = "${busybox}/bin/sh"; symlink = "/bin/sh"; }
      { object = "${bash}/bin/bash"; symlink = "/bin/bash"; }
      { object = "${zsh}/bin/zsh"; symlink = "/bin/zsh"; }
      { object = "${busybox}/bin/env"; symlink = "/usr/bin/env"; }
      { object = "${cacert}/etc/ssl/certs/ca-bundle.crt"; symlink = "/etc/ssl/certs/ca-certificates.crt"; }
      { object = "${ncurses}/share/terminfo"; symlink = "/usr/share/terminfo"; }
      { object = zshrc; symlink = "/etc/zshrc"; }
      { object = starshipConfig; symlink = "/etc/starship.toml"; }
      { object = osRelease; symlink = "/etc/os-release"; }
      { object = "${tzdata}/share/zoneinfo/Europe/Berlin"; symlink = "/etc/localtime"; }
      { object = ./guest-session.sh; symlink = "/agent-session"; }
      { object = ./guest-store.sh; symlink = "/agent-store"; }
      { object = writeText "agent-nix.conf" ''
          experimental-features = nix-command flakes
          build-users-group =
          sandbox = false
      ''; symlink = "/etc/nix/nix.conf"; }
  ];
  registration = contents: name: {
    object = closureInfo { rootPaths = map (entry: entry.object) contents; };
    symlink = "/etc/${name}";
  };
  initrd = makeInitrd {
    name = "fingerprint-sandbox-initrd";
    contents = baseContents ++ [ (registration baseContents "agent-base-closure") ];
  };
  guiCommands = writeText "agent-gui-commands" ''
    export AGENT_XVNC=${lib.getExe' tigervnc "Xvnc"}
    export AGENT_XCHECK=${lib.getExe' xdpyinfo "xdpyinfo"}
    export AGENT_WM=${lib.getExe' openbox "openbox"}
    export PATH="$PATH:${lib.makeBinPath [ xterm ]}"
    export FONTCONFIG_FILE=${writeText "agent-fonts.conf" ''
      <?xml version="1.0"?>
      <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
      <fontconfig>
        <dir>${dejavu_fonts}/share/fonts</dir>
        <cachedir prefix="xdg">fontconfig</cachedir>
      </fontconfig>
    ''}
    export AGENT_X_FONTS=${font-misc-misc}/share/fonts/X11/misc
    export LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe LIBGL_DRIVERS_PATH=${mesa}/lib/dri
  '';
  guiContents = [
    { object = guiCommands; symlink = "/agent-gui-commands"; }
  ];
  guiInitrd = makeInitrd {
    name = "fingerprint-sandbox-gui";
    contents = guiContents ++ [ (registration guiContents "agent-gui-closure") ];
  };
  viewerPython = python3.withPackages (ps: [ ps.pygobject3 ]);
  viewerScript = writeScript "agent-viewer-script" ''
    #!${viewerPython}/bin/python3
    ${builtins.readFile ./viewer.py}
  '';
  viewer = stdenvNoCC.mkDerivation {
    name = "agent-viewer";
    dontUnpack = true;
    nativeBuildInputs = [ gobject-introspection wrapGAppsHook3 ];
    buildInputs = [ gtk3 gtk-vnc ];
    installPhase = "install -Dm755 ${viewerScript} $out/bin/agent-viewer";
  };
  startNetwork = writeShellScript "fingerprint-sandbox-network" ''
    ${lib.getExe socat} TCP4-LISTEN:2080,bind=127.0.0.1,reuseaddr,fork UNIX-CONNECT:/vm/proxy.sock &
    relay=$!
    trap 'kill "$relay" 2>/dev/null || true' EXIT
    "$@"
  '';
in
writeShellApplication {
  name = "fingerprint-sandbox";
  runtimeInputs = [ coreutils cpio e2fsprogs util-linux ];
  text = ''
    export MKE2FS_CONFIG=${e2fsprogs}/etc/mke2fs.conf
    exec ${lib.getExe python3} -B ${./.}/launcher.py \
      --qemu ${lib.getExe' qemu_kvm "qemu-system-x86_64"} \
      --bwrap ${lib.getExe bubblewrap} --start-network ${startNetwork} \
      --viewer ${viewer}/bin/agent-viewer --gui-initrd ${guiInitrd}/initrd \
      --kernel ${kernel}/bzImage --initrd ${initrd}/initrd "$@"
  '';
  meta = {
    description = "Run a command in a disposable or project-scoped proxy-only VM";
    mainProgram = "fingerprint-sandbox";
    platforms = [ "x86_64-linux" ];
  };
}
