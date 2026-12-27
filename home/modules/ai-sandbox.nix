# aiSandbox [BWRAP_OPTION..] CMD: run CMD in a bubblewrap sandbox with a memory
# limit. $PWD, ~/code/lean/lean4, ~/.elan, ~/.cache and the Claude state are
# writable.
#
# gh authenticates with the token in ~/.config/aiSandbox/github-token (mode 0600).
{ pkgs, ... }:

let
  # aiSandbox without the systemd scope, for units that set their own limit.
  aiSandboxUnscoped = pkgs.writeShellScript "aiSandboxUnscoped" ''
    set -eu
    state=/tmp/aiSandbox-$USER
    # Fails if another user owns the directory.
    ${pkgs.coreutils}/bin/install -d -m 700 "$state" "$state/tmp" "$state/home"

    runtime=''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}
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
      --bind "$HOME/.claude" "$HOME/.claude" \
      --bind "$HOME/.cache" "$HOME/.cache" \
      --bind "$HOME/.claude.json" "$HOME/.claude.json" \
      --bind "$PWD" "$PWD" \
      "$@"
  '';

  aiSandbox = pkgs.writeShellScriptBin "aiSandbox" ''
    exec systemd-run --user --scope --quiet -p MemoryMax=40G \
      ${aiSandboxUnscoped} "$@"
  '';
in
{
  home.packages = [ aiSandbox ];
  _module.args = { inherit aiSandboxUnscoped; };
}
