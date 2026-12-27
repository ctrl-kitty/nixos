{
  config,
  lib,
  pkgs,
  ...
}:
let
  user = "ktvsky";
  secret = name: config.sops.secrets.${name}.path;
  python = pkgs.python3.withPackages (ps: [ ps.secretstorage ]);
  controller = "${python}/bin/python3 -IB ${secret "private-link-controller"}";
in
{
  # Niri enables GNOME Keyring by default. Only one provider can own this name.
  services.gnome.gnome-keyring.enable = false;
  # Its default follows gnome-keyring.enable, but the SSH socket is independent.
  services.gnome.gcr-ssh-agent.enable = true;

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
        "private-link/auth.luau" = "private-link-auth";
        private-link-controller = "private-link-controller";
        private-link-project = "private-link-project";
      };

  home-manager.users.${user} = { config, lib, ... }: {
    xdg.dataFile."dbus-1/services/org.freedesktop.secrets.service".text = ''
      [D-BUS Service]
      Name=org.freedesktop.secrets
      SystemdService=keepassxc.service
      Exec=${pkgs.keepassxc}/bin/keepassxc --minimized
    '';

    # Keep Qt's settings writable. The user selects the exposed group inside
    # the encrypted database. Never expose the database root automatically.
    home.activation.keepassxcSecretService = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run mkdir -p "${config.xdg.configHome}/keepassxc"
      run ${pkgs.crudini}/bin/crudini --set "${config.xdg.configHome}/keepassxc/keepassxc.ini" FdoSecrets Enabled true
      run ${pkgs.crudini}/bin/crudini --set "${config.xdg.configHome}/keepassxc/keepassxc.ini" GUI ShowTrayIcon true
    '';

    systemd.user.services.keepassxc = {
      Unit = {
        Description = "KeePassXC Secret Service";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" "noctalia.service" ];
      };
      Service = {
        Type = "exec";
        # Without a tray KeePassXC falls back to showMinimized(), which Niri
        # displays as a tiled window. Match the other tray autostarts.
        ExecStartPre = "${pkgs.glib.bin}/bin/gdbus wait --session org.kde.StatusNotifierWatcher --timeout 20";
        ExecStart = "${pkgs.keepassxc}/bin/keepassxc --minimized";
        LimitCORE = 0;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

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
        Environment = "PATH=${lib.makeBinPath [ pkgs.docker ]}:/run/current-system/sw/bin";
        ExecStart = controller;
        ExecStopPost = "${controller} cleanup";
        # Only a stalled pre-login check requests a fresh invocation. Always
        # finish ExecStopPost before the next container binds the proxy port.
        RestartForceExitStatus = "75";
        RestartSec = "500ms";
        TimeoutStopSec = 20;
        StandardOutput = "null";
        StandardError = "null";
        LimitCORE = 0;
      };
    };
  };
}
