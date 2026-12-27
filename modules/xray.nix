{ config, lib, ... }:
let
  # Each secret holds a JSON fragment. Keep the quotes inside the encrypted
  # value and let sops-nix insert the fragments only at activation.
  secrets = [
    "xray-outbound"
    "xray-domains"
    "xray-networks"
  ];
  placeholders = map (name: config.sops.placeholder.${name}) secrets;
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
          domains = [ "geosite:category-ru" ];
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
    outbounds = [
      config.sops.placeholder.xray-outbound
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
      rules = [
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
        {
          type = "field";
          ip = [ "geoip:private" ];
          outboundTag = "direct";
        }
        {
          type = "field";
          domain = [ "geosite:category-ru" ];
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
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = 3;
      AmbientCapabilities = lib.mkForce "";
      CapabilityBoundingSet = lib.mkForce "";
    };
  };
}
