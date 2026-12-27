{ pkgs, ... }:
{
 networking.extraHosts = "172.30.0.10 gitlab.lab registry.lab keycloak.lab jira.lab meowsoc.lab";
  imports = [
    ./modules/default.nix
    ./home/default.nix
  ];
  home-manager.useGlobalPkgs = true;
  hardware.graphics.enable = true;
  hardware.graphics.enable32Bit = true;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  # -5.8s boot time
  systemd.services.NetworkManager-wait-online.enable = false;
  networking.networkmanager = {
    enable = true;
#	plugins = with pkgs; [
#      networkmanager-openconnect
#    ];

  };
  networking.proxy.httpsProxy = "http://127.0.0.1:2080";
  networking.hosts = {
    "127.0.0.1" = [ "host.docker.internal" ];
  };
  programs.nh.enable = true;
  programs.nh.flake = "/home/ktvsky/.dotfiles/nixos/";

  time.timeZone = "Europe/Moscow";
  # LOCALES
  #  i18n.defaultLocale = "ru_RU.UTF-8";
  i18n.defaultLocale = "en_US.UTF-8";
  #  i18n.extraLocales = [ "ru_RU.UTF-8/UTF-8" ];
  #  i18n.extraLocaleSettings = {
  #    LC_ALL = "en_US.UTF-8";
  #    LC_CTYPE = "en_US.UTF8";
  #    LC_ADDRESS = "en_US.UTF-8";
  #    LC_IDENTIFICATION = "en_US.UTF-8";
  #    LC_MEASUREMENT = "en_US.UTF-8";
  #    LC_MESSAGES = "en_US.UTF-8";
  #    LC_MONETARY = "en_US.UTF-8";
  #    LC_NAME = "en_US.UTF-8";
  #    LC_NUMERIC = "en_US.UTF-8";
  #    LC_PAPER = "en_US.UTF-8";
  #    LC_TELEPHONE = "en_US.UTF-8";
  #    LC_TIME = "en_US.UTF-8";
  #    LC_COLLATE = "en_US.UTF-8";
  #  };

  services = {
    # The system journal filled its 4G cap (100 files); flushing/vacuuming it
    # during boot added several seconds. Keep it small instead.
    journald.settings.Journal.SystemMaxUse = "500M";

    #  services.desktopManager.plasma6.enable = true;

    xserver.xkb = {
      layout = "us,ru";
      variant = "";
    };

    # Enable CUPS to print documents.
    avahi = {
      enable = true;
      nssmdns4 = true;
      openFirewall = true;
    };

    # Enable storage device mounting and auto-mounting integration
    udisks2.enable = true;
    gvfs.enable = true;

    # Enable sound with pipewire.
    printing = {
      enable = true;
      drivers = with pkgs; [
        cups-filters
        cups-browsed
      ];
    }; # Enable sound with pipewire.
    pulseaudio.enable = false;
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };

    libinput.enable = true;

    openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        PermitRootLogin = "no";
      };
    };
  };
  security.rtkit.enable = true;

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.ktvsky = {
    isNormalUser = true;
    description = "ktvsky";
    extraGroups = [
      "input"
      "networkmanager"
      "wheel"
      "adbusers"
      "kvm"
      "docker"
      "gamemode"
    ];
  };

  nix.settings.trusted-users = [ "@wheel" ];

  #  programs.firefox.enable = true;
  system.stateVersion = "26.05"; # Did you read the comment?
}
