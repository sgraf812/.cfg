# Paseo daemon on 127.0.0.1:6767. The daemon, its agents and its terminals run
# in aiSandbox and can write to ~/code/lean.
#
# Set the password before the first start: paseo daemon set-password
{ pkgs, inputs, aiSandboxUnscoped, ... }:

let
  paseo = inputs.paseo.packages.${pkgs.stdenv.hostPlatform.system}.paseo;

  # The CLI finds the daemon by its PID, so it must run in the PID namespace of
  # the service.
  cli = pkgs.writeShellScriptBin "paseo" ''
    pid=$(systemctl --user show paseo.service -p MainPID --value)
    if [ "''${pid:-0}" != 0 ]; then
      # MainPID is bwrap outside the namespaces. Its child is bwrap inside them.
      inner=$(${pkgs.procps}/bin/pgrep -o -P "$pid")
      cwd=$PWD
      case $cwd/ in "$HOME"/code/lean/*) ;; *) cwd=$HOME/code/lean ;; esac
      exec ${pkgs.util-linux}/bin/nsenter -t "$inner" --user --mount --pid --uts \
        --preserve-credentials --wdns="$cwd" ${paseo}/bin/paseo "$@"
    fi
    if [ "''${1:-} ''${2:-}" = "daemon set-password" ]; then
      ${pkgs.coreutils}/bin/mkdir -p -m 700 "$HOME/.paseo"
      exec ${paseo}/bin/paseo "$@"
    fi
    echo "Paseo is not running. Run: systemctl --user start paseo" >&2
    exit 1
  '';

  # Every local user can connect to the port.
  requirePassword = pkgs.writeShellScript "paseo-require-password" ''
    if ! ${pkgs.jq}/bin/jq -e '.daemon.auth.password // empty' "$PASEO_HOME/config.json" >/dev/null; then
      echo "No Paseo password. Run: paseo daemon set-password" >&2
      exit 1
    fi
  '';
in
{
  home.packages = [ cli ];

  systemd.user.services.paseo = {
    Unit = {
      Description = "Paseo daemon for coding agents";
      # `paseo daemon set-password` creates the file.
      ConditionPathExists = "%h/.paseo/config.json";
    };

    Service = {
      Environment = [
        "PASEO_HOME=%h/.paseo"
        "PASEO_LISTEN=127.0.0.1:6767"
        # Paseo enables the relay if config.json has no value for it.
        "PASEO_RELAY_ENABLED=false"
        "PATH=%h/.nix-profile/bin:%h/.elan/bin:/run/wrappers/bin:/run/current-system/sw/bin:/usr/bin:/bin"
      ];
      WorkingDirectory = "%h/code/lean";
      RuntimeDirectory = "paseo";
      RuntimeDirectoryMode = "0700";
      ExecStartPre = "${requirePassword}";
      ExecStart = "${aiSandboxUnscoped} --hostname %H --bind %h/.paseo %h/.paseo --bind %t/paseo %t/paseo ${paseo}/bin/paseo daemon run";
      MemoryMax = "40G";
      Restart = "on-failure";
      RestartSec = 5;
    };

    Install.WantedBy = [ "default.target" ];
  };
}
