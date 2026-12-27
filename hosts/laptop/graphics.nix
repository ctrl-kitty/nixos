{ config, lib, pkgs, ... }:
let
  # Load the dGPU only when needed instead of probing it during boot.
  nvidiaLoadHelper = pkgs.writeShellScriptBin "nvidia-load-helper" ''
    set -eu
    for module in nvidia nvidia_modeset nvidia_drm nvidia_uvm; do
      ${pkgs.kmod}/bin/modprobe "$module"
    done
    ${config.systemd.package}/bin/udevadm settle --timeout=10 || true
  '';

  nvidiaLoad = pkgs.writeShellScriptBin "nvidia-load" ''
    exec /run/wrappers/bin/sudo -n ${nvidiaLoadHelper}/bin/nvidia-load-helper
  '';

  nvidiaCdiWanted = pkgs.writeShellScriptBin "nvidia-cdi-wanted" ''
    set -eu
    ${nvidiaLoadHelper}/bin/nvidia-load-helper || true
    ${pkgs.coreutils}/bin/touch /run/nvidia-cdi-wanted
  '';
in
{
  services.xserver.videoDrivers = [
    "nvidia"
    "amdgpu"
  ];

  # Keep the boot module list explicit; no NVIDIA modules at boot.
  boot.kernelModules = lib.mkForce [
    "atkbd"
    "br_netfilter"
    "bridge"
    "ctr"
    "kvm-amd"
    "loop"
    "uinput"
    "v4l2loopback"
    "veth"
    "xt_nat"
  ];

  # Do not let udev autoload NVIDIA by PCI modalias during boot.
  # Explicit `modprobe nvidia ...` still works when we need the dGPU.
  boot.blacklistedKernelModules = [
    "nvidia"
    "nvidia_modeset"
    "nvidia_drm"
    "nvidia_uvm"
  ];

  # Allow `ktvsky` to run only the fixed module-loader helper without a password.
  security.sudo.extraRules = [
    {
      users = [ "ktvsky" ];
      commands = [
        {
          command = "${nvidiaLoadHelper}/bin/nvidia-load-helper";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  # Generate the NVIDIA CDI spec only after Docker has started the marker unit.
  # Otherwise the NixOS udev rule (KERNEL=="nvidia") would regenerate it on boot.
  systemd.services.nvidia-cdi-wanted = {
    description = "Prepare NVIDIA CDI generation for Docker";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${nvidiaCdiWanted}/bin/nvidia-cdi-wanted";
    };
    before = [ "nvidia-container-toolkit-cdi-generator.service" ];
  };
  systemd.services.nvidia-container-toolkit-cdi-generator = {
    wantedBy = lib.mkForce [ ];
    unitConfig.ConditionPathExists = "/run/nvidia-cdi-wanted";
    after = [ "nvidia-cdi-wanted.service" ];
  };
  systemd.services.docker = {
    wants = [
      "nvidia-cdi-wanted.service"
      "nvidia-container-toolkit-cdi-generator.service"
    ];
    after = [
      "nvidia-cdi-wanted.service"
      "nvidia-container-toolkit-cdi-generator.service"
    ];
  };

  # Warm the dGPU module after the login screen has had time to appear.
  systemd.services.nvidia-warm = {
    description = "Load NVIDIA kernel modules after boot";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${nvidiaLoadHelper}/bin/nvidia-load-helper";
    };
  };
  systemd.timers.nvidia-warm = {
    wantedBy = [ "timers.target" ];
    timerConfig.OnBootSec = "30s";
  };

  hardware.nvidia-container-toolkit.enable = true;
  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = false;
    powerManagement.finegrained = true;
    open = true;
    nvidiaSettings = true;

    prime = {
      offload = {
        enable = true;
        # Replaced below with a wrapper that loads the modules on demand.
        enableOffloadCmd = false;
      };
      amdgpuBusId = "PCI:0:5:0";
      nvidiaBusId = "PCI:0:1:0";
    };
  };

  environment.systemPackages = [
    nvidiaLoad
    (pkgs.writeShellScriptBin "nvidia-offload" ''
      if [ ! -e /dev/nvidiactl ] || [ ! -e /dev/nvidia-uvm ] || [ ! -d /sys/module/nvidia_drm ]; then
        ${nvidiaLoad}/bin/nvidia-load || exit 1
      fi
      export __NV_PRIME_RENDER_OFFLOAD=1
      export __NV_PRIME_RENDER_OFFLOAD_PROVIDER=NVIDIA-G0
      export __GLX_VENDOR_LIBRARY_NAME=nvidia
      export __VK_LAYER_NV_optimus=NVIDIA_only
      exec "$@"
    '')
  ];

  environment.sessionVariables = {
    VDPAU_DRIVER = "radeonsi";
    LIBVA_DRIVER_NAME = "radeonsi";
  };
}
