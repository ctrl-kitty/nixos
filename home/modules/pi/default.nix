{ config, lib, pkgs, ... }:
let
  pi = pkgs.master.pi-coding-agent;
  vault = pkgs.writeShellApplication {
    name = "pi-vault";
    runtimeInputs = [ pkgs.age pkgs.gnutar pkgs.rsync ];
    text = ''
      export PI_CODING_AGENT_DIR=${lib.escapeShellArg "${config.home.homeDirectory}/.pi/agent"}
      export PI_VAULT_STATE=${lib.escapeShellArg "${config.xdg.stateHome}/pi-vault"}
      export PI_VAULT_REPO=${lib.escapeShellArg "${config.home.homeDirectory}/.dotfiles/nixos"}
      export PI_VAULT_IDENTITY=${lib.escapeShellArg "${config.xdg.configHome}/sops/age/keys.txt"}
      # Personal age recipient from .sops.yaml.
      export PI_VAULT_RECIPIENT=age13smcr3l5j834v9end7ujgcp5j8xudnrn3rhl2t33ea6hprcq7ggqlctf9w
      export PI_VAULT_PI=${lib.getExe pi}
      # The bundled CLI in the master package needs this to find its metadata and assets.
      export PI_PACKAGE_DIR=${pi}/lib/node_modules/pi-monorepo
      exec ${lib.getExe pkgs.python3} ${./vault.py} "$@"
    '';
  };
  launcher = pkgs.writeShellApplication {
    name = "pi";
    runtimeInputs = [ pkgs.git pkgs.master.nodejs_24 ];
    text = ''exec ${lib.getExe vault} run "$@"'';
  };
in
{
  home.packages = [ launcher vault ];

  systemd.user.services.pi-vault = {
    Unit.Description = "Synchronize Pi's encrypted configuration";
    Service = {
      Type = "oneshot";
      ExecStart = "${lib.getExe vault} sync --quiet";
    };
  };

  systemd.user.timers.pi-vault = {
    Unit.Description = "Periodically save and restore Pi configuration";
    Timer = {
      OnStartupSec = "1min";
      OnUnitActiveSec = "2min";
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
