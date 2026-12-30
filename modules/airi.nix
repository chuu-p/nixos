{ config, pkgs, inputs, ... }: {
  environment.systemPackages = [
    inputs.airi.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  # OpenCode Go key for the local AIRI proxy. The bridge also uses this as the
  # standard OpenCode Go credential when talking to the proxy.
  sops.secrets."opencode-go-env" = {
    sopsFile = ../secrets/opencode-go.env;
    format = "dotenv";
  };

  # AIRI's OpenAI-compatible provider cannot add OpenCode Go's required
  # session/user-agent headers. Point AIRI at http://127.0.0.1:8787 and let
  # Caddy add them plus the bearer token from sops.
  services.caddy = {
    enable = true;
    virtualHosts."http://127.0.0.1:8787".extraConfig = ''
      reverse_proxy https://opencode.ai {
        header_up Host opencode.ai
        header_up User-Agent "airi-local/0.16"
        header_up x-opencode-session "airi-chuu-g14-stable-01"
        header_up Authorization "Bearer {$OPENCODE_GO_API_KEY}"
      }
    '';
  };

  systemd.services.caddy.serviceConfig.EnvironmentFile =
    config.sops.secrets."opencode-go-env".path;
}
