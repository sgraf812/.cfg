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
}
