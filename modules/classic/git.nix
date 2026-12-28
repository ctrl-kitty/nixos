{
  config,
  lib,
  pkgs,
  ...
}:
{
  # The global config conditionally includes /run/secrets/gitconfig-work.
  sops.secrets = lib.genAttrs [ "gitconfig" "gitconfig-work" ] (_: {
    sopsFile = ../../secrets/git.yaml;
    owner = "ktvsky";
    mode = "0400";
  });

  home-manager.users.ktvsky.home.file.".gitconfig".source =
    config.home-manager.users.ktvsky.lib.file.mkOutOfStoreSymlink config.sops.secrets.gitconfig.path;

  environment.systemPackages = with pkgs; [
    delta
  ];
  programs.git = {
    enable = true;
    config = {
      core.pager = "delta";
      interactive.diffFilter = "delta --color-only";
      delta = {
        navigate = true;
        line-numbers = true;
        side-by-side = false;
      };
      push.autoSetupRemote = true;
      alias = {
        st = "status -sb";
        s = "status --short --branch";

        ll = "log --oneline";
        lg = "log --oneline --decorate --graph";
        last = "log -1 HEAD --stat";

        cm = "commit -m";
        ca = "commit --amend";
        cane = "commit --amend --no-edit";

        co = "checkout";
        br = "branch";

        d = "diff";
        ds = "diff --staged";

        p = "push";
        pf = "push --force-with-lease";
        pl = "pull";

        rv = "remote -v";
      };
    };
  };
}
