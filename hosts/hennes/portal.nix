# Portal: Homer start page for dmb, served by nginx (which will also take
# path-based routing later: /hermes, /paperless, /nextcloud ...).
{
  pkgs,
  ...
}: let
  homerConfig = pkgs.writeText "config.yml" ''
    title: "Hennes"
    subtitle: "Familien-Server"
    header: true
    footer: false
    columns: "3"
    theme: default
    mode: "dark"
    colors:
      light:
        background: "#f7f7f8"
        card-background: "#ffffff"
      dark:
        background: "#16161a"
        card-background: "#232328"
    services:
      - name: "Familie"
        items:
          - name: "Papierkram"
            subtitle: "Dokumente scannen und suchen"
            url: "https://hennes.tail241b81.ts.net/paperless"
          - name: "Hermes"
            subtitle: "Mit dem Server chatten"
            url: "https://hennes.tail241b81.ts.net:8443"
          - name: "Wolke"
            subtitle: "Dateien und Fotos"
            url: "https://hennes.tail241b81.ts.net:10000"
  '';
in {
  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    recommendedGzipSettings = true;
    recommendedTlsSettings = true;

    # the public funnel entry: pocket-id at /, paperless at /paperless
    virtualHosts."funnel" = {
      listen = [{addr = "127.0.0.1"; port = 8082;}];
      locations."/" = {
        proxyPass = "http://127.0.0.1:1411";
        proxyWebsockets = true;
      };
      locations."/paperless" = {
        proxyPass = "http://127.0.0.1:28981";
        proxyWebsockets = true;
      };
    };

    virtualHosts.portal = {
      listen = [{addr = "0.0.0.0"; port = 8080;}];
      root = pkgs.runCommand "hennes-portal" {} ''
        mkdir -p $out
        cp -r ${pkgs.homer}/* $out/
        chmod -R u+w $out
        cp ${homerConfig} $out/assets/config.yml
      '';
    };
  };
}
