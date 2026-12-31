{ settings, ... }:
let
  caDir = "/var/lib/caddy/.local/share/caddy/pki/authorities/local";
in
{
  security.pki.certificateFiles = [ ./pi-roam/caddy-local-root.crt ];

  services.caddy.virtualHosts."${settings.frameworkDomain}" = {
    serverAliases = [ settings.lanIp ];
    listenAddresses = [ "${settings.lanIp}:443" ];
    extraConfig = ''
      tls internal
      handle /caddy-root.crt {
        root * ${caDir}
        rewrite /caddy-root.crt /root.crt
        file_server
      }
      @lanIp host ${settings.lanIp}
      handle @lanIp {
        redir https://${settings.frameworkDomain}{uri} permanent
      }
      handle {
        reverse_proxy 127.0.0.1:${toString settings.piRoamPort}
      }
    '';
  };
}
