{
  pkgs,
  settings,
  ...
}:
{
  # Shared by the GPU engines: every engine runs as this account.
  users.groups.llm = { };

  users.users = {
    ${settings.userName} = {
      isNormalUser = true;
      extraGroups = [
        "docker"
        "networkmanager"
        "pcap"
        "render"
        "samba"
        "systemd-journal"
        "video"
        "wheel"
        "wireshark"
      ];
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID7HEYiuWVQP3BcNDibe5cwVuL081u1Noos4OAuyWVBb FrameworkPC SSH"
        # Deploy key used by Forgejo CI to publish to /srv/coverage and /srv/docs.
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIMBBk8Y/FcUNsIemBzYJb7TiBMYpnT1ik/H9+obvnxR forgejo-localmachine"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBFEGMEyxt+XLGaGyOEOuoQASqSanVB7CjZPQA/+2Knd azuread\wojciecholech@wolechVIOGVEH"
      ];
    };

    jellyfin = {
      isNormalUser = false;
      group = "users";
      extraGroups = [
        "render"
        "video"
      ];
    };

    # Shared by the GPU engines and the rootless Docker daemon. The uid is pinned: the unit names
    # /run/user/<uid>/docker.sock and user@<uid>.service.
    llm = {
      group = "llm";
      isSystemUser = true;
      uid = 978;
      home = "/var/lib/llm";
      createHome = true;
      # Rootless Docker starts with the user manager, not with a login session.
      linger = true;
      subUidRanges = [
        {
          startUid = 200000;
          count = 65536;
        }
      ];
      subGidRanges = [
        {
          startGid = 200000;
          count = 65536;
        }
      ];
    };

    # A user manager needs a subordinate id range, or the rootless Docker unit fails and takes
    # the activation down with it.
    forgejo.autoSubUidGidRange = true;
  };

  # Primary shell; `programs.fish.enable` puts it in /etc/shells.
  users.defaultUserShell = pkgs.fish;

  security.sudo.execWheelOnly = true;

  security.pam.loginLimits = [
    {
      domain = "*";
      item = "memlock";
      value = "infinity";
    }
    {
      domain = "*";
      item = "nofile";
      value = "1048576";
    }
  ];
}
