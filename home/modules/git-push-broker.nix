# Lets the processes in aiSandbox push to the GitHub branches in
# services.gitPushBroker.repos. The broker runs outside the sandbox and holds
# the tokens. It accepts no tags and no deletions.
{ config, pkgs, lib, ... }:

let
  cfg = config.services.gitPushBroker;

  python = "${pkgs.python3}/bin/python3 -I";

  policy = pkgs.writeText "git-push-broker.json" (builtins.toJSON {
    inherit (cfg) repos tokenDir;
    url = "https://github.com";
    apiUrl = "https://api.github.com";
  });

  remoteHelper = pkgs.writeShellScriptBin "git-remote-broker" ''
    exec ${python} ${./git-push-broker/git-remote-broker.py} "$@"
  '';
in
{
  options.services.gitPushBroker = {
    enable = lib.mkEnableOption "the push broker for aiSandbox";

    repos = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        "leanprover/lean4" = [ "sg/*" ];
        "sgraf812/*" = [ "*" ];
      };
      description = ''
        Maps globs of GitHub repositories to globs of the branches that they
        accept. A repository accepts the branches of all entries that match it.
        `*` matches every string, including `/`.
      '';
    };

    tokenDir = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/.config/git-push-broker";
      description = ''
        Directory with one GitHub token per repository owner, for example
        `leanprover`. Each token has `Contents: write`.
      '';
    };

    gitConfig = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      description = "Git configuration that sends GitHub pushes to the broker.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ remoteHelper ];

    services.gitPushBroker.gitConfig = pkgs.writeText "aiSandbox-gitconfig" ''
      [url "https://github.com/"]
        insteadOf = git@github.com:
        insteadOf = ssh://git@github.com/
      [url "broker::"]
        pushInsteadOf = git@github.com:
        pushInsteadOf = ssh://git@github.com/
        pushInsteadOf = https://github.com/
    '';

    systemd.user.sockets.git-push-broker = {
      Unit.Description = "Push broker for aiSandbox";
      Socket = {
        ListenStream = "%t/git-push-broker/socket";
        SocketMode = "0600";
        DirectoryMode = "0700";
        Accept = true;
      };
      Install.WantedBy = [ "sockets.target" ];
    };

    systemd.user.services."git-push-broker@" = {
      Unit.Description = "Push broker for aiSandbox";
      Service = {
        ExecStart = "${python} ${./git-push-broker/broker.py} ${policy}";
        StandardInput = "socket";
        StandardOutput = "socket";
        StandardError = "journal";
      };
    };
  };
}
