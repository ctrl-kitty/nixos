{ pkgs, flakeHost, ... }:

let
  profile = import ./zsh-profile.nix { inherit (pkgs) lib zoxide; };
  # Claude Code pointed at the Kimi Code subscription endpoint.
  # The key is read from sops at runtime so it never lands in the nix store.
  kimiModel = "k3.1-pro";
  kimiSettings = pkgs.writeText "claude-kimi-settings.json" (builtins.toJSON {
    env = {
      ANTHROPIC_BASE_URL = "https://api.kimi.ai/coding/";
      ANTHROPIC_MODEL = kimiModel;
      ANTHROPIC_DEFAULT_OPUS_MODEL = kimiModel;
      ANTHROPIC_DEFAULT_SONNET_MODEL = kimiModel;
      ANTHROPIC_DEFAULT_HAIKU_MODEL = kimiModel;
      ANTHROPIC_DEFAULT_FABLE_MODEL = kimiModel;
      CLAUDE_CODE_SUBAGENT_MODEL = kimiModel;
      CLAUDE_CODE_AUTO_COMPACT_WINDOW = "262144";
      CLAUDE_CODE_MAX_CONTEXT_TOKENS = "262144";
      CLAUDE_CODE_EFFORT_LEVEL = "max";
    };
  });
in
{
  imports = [
    ./starship.nix
    ./git.nix
  ];
  sops.secrets."moonshot-api-key".owner = "ktvsky";

  environment.systemPackages = with pkgs; [
    eza # Modern ls replacement
    ripgrep # Fast grep alternative
    fd # Fast find alternative
    zoxide # Smart cd command
    dust # Modern du
    duf # Modern df
    procs # Modern ps
    bottom # Modern top/htop
    direnv # load .env from curr dir into shell
    yazi # terminal file manager
  ];

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestions.enable = true;
    syntaxHighlighting.enable = true;
    inherit (profile) setOptions histSize histFile interactiveShellInit;
    shellAliases = profile.shellAliases // {
      # System management (nh uses programs.nh.flake; -H picks the flake host)
      update = "nh os switch -H ${flakeHost}";
	  secrets = "nix-shell -p sops --run 'sops ~/.dotfiles/nixos/secrets/hermes.yaml'";
      clean = "nh clean all && nix store optimise && rm -rf /home/ktvsky/.local/share/Trash/";
      rebuild = "nh os build -H ${flakeHost}";
      upgrade = "nh os switch -H ${flakeHost} -u";
      repl = "nh os repl -H ${flakeHost}";
      ptun = "sudo tun2proxy-bin --proxy http://127.0.0.1:2080 --tun ptun";

      #      opencode = "export HTTPS_PROXY=http://127.0.0.1:2080 && steam-run opencode"; # opencode not statically linked yet
      opencode = "steam-run opencode";
      kimi = "ANTHROPIC_API_KEY=$(cat /run/secrets/moonshot-api-key) claude --settings ${kimiSettings}";
      #     equibop = "export HTTPS_PROXY=http://127.0.0.1:2080 && equibop";
    };
  };

  programs.fzf = {
    keybindings = true;
    fuzzyCompletion = true;
  };

  users = {
    defaultUserShell = pkgs.zsh;
    extraUsers = {
      ktvsky.shell = pkgs.zsh;
      root.shell = pkgs.zsh;
    };
  };

}
