{ config, pkgs, lib, ... }:
let
  # Recreate the packaged systemd-user-sessions.service without its
  # After=network.target dependency, so local login doesn't wait for DNS/NM.
  userSessionsUnit = pkgs.writeTextDir "lib/systemd/system/systemd-user-sessions.service" ''
    [Unit]
    Description=Permit User Sessions
    Documentation=man:systemd-user-sessions.service(8)
    After=remote-fs.target nss-user-lookup.target home.mount
    Before=multi-user.target

    [Service]
    Type=oneshot
    RemainAfterExit=yes
    ExecStart=${config.systemd.package}/lib/systemd/systemd-user-sessions start
    ExecStop=${config.systemd.package}/lib/systemd/systemd-user-sessions stop
  '';
in
{
  imports = [
    ./hardware-configuration.nix
    ./graphics.nix
    ./memory.nix
    ../../modules/power/profiles.nix
  ];
  environment.systemPackages = with pkgs; [ unityhub]; 
  # The 96 MiB EFI filesystem shares space with Windows Boot Manager.
  boot.loader.systemd-boot.configurationLimit = 20;
  boot.loader.timeout = 0;

  # Skip clean-filesystem fsck of root ext4 and /boot vfat at boot.
  boot.kernelParams = [ "fsck.mode=skip" ];

  # Root is plain ext4 on NVMe; no encryption, so keep the initrd minimal.
  boot.initrd.availableKernelModules = lib.mkForce [ "nvme" "ext4" ];

  # Drop the upstream systemd-user-sessions unit (which has
  # After=network.target) and install the trimmed one above instead.
  systemd.suppressedSystemUnits = [ "systemd-user-sessions.service" ];
  systemd.packages = [ userSessionsUnit ];
  systemd.targets.multi-user.wants = [ "systemd-user-sessions.service" ];

  # Let the greeter start independently of ktvsky's Home Manager activation.
  systemd.services.home-manager-ktvsky.before = lib.mkForce [ "multi-user.target" ];

  networking.hostName = "RedNix";
}
