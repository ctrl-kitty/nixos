{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Russian bypass lists imported from the Remnawave server.
  xrayGeodata = pkgs.runCommand "xray-geodata" { } ''
    mkdir -p $out
    ln -s ${./xray-data/geoip.dat} $out/geoip.dat
    ln -s ${./xray-data/geosite.dat} $out/geosite.dat
  '';
  # Each secret holds a JSON fragment. Keep the quotes inside the encrypted
  # value and let sops-nix insert the fragments only at activation.
  secrets = [
    "xray-vless-users"
    "xray-xhttp-address"
    "xray-xhttp-stream"
    "xray-grpc-address"
    "xray-grpc-stream"
    "xray-domains"
    "xray-networks"
  ];
  placeholders = map (name: config.sops.placeholder.${name}) secrets;
  vless = transport: port: {
    tag = transport;
    protocol = "vless";
    settings.vnext = [
      {
        inherit port;
        address = config.sops.placeholder."xray-${transport}-address";
        users = config.sops.placeholder.xray-vless-users;
      }
    ];
    streamSettings = config.sops.placeholder."xray-${transport}-stream";
  };
  socks = {
    protocol = "socks";
    settings = {
      auth = "noauth";
      udp = true;
    };
  };
  sniffing = {
    enabled = true;
    destOverride = [
      "http"
      "tls"
      "quic"
    ];
    # Preserve literal corporate IPs even if the request has a different SNI.
    ipsExcluded = config.sops.placeholder.xray-networks;
  };
  settings = {
    log.loglevel = "warning";
    dns = {
      hosts."dns.google" = [
        "8.8.8.8"
        "8.8.4.4"
      ];
      queryStrategy = "UseIP";
      servers = [
        {
          address = "77.88.8.8";
          port = 53;
          domains = [ "geosite:ru" ];
        }
        "https://dns.google/dns-query"
      ];
    };
    inbounds = [
      # Xray's SOCKS listener also accepts HTTP proxy requests and CONNECT.
      (
        socks
        // {
          tag = "mixed-in";
          listen = "0.0.0.0";
          port = 2080;
          inherit sniffing;
        }
      )
      (
        socks
        // {
          tag = "socks-in";
          listen = "127.0.0.1";
          port = 10808;
          inherit sniffing;
        }
      )
      {
        tag = "http-in";
        listen = "127.0.0.1";
        port = 10809;
        protocol = "http";
        inherit sniffing;
      }
    ];
    observatory = {
      subjectSelector = [ "xhttp" ];
      probeURL = "https://www.youtube.com/generate_204";
      probeInterval = "15s";
    };
    outbounds = [
      # Only unmatched traffic reaches the default outbound. A catch-all rule
      # would skip the second (GeoIP) pass of IPIfNonMatch.
      {
        tag = "proxy";
        protocol = "loopback";
        settings.inboundTag = "vpn-default";
      }
      (vless "xhttp" 443)
      (vless "grpc" 8443)
      {
        tag = "corp";
        protocol = "socks";
        settings.servers = [
          {
            address = "127.0.0.1";
            port = 1080;
          }
        ];
        # SOCKS5h: pass the hostname as-is for resolution inside the work VPN.
        targetStrategy = "AsIs";
      }
      {
        tag = "direct";
        protocol = "freedom";
        settings.domainStrategy = "UseIP";
      }
      {
        tag = "block";
        protocol = "blackhole";
      }
    ];
    routing = {
      domainStrategy = "IPIfNonMatch";
      balancers = [
        {
          tag = "vpn";
          selector = [ "xhttp" ];
          fallbackTag = "grpc";
          strategy.type = "roundRobin";
        }
      ];
      rules = [
        {
          type = "field";
          inboundTag = [ "vpn-default" ];
          balancerTag = "vpn";
        }
        {
          type = "field";
          domain = config.sops.placeholder.xray-domains;
          outboundTag = "corp";
        }
        {
          type = "field";
          ip = config.sops.placeholder.xray-networks;
          outboundTag = "corp";
        }
        # Steam: bypass the upstream proxy; work destinations above still win.
        {
          type = "field";
          process = [
            "steam"
            "steamwebhelper"
          ];
          outboundTag = "direct";
        }
        # OpenCode: bypass the upstream proxy; work destinations above still win.
        {
          type = "field";
          domain = [
            "domain:opencode.ai"
            "domain:models.dev"
            "domain:github.com"
            "domain:githubusercontent.com"
            "domain:registry.npmjs.org"
            "domain:googleapis.com"
            "domain:accounts.google.com"
            "domain:gstatic.com"
          ];
          outboundTag = "direct";
        }
        {
          type = "field";
          ip = [ "geoip:private" ];
          outboundTag = "direct";
        }
        {
          type = "field";
          domain = [ "geosite:ru" ];
          outboundTag = "direct";
        }
        {
          type = "field";
          ip = [ "geoip:ru" ];
          outboundTag = "direct";
        }
      ];
    };
  };
in
{
  sops.secrets = lib.genAttrs secrets (_: {
    sopsFile = ../secrets/xray.json;
    format = "json";
  });
  sops.templates."xray.json" = {
    content = builtins.replaceStrings (map builtins.toJSON placeholders) placeholders (
      builtins.toJSON settings
    );
    restartUnits = [ "xray.service" ];
  };

  services.xray = {
    enable = true;
    settingsFile = config.sops.templates."xray.json".path;
  };
  systemd.services.xray = {
    after = [ "firewall.service" ];
    requires = [ "firewall.service" ];
    environment.XRAY_LOCATION_ASSET = xrayGeodata;
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = 3;
      # Process-based routing reads /proc/<pid>/fd, which requires Xray to share
      # the target process's UID. Run as the desktop user instead of DynamicUser.
      DynamicUser = lib.mkForce false;
      User = "ktvsky";
      AmbientCapabilities = lib.mkForce "";
      CapabilityBoundingSet = lib.mkForce "";
    };
  };
}
