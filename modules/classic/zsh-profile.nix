{ lib, zoxide }:
{
  setOptions = [
    "HIST_IGNORE_ALL_DUPS"
    "HIST_FIND_NO_DUPS"
    "HIST_SAVE_NO_DUPS"
    "SHARE_HISTORY"
    "APPEND_HISTORY"
    "INC_APPEND_HISTORY"
    "AUTO_CD"
    "CORRECT"
  ];

  shellAliases = {
    ls = "eza --icons --group-directories-first";
    ll = "eza -l --icons --group-directories-first";
    la = "eza -la --icons --group-directories-first";
    lt = "eza --tree --level=2 --icons";
    find = "fd";
    du = "dust";
    df = "duf";
  };

  histSize = 50000;
  histFile = "$HOME/.zsh_history";
  interactiveShellInit = ''
    bindkey -e
    export KEYTIMEOUT=1
    eval "$(${zoxide}/bin/zoxide init zsh --cmd cd)"
    bindkey "^[[1;5D" backward-word
    bindkey "^[[1;5C" forward-word
    bindkey "^[[3~" delete-char
    bindkey "^H" backward-kill-word
    bindkey "^[[3;5~" delete-word
  '';

  starshipSettings = {
    add_newline = true;
    format = lib.concatStrings [
      "$username"
      "$hostname"
      "$directory"
      "$git_branch"
      "$git_status"
      "$nix_shell"
      "$nodejs"
      "$python"
      "$rust"
      "$golang"
      "$cmd_duration"
      "$line_break"
      "$character"
    ];
    character = {
      success_symbol = "[➜](bold green)";
      error_symbol = "[➜](bold red)";
    };
    cmd_duration.min_time = 500;
  };
}
