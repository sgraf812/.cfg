{ config, pkgs, lib, unstable, inputs, ... }:

let

  graphicalService = descr: pkg: exe: {
    Unit = {
      Description = "${descr}";
      Documentation = "man:${exe}(1)";
      After = "graphical-session-pre.target";
      PartOf = "graphical-session.target";
    };

    Service = {
      ExecStart = "${pkg}/bin/${exe}";
      Restart = "on-abnormal";
    };

    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };

in

{
  imports = [
    ./private.nix
    ./modules/dconf.nix
    ./modules/kitty.nix
    ./modules/paseo-tunnel.nix
    ./modules/rclone.nix
  ];

  home.packages = with pkgs; [
    binutils # ar and stuff
    cabal2nix
    cabal-install
    inputs.cursor.packages.x86_64-linux.cursor
    # discord # somehow broken.. can't satisfy libasound
    file
    dconf # some tools need this to preserve settings
    gcc
    ghc
    #(pkgs.writeShellScriptBin "ghc910" ''exec -a $0 ${haskell.compiler.ghc910}/bin/ghc "$@"'')
    gnome-tweaks
    gnome-shell-extensions
    gnomeExtensions.bluetooth-quick-connect
    gnomeExtensions.clipboard-indicator
#    gnomeExtensions.system-monitor
    gnomeExtensions.impatience
    gnomeExtensions.pop-shell
    gnomeExtensions.paperwm
    gnomeExtensions.window-calls-extended
    google-chrome
    gucharmap
    # gcc_multi # ld.bfd conflicts with binutils-wapper's
    haskellPackages.ghcid
    # haskellPackages.hkgr # Hackage release management, but it's broken
    # haskellPackages.lhs2tex # Broke for GHC 9.10
    haskellPackages.hasktags
    haskell-language-server
    hicolor-icon-theme
    libreoffice
    nmap
    # nofib-analyse # see overlay
    # kdePackages.okular
    unstable.paseo-desktop # client for the paseo daemon on chungus
    pavucontrol
    pmutils
    powertop
    python3
    rustup
    spotify
    texlive.combined.scheme-full
    thunderbird
    # virtmanager # Needs virtualisation.libvirtd.enable = true; in configuration.nix and is currently deactivated
    vlc
    w3m
    # Connect to a WiFi network by scanning its QR code with the webcam.
    # The script is Perl and shells out to nmcli (NetworkManager) and zbarcam (zbar).
    (pkgs.writeShellScriptBin "wifiqr" ''
      export PATH=${lib.makeBinPath [ pkgs.networkmanager pkgs.zbar ]}:$PATH
      exec ${pkgs.perl}/bin/perl ${./scripts/wifiqr.sh} "$@"
    '')
    xprop
    zoom-us

    # Haskell/Cabal/Stack stuff
    # haskell-ci # old version, can't get it to work on unstable either
    zlib.dev
    gmp.static
    ncurses
    numactl
  ];

  accounts.email.accounts.private.primary = true;

  gtk = {
    enable = true;
    iconTheme = {
      name = "Papirus";
      package = pkgs.papirus-icon-theme;
    };
    theme = {
      name = "Materia-dark-compact";
      package = pkgs.materia-theme;
    };
    gtk4.theme = config.gtk.theme;
  };

  programs.firefox = {
    enable = true;
    configPath = ".mozilla/firefox"; # keep the pre-XDG profile path
  };

  programs.ssh = {
    # enable = true;
  };

  programs.git.settings.user.email = "sgraf1337@gmail.com";

  programs.zsh.profileExtra = ''
    export PATH="$HOME/.elan/bin:$PATH"
  '';

  programs.zsh.shellAliases = {
    upd = "sudo true && nix flake update --flake /home/sgraf/code/nix/config/ && sudo nixos-rebuild switch --flake /home/sgraf/code/nix/config/ && (git -C /home/sgraf/code/nix/config diff --quiet -- flake.lock || git -C /home/sgraf/code/nix/config commit -m 'flake.lock bump' -- flake.lock) && exec zsh";
  };

  programs.vscode = {
    enable = true;
  };

  xdg = {
    enable = true;
    #dataFile = {
    #  "icons/hicolor/128x128/apps/spotify.png".source = "${pkgs.spotify}/share/spotify/icons/spotify-linux-128.png";
    #  "icons/hicolor/128x128/apps/code.png".source = ./vscode/icon-128.png;
    #};

# It's complete overkill to manage these through Nix
#    configFile."mimeapps.list".force = true; # https://github.com/nix-community/home-manager/issues/1213
#    mimeApps = {
#      enable = true;
#      defaultApplications = {
#        "application/pdf" = [ "org.gnome.Evince.desktop" ];
#      };
#    };
  };

  home.username = "sgraf";
  home.homeDirectory = "/home/sgraf";
  home.file = {
    ".background-image".source = ./wallpapers/haskell.png;
  };

  services.rclone = {
    enable = true;
    # dropbox only allows 3 devices in its free plan, so we are only installing it at home
    mounts.dropbox = { from = "Dropbox:/"; to = "${config.home.homeDirectory}/mnt/Dropbox"; };
  };

  systemd.user.services = {
    # Touchpad gestures, accessed by the smooth gestures gnome extension
    libinput-gestures = graphicalService "libinput gestures" "${pkgs.libinput-gestures}" "libinput-gestures";
  };

  services.gnome-keyring.enable = true;
}
