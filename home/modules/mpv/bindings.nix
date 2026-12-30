{ pkgs, ... }:
let
  wheelUp = "add volume 2";
  wheelDown = "add volume -2";
  # The OSC registers its own mouse bindings in the input section at startup.
  oscWheel = pkgs.writeText "mpv-osc-wheel.conf" ''
    WHEEL_UP {input} ${wheelUp}
    WHEEL_DOWN {input} ${wheelDown}
  '';
in
{
  programs.mpv = {
    enable = true;
    config.input-commands = "load-input-conf ${oscWheel}";
    bindings = {
      LEFT = "seek -5";
      RIGHT = "seek 5";
      "Ctrl+LEFT" = "playlist-prev";
      "Ctrl+RIGHT" = "playlist-next";
      MBTN_MID = "script-binding select/context-menu";
      MBTN_RIGHT = "cycle pause";
      WHEEL_UP = wheelUp;
      WHEEL_DOWN = wheelDown;
      "Ctrl+WHEEL_UP" = "add speed 0.1";
      "Ctrl+WHEEL_DOWN" = "add speed -0.1";
    };
  };
}
