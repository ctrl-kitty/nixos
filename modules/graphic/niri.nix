{ pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    xwayland-satellite
    # D-Bus activation and remote-file support for Dolphin outside Plasma.
    kdePackages.kio
    kdePackages.kio-fuse
    kdePackages.kio-extras
  ];

  # KService needs an application menu for Dolphin's "Open With" dialog.
  # A standard XDG menu keeps this independent of the Plasma desktop.
  environment.etc."xdg/menus/applications.menu".text = ''
    <!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN"
      "http://www.freedesktop.org/standards/menu-spec/menu-1.0.dtd">
    <Menu>
      <Name>Applications</Name>
      <DefaultAppDirs/>
      <DefaultDirectoryDirs/>
      <DefaultMergeDirs/>
      <Include><All/></Include>
    </Menu>
  '';
  programs.niri.enable = true;

  xdg.portal = {
    xdgOpenUsePortal = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gtk
      xdg-desktop-portal-gnome
    ];
  };
}
