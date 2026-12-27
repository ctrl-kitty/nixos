{
  description = "System configuration flake.";

  inputs = {
    nixpkgs-unstable.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    nixpkgs-master.url = "github:nixos/nixpkgs?ref=master";
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-26.11";
    # NixOS/nixpkgs#600743. Import only the Phoenix package until it reaches stable.
    discord-phoenix-nixpkgs = {
      url = "github:NixOS/nixpkgs/dba26c616c812554497f4491104157cf53fcd6fb";
      flake = false;
    };
    # PR #516682: Markdown-based Logseq OG with Electron 40+ plugin fixes.
    logseq-nixpkgs = {
      url = "github:NixOS/nixpkgs/7aa04bb9323bbc4b95a681dd1b4f3ae01e2e9463";
      flake = false;
    };
    anirust.url = "github:ctrl-kitty/anirust";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixvim = {
      url = "github:nix-community/nixvim/nixos-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    stylix = {
      url = "github:nix-community/stylix/release-26.11";
      # Use the same GNOME Shell revision as Stylix via the GitHub mirror.
      inputs.gnome-shell = {
        url = "github:GNOME/gnome-shell/e0fdc4c13250e9a9b8ea9594c83925274f4a5dca";
        flake = false;
      };
      inputs.nixpkgs.follows = "nixpkgs";
    };
    burpsuitepro = {
      url = "github:xiv3r/Burpsuite-Professional/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixcord = {
      url = "github:FlameFlag/nixcord";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    noctalia = {
      url = "github:noctalia-dev/noctalia/cachix";
    };
    aagl = {
      url = "github:ezKEa/aagl-gtk-on-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hermes-agent = {
      url = "github:NousResearch/hermes-agent?ref=v2026.8.19";
    };
  };
  outputs =
    {
      nixpkgs,
      nixpkgs-unstable,
      nixpkgs-master,
      anirust,
      home-manager,
      nixvim,
      stylix,
      burpsuitepro,
      nixcord,
      sops-nix,
      hermes-agent,
      aagl,
      ...
    }@inputs:
    let
      pkgsConfig = {
        config.allowUnfree = true;
        config.android_sdk.accept_license = true;
        overlays = [
          (final: prev: {
            master = import nixpkgs-master {
              config.allowUnfree = true;
              system = final.stdenv.hostPlatform.system;
            };
            unstable =
              (import nixpkgs-unstable {
                config.allowUnfree = true;
                config.android_sdk.accept_license = true;
                system = final.stdenv.hostPlatform.system;
              }).extend
                (
                  unstable-final: unstable-prev: {
                    unityhub = unstable-prev.unityhub.override {
                      # Unity 6000.6's shader compiler needs libtinfo.so.6 in the FHS environment.
                      extraLibs = pkgs: [ pkgs.ncurses ];
                      buildFHSEnv =
                        args:
                        unstable-final.buildFHSEnv (
                          args
                          // {
                            profile = (args.profile or "") + ''
                              # ldconfig does not index ncurses' libtinfo compatibility symlink.
                              export LD_LIBRARY_PATH="/usr/lib64''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
                            '';
                          }
                        );
                    };
                    ayugram-desktop = unstable-final.symlinkJoin {
                      name = "ayugram-desktop-wayland";
                      paths = [ unstable-prev.ayugram-desktop ];
                      buildInputs = [ unstable-final.makeWrapper ];
                      postBuild = ''
                        wrapProgram $out/bin/AyuGram \
                          --set QT_QPA_PLATFORM wayland \
                          --set QT_QPA_PLATFORMTHEME xdgdesktopportal \
                          --set QT_WAYLAND_CLIENT_BUFFER_INTEGRATION linux-dmabuf

                        rm $out/share/applications/com.ayugram.desktop.desktop
                        substitute ${unstable-prev.ayugram-desktop}/share/applications/com.ayugram.desktop.desktop \
                          $out/share/applications/com.ayugram.desktop.desktop \
                          --replace-fail 'DBusActivatable=true' 'DBusActivatable=false'
                      '';
                    };
                  }
                );
            unityhub = final.unstable.unityhub;
            discord-phoenix =
              final.callPackage "${inputs.discord-phoenix-nixpkgs}/pkgs/by-name/di/discord-phoenix/package.nix" { };
            burpsuitepro = burpsuitepro.packages.${final.stdenv.hostPlatform.system}.default;
            anirust = anirust.packages.${final.stdenv.hostPlatform.system}.default;
            libayatana-ido = final.callPackage ./pkgs/libayatana-ido.nix { };
            flclashx = final.callPackage ./pkgs/flclashx.nix { };
            learnharness = final.callPackage ./pkgs/learnharness.nix { };
            genoffice = final.callPackage ./pkgs/genoffice.nix { };
            proton-game = final.callPackage ./pkgs/proton-game { };
            logseq-og =
              (final.unstable.callPackage "${inputs.logseq-nixpkgs}/pkgs/by-name/lo/logseq-og/package.nix" { })
              .overrideAttrs
                (oldAttrs: {
                  patches = (oldAttrs.patches or [ ]) ++ [
                    ./pkgs/logseq-og/open-local-files.patch
                    ./pkgs/logseq-og/preview-local-files.patch
                    ./pkgs/logseq-og/fix-previews-and-pdf.patch
                    ./pkgs/logseq-og/edit-read-mode.patch
                  ];
                });
            ayugram-desktop = final.unstable.ayugram-desktop;
          })
        ];
      };

      mkHost =
        flakeHost: hostModule:
        nixpkgs.lib.nixosSystem {
          specialArgs = {
            inherit inputs pkgsConfig flakeHost;
          };
          modules = [
            { nixpkgs = pkgsConfig; }
            ./configuration.nix
            hostModule
            nixvim.nixosModules.nixvim
            home-manager.nixosModules.default
            stylix.nixosModules.stylix
            aagl.nixosModules.default
            sops-nix.nixosModules.sops
            hermes-agent.nixosModules.default
          ];
        };
    in
    {
      packages.x86_64-linux.proton-game =
        (import nixpkgs ({ system = "x86_64-linux"; } // pkgsConfig)).proton-game;
      packages.x86_64-linux.logseq-og =
        (import nixpkgs ({ system = "x86_64-linux"; } // pkgsConfig)).logseq-og;
      packages.x86_64-linux.fingerprint-sandbox =
        (import nixpkgs { system = "x86_64-linux"; }).callPackage ./pkgs/fingerprint-sandbox { };

      nixosConfigurations = {
        laptop = mkHost "laptop" ./hosts/laptop;
        desktop = mkHost "desktop" ./hosts/desktop;
      };
    };
}
