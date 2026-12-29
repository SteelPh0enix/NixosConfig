{ lib, pkgs, ... }:
{
  imports = [
    ./dev.nix
    ./media.nix
    ./system.nix
  ];

  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  programs.bat.enable = true;

  programs.cpu-energy-meter.enable = true;
  programs.dconf.enable = true;

  # D-Bus thumbnailer for the GTK file-chooser portal and other GTK apps.
  services.tumbler.enable = true;

  programs.direnv.enable = true;

  programs.evince.enable = true;

  programs.firefox.enable = true;

  programs.fish.enable = true;

  # sshfs and the AppImage handler both need the setuid fusermount3.
  programs.fuse.enable = true;

  programs.fzf.fuzzyCompletion = true;
  programs.fzf.keybindings = true;

  programs.gnupg.agent.enable = true;

  programs.java = {
    package = pkgs.javaPackages.compiler.temurin-bin.jdk-25;
    enable = true;
    binfmt = true;
  };

  programs.less.enable = true;
  programs.nix-ld.enable = true;
  programs.npm.enable = true;
  programs.screen.enable = true;
  programs.ssh.startAgent = true;
  programs.tcpdump.enable = true;

  programs.obs-studio = {
    enable = true;
    enableVirtualCamera = true;
    plugins = [
      pkgs.obs-studio-plugins.obs-backgroundremoval
      pkgs.obs-studio-plugins.waveform
      pkgs.obs-studio-plugins.obs-vnc
      pkgs.obs-studio-plugins.obs-vkcapture
      pkgs.obs-studio-plugins.obs-vaapi
      pkgs.obs-studio-plugins.obs-text-pthread
      pkgs.obs-studio-plugins.obs-pipewire-audio-capture
      pkgs.obs-studio-plugins.obs-mute-filter
      pkgs.obs-studio-plugins.obs-markdown
      pkgs.obs-studio-plugins.obs-gstreamer
    ];
  };

  boot.extraModprobeConfig = lib.mkForce ''
    options v4l2loopback devices=1 card_label="OBS Virtual Camera" exclusive_caps=1
  '';

  programs.wireshark = {
    enable = true;
    dumpcap.enable = true;
    usbmon.enable = true;
  };

  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    protontricks.enable = true;
    localNetworkGameTransfers.openFirewall = true;
    extest.enable = true;
    dedicatedServer.openFirewall = true;
    extraPackages = with pkgs; [
      gamescope
      javaPackages.compiler.temurin-bin.jdk-25
    ];
  };

  # No gamescope session; the package is used per process.
  programs.gamescope.enable = true;

  qt.enable = true;

  xdg.portal.xdgOpenUsePortal = true;
}
