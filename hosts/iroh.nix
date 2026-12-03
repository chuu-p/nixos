{
  inputs,
  pkgs,
  lib,
  config,
  nixos-hardware,
  nixos-raspberrypi,
  ...
}: let
  # HACS (plugin manager), packaged from the official release zip.
  hacs = pkgs.buildHomeAssistantComponent {
    owner = "hacs";
    domain = "hacs";
    version = "2.0.5";
    src = pkgs.fetchzip {
      url = "https://github.com/hacs/integration/releases/download/2.0.5/hacs.zip";
      stripRoot = false;
      hash = "sha256-iMomioxH7Iydy+bzJDbZxt6BX31UkCvqhXrxYFQV8Gw=";
    };
    dependencies = [pkgs.home-assistant.python3Packages.aiogithubapi];
    # HACS bundles its dashboard frontend with stray Vite manifest.json files;
    # delete them so the NixOS module doesn't symlink those dirs as bogus
    # custom components at service start.
    postInstall = ''
      find $out/custom_components/hacs/hacs_frontend -name manifest.json -delete
    '';
  };
in {
  imports = [
    nixos-raspberrypi.lib.inject-overlays
    nixos-raspberrypi.nixosModules.trusted-nix-caches
    ./common/base.nix
    nixos-hardware.nixosModules.raspberry-pi-5
    # Pumpkin module (Rust Minecraft server) — not in the locked nixpkgs yet
    "${inputs.nixpkgs-unstable}/nixos/modules/services/games/pumpkin.nix"
    # inputs.sops-nix.nixosModules.sops
    # inputs.hermes-agent.nixosModules.default
  ];

  networking.hostName = "iroh";

  # dix >= 3.0 for nh's remote diffing during deploys
  environment.systemPackages = [pkgs.unstable.dix];

  # Use nixos-raspberrypi vendor kernel (prebuilt on cachix), not nixos-hardware's nixpkgs linux-rpi
  boot.kernelPackages = pkgs.linuxPackages_rpi5;
  # RPi kernels have no tpm-crb; NixOS 26.05 enables initrd TPM2 by default
  boot.initrd.systemd.tpm2.enable = false;

  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false; # Disable password-based SSH login for security
    settings.PermitRootLogin = "prohibit-password"; # Allow root login only with a key
    settings.Banner = toString (pkgs.writeText "ssh-banner" ''
      █ █▀█ █▀█ █░█
      █ █▀▄ █▄█ █▀█
      If you look for the light
      you will often
      find it.
    '');
  };


  boot.kernelParams = [
    "consoleblank=60"
    "cgroup_enable=cpuset"
    "cgroup_memory=1"
    "cgroup_enable=memory"
    "swapaccount=1"
  ];

  fileSystems."/boot/firmware" = {
    device = "/dev/disk/by-uuid/2175-794E";
    fsType = "vfat";
    options = ["noatime" "noauto" "x-systemd.automount" "x-systemd.idle-timeout=1min"];
  };

  fileSystems."/" = {
    device = "/dev/disk/by-uuid/44444444-4444-4444-8888-888888888888";
    fsType = "ext4";
    options = ["noatime"];
  };

  # NVMe SSD: pumpkin world data + general bulk storage
  fileSystems."/mnt/at-1" = {
    device = "/dev/disk/by-uuid/04c06918-7370-4f52-a355-6e653c5dc174";
    fsType = "btrfs";
    options = ["nofail"];
  };

  # ── Hermes agent: persistent agent, reachable via Discord DMs ──
  # sops = {
  #   age.sshKeyPaths = ["/home/chuu/.ssh/id_ed25519"];
  #   secrets."hermes-env" = {
  #     sopsFile = ../secrets/hermes.env;
  #     format = "dotenv";
  #   };
  # };

  # services.hermes-agent = {
  #   enable = true;
  #   # State (memory, sessions, skills) lives on the NVMe
  #   stateDir = "/mnt/at-1/hermes";
  #   # OPENCODE_GO_API_KEY, DISCORD_BOT_TOKEN, DISCORD_ALLOWED_USERS
  #   environmentFiles = [config.sops.secrets."hermes-env".path];
  #   settings = {
  #     model = {
  #       provider = "opencode-go";
  #       default = "muse-spark-1.2-contributor";
  #     };
  #     platforms.discord.enabled = true;
  #   };
  #   hermesHomeFiles."SOUL.md" = ''
  #     You are Hermes, the persistent agent of iroh, a Raspberry Pi 5 running NixOS.
  #     You help manage this machine: you may restart services and prepare nixos-rebuild changes.
  #     The NixOS configuration lives in /mnt/at-1/nixos (a git checkout of the cluster repo).
  #     Sudo is allowed for systemctl and nixos-rebuild; check before you restart and never destroy data on the NVMe.
  #   '';
  # };

  # # Agent-managed machine: relax the module's sandbox so sudo/nixos-rebuild work.
  # systemd.services.hermes-agent = {
  #   serviceConfig = {
  #     NoNewPrivileges = lib.mkForce false;
  #     ProtectSystem = lib.mkForce "off";
  #   };
  #   after = ["mnt-at\\x2d1.mount"];
  #   requires = ["mnt-at\\x2d1.mount"];
  # };

  # # Sudo for the agent. nixos-rebuild is root-equivalent (flake code runs as
  # # root) — accepted risk on iroh, which only runs the agent itself.
  # security.sudo.extraRules = [
  #   {
  #     users = ["hermes"];
  #     commands = [
  #       {command = "/run/current-system/sw/bin/nixos-rebuild"; options = ["NOPASSWD"];}
  #       {command = "/run/current-system/sw/bin/systemctl"; options = ["NOPASSWD"];}
  #     ];
  #   }
  # ];

  # # chuu shares HERMES_HOME with the gateway for CLI use over ssh
  # services.hermes-agent.addToSystemPackages = true;
  # users.users.chuu.extraGroups = ["hermes"];

  # ── Pumpkin: small survival server (3 players, no mods) ──
  # Join via Tailscale: iroh:25565 (or 100.85.138.112:25565)
  # Funnel was removed: it mangles Minecraft's raw TCP handshake.
  services.pumpkin = {
    enable = true;
    # Locked nixpkgs predates the package; overlay exposes pkgs.unstable.pumpkin
    package = pkgs.unstable.pumpkin;
    openFirewall = true;
    dataDir = "/mnt/at-1/minecraft";
    settings = {
      default_gamemode = "Survival";
      default_difficulty = "Normal";
      op_permission_level = 4;
      allow_nether = true;
      allow_end = true;
      hardcore = false;
      # Public Funnel: enable whitelist once friend UUIDs are known
      # (white_list = true + whitelist entries, or /whitelist add in-game)
      white_list = false;
      default_level_name = "world";
      networking.java = {
        enabled = true;
        address = "0.0.0.0:25565";
        max_players = 4;
        view_distance = 8;
        simulation_distance = 6;
        motd = "iroh survival — 3 players, no mods";
      };
      networking.bedrock.enabled = false;
      networking.rcon.enabled = false;
    };
  };

  # Module defaults to DynamicUser + ProtectSystem=strict, which cannot write
  # to a custom dataDir on the NVMe. Use a static user and allow that path.
  users.users.pumpkin = {
    isSystemUser = true;
    group = "pumpkin";
  };
  users.groups.pumpkin = {};
  systemd.tmpfiles.rules = [
    "d /mnt/at-1/minecraft 0750 pumpkin pumpkin -"
    "d /mnt/at-1/silverbullet 0750 silverbullet silverbullet -"
  ];
  systemd.services.pumpkin = {
    after = ["mnt-at\\x2d1.mount"];
    requires = ["mnt-at\\x2d1.mount"];
    serviceConfig = {
      DynamicUser = lib.mkForce false;
      User = "pumpkin";
      Group = "pumpkin";
      ReadWritePaths = ["/mnt/at-1/minecraft"];
    };
  };

  # ── Silverbullet: markdown PKM web app ──
  # Public HTTPS via tailscale funnel (https://iroh.tail241b81.ts.net); localhost-only.
  # Basic auth via SB_USER in /etc/silverbullet.env (hand-managed, survives reboots).
  services.silverbullet = {
    enable = true;
    listenAddress = "127.0.0.1";
    spaceDir = "/mnt/at-1/silverbullet";
    envFile = "/etc/silverbullet.env";
  };
  systemd.services.silverbullet-funnel = {
    after = ["tailscaled.service" "silverbullet.service"];
    wants = ["tailscaled.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.unstable.tailscale}/bin/tailscale funnel --bg http://127.0.0.1:3000";
    };
  };

  systemd.services.silverbullet = {
    after = ["mnt-at\\x2d1.mount"];
    requires = ["mnt-at\\x2d1.mount"];
  };

  # ── Home Assistant ──
  # State lives on the NVMe; configuration.yaml is HA-managed (cfg.config stays
  # null) so plugins/UI edits in /mnt/at-1/hass work without rebuilds.
  # `stream` is needed to turn the cameras' RTSP into HLS live view.
  services.home-assistant = {
    enable = true;
    configDir = "/mnt/at-1/hass";
    extraComponents = ["stream" "go2rtc"];
    # runtime deps of default_config's dhcp/ssdp/usb sub-components, which
    # otherwise log ModuleNotFoundError at startup
    extraPackages = python3Packages: [
      python3Packages.aiodhcpwatcher
      python3Packages.aiodiscover
      python3Packages.aiousbwatcher
      python3Packages.async-upnp-client
      python3Packages.ifaddr
      python3Packages.serialx
    ];
    customComponents = [
      hacs
    ];
  };

  systemd.services.home-assistant = {
    after = ["mnt-at\\x2d1.mount" "go2rtc.service"];
    requires = ["mnt-at\\x2d1.mount"];
    # go2rtc must be listening before HA's integration connects at boot
    wants = ["go2rtc.service"];
  };

  # ── go2rtc: restream server Home Assistant expects on localhost:11984.
  # Enables WebRTC live view + snapshot provider for the camera entities;
  # HA registers each camera's stream source into it automatically.
  services.go2rtc = {
    enable = true;
    settings.api.listen = "127.0.0.1:11984";
  };

  # 32G swapfile already on the NVMe (was enabled manually before)
  swapDevices = [{
    device = "/mnt/at-1/swapfile";
  }];
}
