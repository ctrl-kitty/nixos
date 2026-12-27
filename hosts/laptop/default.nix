{ pkgs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ./graphics.nix
    ./memory.nix
    ../../modules/power/profiles.nix
  ];
  environment.systemPackages = with pkgs; [ unityhub]; 
  # The 96 MiB EFI filesystem shares space with Windows Boot Manager.
  boot.loader.systemd-boot.configurationLimit = 1;
  networking.hostName = "RedNix";
}
