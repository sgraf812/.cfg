{ lib, hostname, ... }:

# Personal, user-level Claude Code config loaded in every session.
# CLAUDE.md lives at ~/.claude/CLAUDE.md; skills under ~/.claude/skills/.
# Edit the sources in ./claude/. The build scope in CLAUDE.md is sized per
# host here. The laptop gets hard caps. On the work box, builds
# run in ai.slice (see ai-sandbox.nix), which holds the limits.
let
  laptop = {
    props = "-p MemoryMax=6G -p MemorySwapMax=0 -p CPUQuota=800% -p CPUWeight=50";
    jobs = "8";
  };
  caps = {
    nixos-framework = laptop;
    chungus = { props = "--slice=ai.slice"; jobs = "96"; };
  }.${hostname} or laptop;
in
{
  home.file.".claude/CLAUDE.md".text = builtins.replaceStrings
    [ "@PROPS@" "@JOBS@" ] [ caps.props caps.jobs ]
    (builtins.readFile ./claude/CLAUDE.md);
  home.file.".claude/skills" = {
    source = ./claude/skills;
    recursive = true;
  };
}
