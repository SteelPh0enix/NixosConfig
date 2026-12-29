{ settings, ... }:
{
  home = {
    username = settings.userName;
    homeDirectory = "/home/${settings.userName}";
    stateVersion = "25.11";
  };

  programs.home-manager.enable = true;

  imports = [
    ./shell.nix
    ./packages.nix
    ./fonts.nix
    ./nonfree-fonts.nix
    ./luciole.nix
    ./niri
    ./noctalia.nix
    ./swaybg.nix
    ./nixvim
    ./pi
    ./pi-roam
    ./omp
    ./theming.nix
    ./flashpoint.nix
    ./vesktop.nix
    ./xdg.nix
  ];
}
