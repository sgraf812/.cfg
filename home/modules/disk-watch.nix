{ config, pkgs, lib, ... }:

# Weekly check of the size of $HOME. Above the limit, the check writes
# ~/.disk-warning (printed by every new zsh) and posts to the ntfy.sh topic
# named in ~/.config/disk-watch/ntfy-topic, if that file exists.

let
  limitGiB = 400;
  warning = "${config.home.homeDirectory}/.disk-warning";
  topicFile = "${config.xdg.configHome}/disk-watch/ntfy-topic";
  check = pkgs.writeShellApplication {
    name = "disk-watch";
    runtimeInputs = [ pkgs.coreutils pkgs.curl ];
    text = ''
      kib=$(du -sxk "$HOME" 2>/dev/null | cut -f1 || true)
      gib=$(( kib / 1024 / 1024 ))
      if [ "$gib" -le ${toString limitGiB} ]; then
        rm -f ${warning}
        exit 0
      fi
      msg="Home directory uses ''${gib}G (limit ${toString limitGiB}G). Run /reclaim-disk."
      echo "$(date +%F): $msg" > ${warning}
      if [ -s ${topicFile} ]; then
        curl -fsS -H "Title: Disk usage" -d "$msg" "https://ntfy.sh/$(cat ${topicFile})" >/dev/null
      fi
    '';
  };
in
{
  systemd.user.services.disk-watch = {
    Unit.Description = "Warn when $HOME exceeds ${toString limitGiB}G";
    Service = {
      Type = "oneshot";
      ExecStart = "${check}/bin/disk-watch";
      Nice = 19;
      IOSchedulingClass = "idle";
    };
  };

  systemd.user.timers.disk-watch = {
    Unit.Description = "Weekly check of $HOME size";
    Timer = {
      OnCalendar = "Fri 12:00 Europe/Berlin";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };

  programs.zsh.initContent = ''
    [ -f ${warning} ] && print -P "%F{red}$(<${warning})%f"
  '';
}
