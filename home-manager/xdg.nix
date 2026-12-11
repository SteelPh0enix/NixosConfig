_: {
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "x-scheme-handler/http" = "firefox.desktop";
      "x-scheme-handler/https" = "firefox.desktop";
      "text/html" = "firefox.desktop";
      "inode/directory" = "dev.noctalia.luciole.desktop";
      "application/pdf" = "org.gnome.Evince.desktop";
      "text/plain" = "nvim.desktop";
      # Wildcard keys (`image/*`) are ignored for DEFAULTS by both xdg-mime and glib, and the
      # fallback is then the first claimant in the profile's mimeinfo.cache. Spell out the types.
      "image/png" = "imv.desktop";
      "image/jpeg" = "imv.desktop";
      "image/gif" = "imv.desktop";
      "image/webp" = "imv.desktop";
      "image/bmp" = "imv.desktop";
      "image/svg+xml" = "imv.desktop";
      "video/mp4" = "mpv.desktop";
      "video/x-matroska" = "mpv.desktop";
      "video/webm" = "mpv.desktop";
      "audio/mpeg" = "io.github.quodlibet.QuodLibet.desktop";
      "audio/flac" = "io.github.quodlibet.QuodLibet.desktop";
      "audio/ogg" = "io.github.quodlibet.QuodLibet.desktop";
      "application/zip" = "dev.noctalia.luciole.desktop";
      "application/x-7z-compressed" = "dev.noctalia.luciole.desktop";
      "application/x-tar" = "dev.noctalia.luciole.desktop";
      "application/gzip" = "dev.noctalia.luciole.desktop";
      "x-scheme-handler/flashpoint" = "flashpoint.desktop";
    };
  };

  # Without a Terminal Execution spec, Terminal=true desktop files quietly do nothing.
  xdg.terminal-exec = {
    enable = true;
    settings.default = [ "org.wezfurlong.wezterm.desktop" ];
  };

  # Real XDG directories for Noctalia's screenshots and wallpapers; user-dirs.conf is written with
  # enabled = false, so xdg-user-dirs-update never rewrites them.
  xdg.userDirs = {
    enable = true;
    createDirectories = true;
    setSessionVariables = false;
  };
}
