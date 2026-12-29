{ lib, ... }:

{
  imports = [
    ./work.nix
    ./modules/paseo.nix
  ];

  # chungus runs NixOS, which has no /bin/systemctl.
  systemd.user.systemctlPath = lib.mkForce "/run/current-system/sw/bin/systemctl";

  # chungus has no rclone.conf.
  services.rclone.enable = lib.mkForce false;

  services.gitPushBroker = {
    enable = true;
    repos = {
      "leanprover/lean4" = [ "sg/*" ];
      "leanprover/downstream-lean4" = [ "sg/*" ];
      "leanprover/distillery" = [ "*" ];
      "sgraf812/*" = [ "*" ];
    };
  };
}
