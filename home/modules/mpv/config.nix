{ ... }:
{
  programs.mpv = {
    config = {
      # General
      border = "no";
      autofit = "100%x100%";
      save-position-on-quit = true;
      autocreate-playlist = "same";
      directory-mode = "ignore";
      osd-playlist-entry = "filename";
      idle = "once";
      keep-open = "yes";

      # VIDEO
      hwdec = "fast";
      vo = "gpu";
      gpu-context = "wayland";
      # Let the compositor size the window while mpv preserves the video's aspect ratio.
      keepaspect-window = false;
      wayland-configure-bounds = "yes";
      profile = "fast";
      vd-lavc-dr = "yes";
      hwdec-codecs = "all";

      # AUDIO
      af-add = "scaletempo2";
      alang = "ru";
      audio-file-auto = "fuzzy";

      # SUBS
      slang = "ru,en";
      sub-auto = "fuzzy";
      sub-file-paths = "RUS/**:Subs:RUS Subs/**:Rus Subs/**:Rus/**:Rus subs/**:ENG Subs/**";
    };

    scriptOpts.osc = {
      windowcontrols_independent = "no";
      deadzonesize = 0;
    };

    profiles = {
      "extension.gif" = {
        loop-file = "inf";
        interpolation = "no";
      };
    };
  };

  # Cover keyboard, mouse and playlist selection without bookmarking finished episodes.
  xdg.configFile."mpv/scripts/resume-playlist.lua".text = ''
    mp.add_hook("on_unload", 50, function()
        local playing = mp.get_property_number("playlist-playing-pos", -1)
        local target = mp.get_property_number("playlist-pos", -1)
        if playing >= 0 and target >= 0 and playing ~= target
            and mp.get_property_bool("save-position-on-quit")
            and not mp.get_property_bool("eof-reached") then
            mp.command("write-watch-later-config")
        end
    end)
  '';
}
