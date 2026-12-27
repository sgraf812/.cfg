# Paseo daemon on the Unix socket $XDG_RUNTIME_DIR/paseo/daemon.sock, which only
# this user can reach. The daemon, its agents and its terminals run in aiSandbox
# and can write to ~/code/lean and ~/code/nix/config.
#
# Clients connect through the relay. To add one, run `paseo daemon pair`.
{ pkgs, inputs, aiSandbox, ... }:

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
      case $cwd/ in "$HOME"/code/lean/*|"$HOME"/code/nix/config/*) ;; *) cwd=$HOME/code/lean ;; esac
      exec ${pkgs.util-linux}/bin/nsenter -t "$inner" --user --mount --pid --uts \
        --preserve-credentials --wdns="$cwd" ${paseo}/bin/paseo "$@"
    fi
    echo "Paseo is not running. Run: systemctl --user start paseo" >&2
    exit 1
  '';
in
{
  home.packages = [ cli ];

  systemd.user.services.paseo = {
    Unit.Description = "Paseo daemon for coding agents";

    Service = {
      Environment = [
        "PASEO_HOME=%h/.paseo"
        "PASEO_LISTEN=unix://%t/paseo/daemon.sock"
        # The phone connects through relay.paseo.sh, end-to-end encrypted. The
        # link from `paseo daemon pair` gives full access to the daemon.
        "PASEO_RELAY_ENABLED=true"
        "PATH=%h/.nix-profile/bin:%h/.elan/bin:/run/wrappers/bin:/run/current-system/sw/bin:/usr/bin:/bin"
      ];
      WorkingDirectory = "%h/code/lean";
      RuntimeDirectory = "paseo";
      RuntimeDirectoryMode = "0700";
      ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p -m 700 %h/.paseo";
      ExecStart = "${aiSandbox}/bin/aiSandbox --hostname %H --bind %h/.paseo %h/.paseo --bind %t/paseo %t/paseo ${paseo}/bin/paseo daemon run";
      Slice = "ai.slice";
      # An out-of-memory kill in one agent leaves the daemon running.
      OOMPolicy = "continue";
      Restart = "on-failure";
      RestartSec = 5;
    };

    Install.WantedBy = [ "default.target" ];
  };
}
