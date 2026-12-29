# aiSandbox [BWRAP_OPTION..] CMD: run CMD in a bubblewrap sandbox in ai.slice.
# $PWD, ~/code/lean/lean4, ~/code/nix/config, ~/.elan, ~/.cache and the state of
# Claude, Codex (~/.codex) and Antigravity (~/.gemini) are writable.
#
# gh authenticates with the token in ~/.config/aiSandbox/github-token (mode 0600).
# git pushes to GitHub through git-push-broker.nix.
{ config, pkgs, lib, ... }:

let
  broker = config.services.gitPushBroker;

  aiSandbox = pkgs.writeShellScriptBin "aiSandbox" ''
    set -eu
    if [[ $(</proc/self/cgroup) != */ai.slice/* ]]; then
      exec systemd-run --user --scope --quiet --slice=ai.slice "$0" "$@"
    fi

    state=/tmp/aiSandbox-$USER
    # Fails if another user owns the directory.
    ${pkgs.coreutils}/bin/install -d -m 700 "$state" "$state/tmp" "$state/home"
    ${pkgs.coreutils}/bin/mkdir -p -m 700 "$HOME/.codex" "$HOME/.gemini"

    runtime=''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}
    ${lib.optionalString broker.enable ''${pkgs.coreutils}/bin/install -d -m 700 "$runtime/git-push-broker"''}
    token=$HOME/.config/aiSandbox/github-token
    if [ -r "$token" ]; then
      GITHUB_TOKEN=$(<"$token")
      export GITHUB_TOKEN
    fi

    # The tmpfs on $runtime hides the D-Bus socket. With that socket, a process
    # can start a unit outside the sandbox.
    exec ${pkgs.bubblewrap}/bin/bwrap \
      --hostname bubblewrap --unshare-uts --unshare-pid --die-with-parent \
      --ro-bind / / \
      --bind "$state/tmp" /tmp \
      --dev /dev \
      --proc /proc \
      --tmpfs "$runtime" \
      ${lib.optionalString broker.enable ''--ro-bind "$runtime/git-push-broker" "$runtime/git-push-broker" --setenv GIT_PUSH_BROKER "$runtime/git-push-broker/socket" --setenv GIT_CONFIG_SYSTEM ${broker.gitConfig}''} \
      --bind "$state/home" /home \
      --bind "$HOME/.elan" "$HOME/.elan" \
      --ro-bind "$HOME/.nix-profile" "$HOME/.nix-profile" \
      --ro-bind "$HOME/.local" "$HOME/.local" \
      --ro-bind-try "$HOME/.vscode-server" "$HOME/.vscode-server" \
      --ro-bind-try "$HOME/.config/git" "$HOME/.config/git" \
      --ro-bind-try "$HOME/.config/jj" "$HOME/.config/jj" \
      --ro-bind-try "$HOME/.zuliprc" "$HOME/.zuliprc" \
      --ro-bind-try "$HOME/code/lean" "$HOME/code/lean" \
      --bind-try "$HOME/code/lean/lean4" "$HOME/code/lean/lean4" \
      --bind-try "$HOME/code/nix/config" "$HOME/code/nix/config" \
      --bind "$HOME/.claude" "$HOME/.claude" \
      --bind "$HOME/.codex" "$HOME/.codex" \
      --bind "$HOME/.gemini" "$HOME/.gemini" \
      --bind "$HOME/.cache" "$HOME/.cache" \
      --bind "$HOME/.claude.json" "$HOME/.claude.json" \
      --bind "$PWD" "$PWD" \
      "$@"
  '';
in
{
  home.packages = [ aiSandbox ];
  _module.args = { inherit aiSandbox; };

  # All AI processes share this memory limit.
  systemd.user.slices.ai = {
    Unit.Description = "AI agents and their builds";
    Slice = {
      MemoryMax = "40G";
      MemorySwapMax = "0";
      CPUWeight = 50;
    };
  };
}
