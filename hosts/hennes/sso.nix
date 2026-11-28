# Pocket-ID: passkey-first OIDC provider — dad signs in to everything with
# his iPhone passkey. Exposed via tailscale serve, which gives a valid TLS
# cert for the tailnet name (passkeys require HTTPS).
{ config, pkgs, lib, ... }: {
  users.users.pocket-id = {
    isSystemUser = true;
    group = "pocket-id";
  };
  users.groups.pocket-id = {};

  sops.secrets."pocket-id-env" = {
    sopsFile = ../../secrets/pocket-id.env;
    format = "dotenv";
  };

  systemd.services.pocket-id = {
    description = "Pocket-ID passkey OIDC provider";
    wantedBy = ["multi-user.target"];
    after = ["network-online.target"];
    environment = {
      APP_URL = "https://hennes.tail241b81.ts.net";
      HOST = "127.0.0.1";
      PORT = "1411";
      TRUST_PROXY = "true";
    };
    serviceConfig = {
      User = "pocket-id";
      Group = "pocket-id";
      StateDirectory = "pocket-id";
      WorkingDirectory = "/var/lib/pocket-id";
      EnvironmentFile = config.sops.secrets."pocket-id-env".path;
      ExecStart = "${pkgs.pocket-id}/bin/pocket-id";
      Restart = "on-failure";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      PrivateTmp = true;
    };
  };

  systemd.services.pocket-id-tailscale-serve = {
    description = "Public funnel: nginx paths on 443, hermes 8443, nextcloud 10000";
    wantedBy = ["multi-user.target"];
    after = ["pocket-id.service" "hermes-backend.service" "paperless-web.service" "nextcloud-setup.service" "nginx.service" "tailscaled.service"];
    wants = ["pocket-id.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # funnel ports are fixed: 443, 8443, 10000
      ExecStart = pkgs.writeShellScript "public-funnel" ''
        ${pkgs.tailscale}/bin/tailscale serve reset
        ${pkgs.tailscale}/bin/tailscale funnel --bg http://127.0.0.1:8082
        ${pkgs.tailscale}/bin/tailscale funnel --bg --https=8443 http://100.86.206.111:9119
        ${pkgs.tailscale}/bin/tailscale funnel --bg --https=10000 http://127.0.0.1:8081
      '';
    };
  };
}
