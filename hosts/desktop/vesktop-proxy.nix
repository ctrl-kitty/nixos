{ config, lib, pkgs, ... }:

let
  user = "ktvsky";
  slice = "vesktopproxy.slice";
  mark = "0x40000000";
  table = "2080";
  priority = "10820";
  port = 19080;
  ip = "${pkgs.iproute2}/bin/ip";
  nft = "${pkgs.nftables}/bin/nft";
  systemctl = "${pkgs.systemd}/bin/systemctl";

  relayConfig = (pkgs.formats.json { }).generate "vesktop-proxy.json" {
    log.level = "warn";
    inbounds = map (listen: {
      type = "tproxy";
      inherit listen;
      listen_port = port;
    }) [ "127.0.0.1" "::1" ];
    outbounds = [{
      type = "socks";
      tag = "throne";
      server = "127.0.0.1";
      server_port = 2080;
      version = "5";
    }];
    route = {
      final = "throne";
      # The host's LAN resolver is not reachable from the proxy's egress.
      rules = [{
        port = 53;
        action = "route";
        outbound = "throne";
        override_address = "1.1.1.1";
      }];
    };
  };

  addRoutes = pkgs.writeShellScript "vesktop-proxy-add-routes" ''
    set -eu
    ${ip} -4 route replace local 0.0.0.0/0 dev lo table ${table}
    ${ip} -6 route replace local ::/0 dev lo table ${table}
    ${ip} -4 rule add pref ${priority} fwmark ${mark}/${mark} lookup ${table}
    ${ip} -6 rule add pref ${priority} fwmark ${mark}/${mark} lookup ${table}
  '';
  removeRoutes = pkgs.writeShellScript "vesktop-proxy-remove-routes" ''
    ${ip} -4 rule del pref ${priority} fwmark ${mark}/${mark} lookup ${table} || true
    ${ip} -6 rule del pref ${priority} fwmark ${mark}/${mark} lookup ${table} || true
    ${ip} -4 route del local 0.0.0.0/0 dev lo table ${table} || true
    ${ip} -6 route del local ::/0 dev lo table ${table} || true
  '';

  # nft resolves the slice to a cgroup ID when it installs the rule. Refresh
  # the rule on launch because logging out can destroy the user manager.
  armProxy = pkgs.writeShellScript "vesktop-proxy-arm" ''
    set -eu
    ${systemctl} is-active --quiet vesktop-proxy.service
    uid=$(${pkgs.coreutils}/bin/id -u ${user})
    ${nft} -f - <<RULES
    destroy table inet vesktop_proxy
    table inet vesktop_proxy {
      chain output {
        type route hook output priority mangle; policy accept;
        socket cgroupv2 level 4 "user.slice/user-$uid.slice/user@$uid.service/${slice}" jump vesktop
      }
      chain vesktop {
        meta l4proto { tcp, udp } th dport 53 meta mark set meta mark | ${mark} return
        fib daddr type local return
        fib daddr type { multicast, broadcast } drop
        meta l4proto { tcp, udp } meta mark set meta mark | ${mark} return
        drop
      }
      chain guard {
        type filter hook postrouting priority filter; policy accept;
        meta mark & ${mark} != 0 oifname != "lo" drop
      }
      chain prerouting {
        type filter hook prerouting priority mangle; policy accept;
        iifname "lo" meta mark & ${mark} != 0 meta l4proto { tcp, udp } tproxy ip to 127.0.0.1:${toString port} accept
        iifname "lo" meta mark & ${mark} != 0 meta l4proto { tcp, udp } tproxy ip6 to [::1]:${toString port} accept
        iifname "lo" meta mark & ${mark} != 0 drop
      }
    }
    RULES
  '';

  launchInScope = pkgs.writeShellScript "discord-proxy-launch" ''
    # Throne can take more than ten seconds to bind at login.
    for attempt in {1..300}; do
      if ${systemctl} is-active --quiet vesktop-proxy.service &&
         (true </dev/tcp/127.0.0.1/2080) 2>/dev/null; then
        if ! ${config.security.wrapperDir}/sudo -n ${armProxy}; then
          echo "Could not enable Discord proxy routing." >&2
          exit 1
        fi
        exec "$@"
      fi
      ${pkgs.coreutils}/bin/sleep 0.2
    done
    echo "Discord proxy or Throne at 127.0.0.1:2080 is unavailable." >&2
    exit 1
  '';

  proxiedClient = package: ''
    exec ${pkgs.systemd}/bin/systemd-run --user --scope --quiet --slice=${slice} -- \
      ${launchInScope} ${lib.getExe package} "$@"
  '';
  phoenix = pkgs.writeShellScriptBin "discord-phoenix" (proxiedClient pkgs.discord-phoenix);
  proxyScope = ''
    [Scope]
    Slice=${slice}
  '';
in
{
  systemd.services.vesktop-proxy-routes = {
    description = "Policy routing for the Vesktop transparent proxy";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = addRoutes;
      ExecStopPost = removeRoutes;
    };
  };

  systemd.services.vesktop-proxy = {
    description = "Forward Vesktop and Discord Phoenix TCP and UDP to Throne";
    wantedBy = [ "multi-user.target" ];
    requires = [ "vesktop-proxy-routes.service" ];
    after = [ "vesktop-proxy-routes.service" ];
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.sing-box} run -c ${relayConfig}";
      DynamicUser = true;
      AmbientCapabilities = [ "CAP_NET_ADMIN" ];
      CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
      NoNewPrivileges = true;
      Restart = "on-failure";
    };
  };

  security.sudo.extraRules = [{
    users = [ user ];
    commands = [{
      command = ''${armProxy} ""'';
      options = [ "NOPASSWD" ];
    }];
  }];

  home-manager.users.${user} = {
    # Keep portal-created scopes in the same slice as the original process.
    xdg.configFile."systemd/user/app-vesktop-.scope.d/proxy.conf".text = proxyScope;
    xdg.configFile."systemd/user/app-com.discord.libdiscord-.scope.d/proxy.conf".text = proxyScope;

    # Expose only the proxied launcher. Leave discord:// links and autostart to Vesktop.
    home.packages = [ phoenix ];
    xdg.desktopEntries."com.discord.libdiscord" = {
      name = "Discord Phoenix";
      exec = "${phoenix}/bin/discord-phoenix %u";
      icon = "${pkgs.discord-phoenix}/share/icons/hicolor/256x256/apps/com.discord.libdiscord.png";
      categories = [ "Network" "InstantMessaging" ];
      settings.StartupWMClass = "com.discord.libdiscord";
    };

    programs.nixcord.vesktop.package =
      lib.makeOverridable (args:
        let
          unwrapped = pkgs.unstable.vesktop.override args;
          launcher = pkgs.writeShellScript "vesktop" (proxiedClient unwrapped);
        in
        pkgs.symlinkJoin {
          inherit (unwrapped) name meta;
          paths = [ unwrapped ];
          postBuild = ''
            rm "$out/bin/vesktop" "$out/share/applications/vesktop.desktop"
            ln -s ${launcher} "$out/bin/vesktop"
            substitute ${unwrapped}/share/applications/vesktop.desktop "$out/share/applications/vesktop.desktop" \
              --replace-fail 'Exec=vesktop ' "Exec=$out/bin/vesktop "
          '';
        }
      ) { };
  };
}
