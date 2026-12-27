# Forwards localhost:6767 to the Paseo daemon on chungus.
{ pkgs, ... }:

{
  systemd.user.services.paseo-tunnel = {
    Unit.Description = "SSH tunnel to the Paseo daemon on chungus";

    Service = {
      ExecStart = builtins.concatStringsSep " " [
        "${pkgs.openssh}/bin/ssh -N"
        "-o BatchMode=yes"
        "-o ExitOnForwardFailure=yes"
        "-o ServerAliveInterval=15"
        "-p 443"
        # 1007 is the uid of sg on chungus.
        "-L 127.0.0.1:6767:/run/user/1007/paseo/daemon.sock"
        # The alias `chungus` in ~/.ssh/config also forwards port 8080.
        "sg@chungus.lean-fro.org"
      ];
      Restart = "always";
      RestartSec = 10;
    };

    Install.WantedBy = [ "default.target" ];
  };
}
