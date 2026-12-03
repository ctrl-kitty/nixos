{ ... }:
{
  programs.mpv = {
    config = {
      # General
      border = "no";
      autofit = "100%x100%";
      save-position-on-quit = true;
      keep-open = "always";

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

    profiles = {
      "extension.gif" = {
        loop-file = "inf";
        interpolation = "no";
      };
    };
  };
}
