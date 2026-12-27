{ ... }:

{
  # Docker's default bridge and generated user-defined bridges only.
  networking.firewall.interfaces = {
    docker0 = {
      allowedTCPPorts = [ 2080 ];
      allowedUDPPorts = [ 2080 ];
    };
    "br-+" = {
      allowedTCPPorts = [ 2080 ];
      allowedUDPPorts = [ 2080 ];
    };
  };
  virtualisation.docker = {
    enable = true;
    # -1.2s boot time + less resources uses
    enableOnBoot = false;
  };
  systemd.sockets.docker.wantedBy = [ "sockets.target" ];
}
