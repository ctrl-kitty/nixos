{
  config,
  lib,
  pkgs,
  ...
}:
let
  user = "ktvsky";
  secret = name: config.sops.secrets.${name}.path;
  controller = "${lib.getExe pkgs.python3} -IB ${secret "private-link-controller"}";
in
{
  # Only the activation wiring is public. Keep executable content out of the store.
  sops.secrets =
    lib.mapAttrs
      (name: key: {
        inherit key;
        sopsFile = ../secrets/private-link.json;
        format = "json";
        owner = user;
        mode = "0400";
      })
      {
        "private-link/plugin.toml" = "private-link-manifest";
        "private-link/bar.luau" = "private-link-widget";
        private-link-controller = "private-link-controller";
        private-link-project = "private-link-project";
      };

  home-manager.users.${user} = { config, ... }: {
    # Noctalia checks that the entry and manifest resolve inside the same directory.
    xdg.dataFile."noctalia/plugins/private-link".source = config.lib.file.mkOutOfStoreSymlink (
      builtins.dirOf (secret "private-link/plugin.toml")
    );

    systemd.user.services.private-link = {
      Unit = {
        Description = "Private link";
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        Type = "exec";
        RuntimeDirectory = "private-link";
        RuntimeDirectoryMode = "0700";
        UMask = "0077";
        Environment = "PATH=${
          lib.makeBinPath [
            pkgs.docker
            pkgs.zenity
            pkgs.libnotify
          ]
        }:/run/current-system/sw/bin";
        ExecStart = controller;
        ExecStopPost = "${controller} cleanup";
        TimeoutStopSec = 20;
        StandardOutput = "null";
        StandardError = "null";
        LimitCORE = 0;
      };
    };
  };
}
