{ pkgs, ... }:
let
  pname = "openpencil";
  version = "0.18.0";

  mcpLock = builtins.fromJSON (builtins.readFile ./openpencil-mcp-lock.json);
  mcpManifest = mcpLock.packages."";
  mcpRuntime = pkgs.importNpmLock.buildNodeModules {
    package = mcpManifest;
    packageLock = mcpLock;
    nodejs = pkgs.nodejs_24;
  };

  openpencilMcp =
    assert mcpManifest.dependencies."@open-pencil/mcp" == version;
    pkgs.runCommand "openpencil-mcp-${version}" { nativeBuildInputs = [ pkgs.makeWrapper ]; } ''
      makeWrapper ${pkgs.nodejs_24}/bin/node "$out/bin/openpencil-mcp" \
        --add-flags '${mcpRuntime}/node_modules/@open-pencil/mcp/dist/stdio.mjs'
      makeWrapper ${pkgs.nodejs_24}/bin/node "$out/bin/openpencil-mcp-http" \
        --add-flags '${mcpRuntime}/node_modules/@open-pencil/mcp/dist/index.mjs'
    '';

  src = pkgs.fetchurl {
    url = "https://github.com/open-pencil/open-pencil/releases/download/v${version}/OpenPencil_${version}_amd64.AppImage";
    hash = "sha256-DHXXfbtV0COqgud7yLG7CRtP/OSuHDBQPYF0Y0V9E5I=";
  };

  appimageContents = pkgs.appimageTools.extract { inherit pname version src; };

  openpencil = pkgs.appimageTools.wrapAppImage {
    inherit pname version;
    src = appimageContents;
    nativeBuildInputs = [ pkgs.makeWrapper ];

    profile = ''
      export PATH="${openpencilMcp}/bin:$PATH"
    '';

    extraInstallCommands = ''
      # Tauri uses APPIMAGE as the executable in its generated URL handler.
      # The AppImage loads GIO modules built against its bundled GLib.
      wrapProgram "$out/bin/openpencil" \
        --set APPIMAGE "$out/bin/openpencil" \
        --set OPENPENCIL_SELF_UPDATE 0 \
        --unset GIO_EXTRA_MODULES
      install -Dm644 ${appimageContents}/OpenPencil.desktop "$out/share/applications/OpenPencil.desktop"
      substituteInPlace "$out/share/applications/OpenPencil.desktop" \
        --replace-fail 'Exec=OpenPencil %U' 'Exec=openpencil %U'
      cp -r ${appimageContents}/usr/share/icons "$out/share/icons"
    '';

    meta = {
      description = "Open-source design editor with native Figma file support";
      homepage = "https://openpencil.dev/";
      license = pkgs.lib.licenses.mit;
      mainProgram = pname;
      platforms = [ "x86_64-linux" ];
    };
  };
in
{
  imports = [
    ./mpv/default.nix
    ./ghostty/default.nix
    # 	./hyprland/default.nix
    ./firefox/default.nix
    ./nixcord/default.nix
    ./niri/default.nix
    ./noctalia/default.nix
    ./pi/default.nix
    ./throne/default.nix
    ./xdg/mimeapps.nix
    ./xdg/autostart.nix
    ./xdg/portals.nix
    ./vscode/default.nix
    ./wezterm/default.nix
  ];

  home.packages = [
    openpencil
    openpencilMcp
  ];
}
