{ pkgs, ... }:
{
  # Per-user only: environment.systemPackages would put these in root's profile too.
  home.packages = with pkgs; [
    drawio
    dxvk
    element-desktop
    file-roller # archive default; thunar-archive-plugin drives it
    # freecad
    gimp
    hardinfo2
    heroic
    imv # image default (xdg.mimeApps)
    inkscape-with-extensions
    jellyfin-desktop
    keepassxc
    libreoffice
    obsidian
    openscad-lsp
    openscad-unstable
    orca-slicer
    prismlauncher
    protonup-qt
    qbittorrent-enhanced
    quodlibet-xine-full
    solaar
    spotify
    teams-for-linux
    teamspeak6-client
    ungoogled-chromium
    # wineWow64Packages runs 64-bit Windows exes; winePackages is the 32-bit-only build.
    wineWow64Packages.stagingFull
    winetricks
    xournalpp
    zenmap
  ];

  programs.git = {
    enable = true;
    lfs.enable = true;
    package = pkgs.gitFull;
    settings = {
      user = {
        name = "SteelPh0enix";
        email = "wojciech_olech@hotmail.com";
        signingkey = "141DE12C7B2F574B";
      };
      merge.ff = true;
      rerere.enabled = true;
      pull.rebase = true;
      push = {
        autoSetupRemote = true;
        default = "simple";
      };
      commit.gpgsign = true;
      gpg.format = "openpgp";
    };
  };

  programs.lazygit = {
    enable = true;
    settings = {
      gui = {
        language = "en";
      };
      git = {
        parseEmoji = true;
        overrideGpg = true;
      };
    };
  };

  programs.vscode = {
    enable = true;
    # FHS env for the language plugins: nix/dev-tools.nix plus the per-language bits.
    package = pkgs.vscode.fhsWithPackages (
      ps:
      import ../nix/dev-tools.nix ps
      ++ (with ps; [
        clang-tools
        curl
        eslint
        gdb
        git-lfs
        gitFull
        icu
        lldb
        llvmPackages.clang-unwrapped
        lua
        luajit
        nixd
        nixpkgs-review
        nodejs
        npm-check
        openssl.dev
        pkg-config
        ruff
        rustup
        sqlite
        uv-sort
        wget
        yarn
        zlib
      ])
    );
  };

  programs.wezterm = {
    enable = true;
    extraConfig = ''
      local wezterm = require('wezterm')
      local config = wezterm.config_builder()

      -- Noctalia's wezterm template regenerates ~/.config/wezterm/colors/Noctalia.toml (wezterm
      -- auto-loads that dir). Once this line names the scheme, apply.sh skips rewriting this
      -- store-owned file; its final `touch` still logs a harmless warning per palette change.
      config.color_scheme = "Noctalia"
      config.font_size = 11
      config.font = wezterm.font_with_fallback { 'Berkeley Mono', 'Symbols Nerd Font Mono' }
      config.initial_cols = 120
      config.initial_rows = 30
      config.enable_wayland = true
      config.scrollback_lines = 20000
      config.enable_scroll_bar = true

      return config'';
  };

  programs.yt-dlp.enable = true;

  programs.mpv = {
    enable = true;

    package = pkgs.mpv.override {
      mpv-unwrapped = pkgs.mpv-unwrapped.override {
        jackaudioSupport = true;
        ffmpeg = pkgs.ffmpeg-full;
      };
      scripts = with pkgs.mpvScripts; [
        sponsorblock
        thumbnail
        thumbfast
        autosub
        uosc
      ];
      # pipewire's jack.enable is deprecated (sets a global LD_LIBRARY_PATH);
      # wrap mpv with pipewire's libjack instead, the way pw-jack does
      extraMakeWrapperArgs = [
        "--prefix"
        "LD_LIBRARY_PATH"
        ":"
        "${pkgs.pipewire.jack}/lib"
      ];
    };

    config = {
      osc = "no";
      osd-bar = "no";
      border = "no";
      osd-on-seek = "no";
      profile = "high-quality";
      script-opts = "osc-visibility=never";
      ytdl-format = "bestvideo+bestaudio";
      video-sync = "display-resample";
    };

    bindings = {
      "tab" = "script-binding uosc/toggle-ui";
      "n" = "script-binding uosc/next";
      "Shift+n" = "add chapter 1";
      "p" = "script-binding uosc/prev";
      "Shift+p" = "add chapter -1";
      "s" = "script-binding uosc/shuffle";
      "Shift+S" = "script-binding uosc/subtitles";
    };
  };

  programs.eza = {
    enable = true;
    icons = "always";
    git = true;
    # -g list group, -M show mount details. Shell integration maps `ls` onto eza.
    extraOptions = [ "-gM" ];
  };

  programs.gh.enable = true;
  programs.gh.gitCredentialHelper.enable = true;
}
