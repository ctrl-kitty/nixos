{ options, pkgs, ... }:

{
  imports = [
    ./classic/nixvim.nix
    ./classic/zsh.nix
    ./classic/gc.nix
    ./classic/obs.nix
    ./emulation/docker.nix
    ./emulation/wine.nix
    ./emulation/android.nix
    ./emulation/waydroid.nix
    #	./graphic/plymouth.nix
    ./graphic/stylix.nix
    ./graphic/gdm.nix
    #    ./graphic/hyprland.nix
    ./graphic/niri.nix
    ./graphic/file-associations.nix
    ./security/firejail.nix
    ./security/web-pentest.nix
    ./security/sops.nix
    ./gaming/steam.nix
    ./gaming/genshin.nix
    ./hermes.nix
  ];

  nix.settings = {
    substituters = [
      "https://ezkea.cachix.org"
      "https://noctalia.cachix.org"
    ];
    trusted-public-keys = [
      "ezkea.cachix.org-1:ioBmUbJTZIKsHmWWXPe1FSFbeVe+afhfgqgTSNd34eI="
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
    ];
  };
  programs.androidVm.enable = true;
  programs.throne = {
    #    package = pkgs.unstable.throne;
    enable = true;
    tunMode.enable = true;
    tunMode.setuid = true;
  };
  # for uv
  programs.nix-ld = {
    enable = true;
    libraries =
      options.programs.nix-ld.libraries.default
      ++ (with pkgs; [
        glib # libglib-2.0.so.0
        libayatana-appindicator
        keybinder3
        #        libGL
        #        stdenv.cc.cc.lib
        #        libxkbcommon
        #        fontconfig
        #        xorg.libX11
        #        freetype
        #        dbus
        #        wayland
      ]);
  };
  environment.systemPackages = with pkgs; [
    wl-clicker
    # niri hotkeys (brightness / media keys)
    brightnessctl
    playerctl
    # (unstable.ghidra.withExtensions (p: with p; [ unstable.ghidra-extensions.wasm ]))
    gajim
    qbittorrent
    unstable.opencode
    gcc
    nodejs_24
    tree
    tun2proxy
    psmisc
    android-tools
    unstable.wechat-uos
    #  opencode # 4 gb trash??
    #    obs-studio
    anirust
    libreoffice-qt-stable # 1.5 gb
    git
    unstable.unityhub
    unstable.blender
    wget
    obsidian
    logseq-og
    steam-run
    uv
    godot
#    master.claude-code
    master.codex
    mpv
    tor-browser
    unstable.ayugram-desktop
    unstable.prismlauncher
    flclashx
    genoffice
    kdePackages.ark
    unrar
    p7zip
    postman
    qimgv
    aseprite
    distrobox
    ffmpeg
    yt-dlp
    python3

    # music player
    kdePackages.elisa
    # paint for me
    pinta
    # unstable.pkgName
    rustup
    go
    chromium
    python314
    rainfrog
	openssl
	clash-verge-rev
	wl-clipboard
  ];
}
