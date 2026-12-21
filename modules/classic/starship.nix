{ pkgs, ... }:
let
  profile = import ./zsh-profile.nix { inherit (pkgs) lib zoxide; };
in
{
  # why not imclude in enable option??? https://github.com/NixOS/nixpkgs/blob/nixos-25.11/nixos/modules/programs/starship.nix
  environment.systemPackages = with pkgs; [
    starship
  ];
  programs.starship = {
    enable = true;
    settings = profile.starshipSettings;
  };
}
