{
  inputs,
  pkgs,
  lib,
  config,
  nixos-hardware,
  nixos-raspberrypi,
  ...
}: let
  # Tapo: Cameras Control + its pinned pytapo, built against the newer HA
  # from nixpkgs-unstable (tapo_control requires HA >= 2026.9).
  haPkg = pkgs.unstable.home-assistant;
  haPy = haPkg.python3Packages;

  # bgutil PO Token provider server (Rust), for Music Assistant's YouTube
  # Music provider. Not in nixpkgs yet.

  # Current yt-dlp + ejs for Music Assistant: YouTube breaks older yt-dlp
  # versions every few weeks (2026.12.06 + ejs 0.9.0 fix the current n/sig
  # challenge failures); the pinned nixpkgs yt-dlp is 3 releases behind.
  # Injected by prepending their site-packages to the MA service's PYTHONPATH.
  ytdlpNew = pkgs.python313Packages.yt-dlp.overrideAttrs (old: rec {
    version = "2026.12.06";
    src = pkgs.fetchFromGitHub {
      owner = "yt-dlp";
      repo = "yt-dlp";
      tag = version;
      hash = "sha256-JVbE0mhbrygY9w3sKAf7kUawz9flY4UXHF+W1WsZSRw=";
    };
  });
  # Music Assistant: the ytmusic provider hardcodes yt-dlp player_client=web_music,
  # which YouTube answers with UNPLAYABLE for cookie sessions; yt-dlp's default
  # client set works. Patched out with a sed.
  maPackage = (pkgs.music-assistant.override {
    providers = [
      "builtin"
      "chromecast"
      "dlna"
      "fanarttv"
      "filesystem_local"
      "filesystem_smb"
      "hass"
      "hass_players"
      "lrclib"
      "radiobrowser"
      "sendspin"
      "theaudiodb"
      "ytmusic"
    ];
  }).overrideAttrs {
    postInstall = ''
      f=$out/lib/python3.13/site-packages/music_assistant/providers/ytmusic/__init__.py
      # web_music alone gets UNPLAYABLE/403 for cookie sessions; yt-dlp's default
      # client set (tv_samsung & co) works anonymously. the premium check hardcodes
      # fmt 141 (web_music HQ); accept the 128kbps default-client fallback too.
      grep -q 'stream_format\["format_id"\] == "141"' $f
      sed -i 's/return stream_format\["format_id"\] == "141"/return stream_format is not None/' $f
      # fmt 18 (progressive mp4) is the only format YouTube reliably serves while
      # the SABR experiment strips direct audio URLs; fmt18 first, m4a/HQ returns
      # automatically when YouTube relaxes again
      grep -q '"m4a/bestaudio"' $f
      sed -i 's|"m4a/bestaudio"|"best[ext=mp4]/m4a/bestaudio/best"|' $f
      # do not hand the account cookie to yt-dlp: cookie sessions get UNPLAYABLE
      # on web_music and tv_embedded is skipped with cookies. ytmusicapi keeps
      # the cookie for search/library; yt-dlp streams anonymously.
      grep -q '"cookiefile": StringIO(self._netscape_cookie)' $f
      sed -i '/"cookiefile": StringIO(self._netscape_cookie),/d' $f
    '';
  };
  # PO token provider plugin at 2.0.2 (nixpkgs has 1.3.1): 1.3.1-era tokens get
  # 403'd by YouTube's current enforcement; 2.0.x mints current tokens.
  potNew = pkgs.python313Packages.bgutil-ytdlp-pot-provider.overridePythonAttrs (old: rec {
    version = "2.0.2";
    src = pkgs.fetchFromGitHub {
      owner = "Brainicism";
      repo = "bgutil-ytdlp-pot-provider";
      tag = "2.0.2";
      hash = "sha256-rV85jle5R8je7iR8uZaXEdDuQEh2lf/Eoht+9k6bpC4=";
    };
    # 2.0.2 moved README.md to the repo root; hatchling expects it in plugin/
    prePatch = "cp ../README.md .";
  });
  ejsNew = pkgs.python313Packages.yt-dlp-ejs.overridePythonAttrs (old: rec {
    version = "0.9.0";
    src = pkgs.fetchFromGitHub {
      owner = "yt-dlp";
      repo = "ejs";
      tag = version;
      hash = "sha256-FcPmzfDM+mkxAxY4+MsMjgelQdb33z81351pNeBFKaM=";
    };
    pnpmDeps = pkgs.fetchPnpmDeps {
      pname = "yt-dlp-ejs";
      inherit version;
      inherit src;
      pnpm = old.pnpmDeps.pnpm;
      fetcherVersion = 3;
      hash = "sha256-95++ahL7kOLuD79jwYy4Qs7K2Ai8OCqib/0ZzN2c4+c=";
    };
  });

  # Extended OpenAI Conversation: LLM agent with custom base_url support
  # (the core openai_conversation hardcodes api.openai.com). Points at the
  # local caddy proxy → opencode-go for the Assist pipeline.
  extendedOpenaiConversation = pkgs.buildHomeAssistantComponent {
    owner = "jekalmin";
    domain = "extended_openai_conversation";
    version = "2.0.3";
    src = pkgs.fetchFromGitHub {
      owner = "jekalmin";
      repo = "extended_openai_conversation";
      tag = "2.0.3";
      hash = "sha256-jGOL7CmdJzZ/5lW+9aMz5MkiHK8X/9wFYA6tacK1laI=";
    };
    dependencies = [ pkgs.python314Packages.openai ];
    # the pinned nixpkgs has openai 2.x; the component's >=3.10.0 pin is too strict
    ignoreVersionRequirement = ["openai"];
  };

  pytapo = haPy.buildPythonPackage {
    pname = "pytapo";
    version = "3.4.43";
    pyproject = true;
    src = pkgs.fetchFromGitHub {
      owner = "JurajNyiri";
      repo = "pytapo";
      tag = "3.4.43";
      hash = "sha256-wHPds86DJZNklQksxCVEvc4N77xg+uLTOl+AGC1SnQc=";
    };
    build-system = [haPy.setuptools];
    dependencies = with haPy; [
      requests
      urllib3
      pycryptodome
      rtp
      python-kasa
      aiofiles
    ];
    doCheck = false;
  };
  tapoControl = pkgs.unstable.buildHomeAssistantComponent {
    owner = "JurajNyiri";
    domain = "tapo_control";
    version = "7.3.13";
    src = pkgs.fetchFromGitHub {
      owner = "JurajNyiri";
      repo = "HomeAssistant-Tapo-Control";
      tag = "7.3.13";
      hash = "sha256-tW82aQHuUYwdNVcZimwrnDOHKUod0FbnPZtbAGo/rPU=";
    };
    dependencies = [pytapo haPy.python-kasa];
    # ignoreVersionRequirement = ["pytapo"];  # only if the ==3.4.43 pin check fights us
  };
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
    # Pumpkin module: nixpkgs ≥ 26.11 ships it natively (the explicit import of
    # the nixpkgs-unstable copy conflicted after the 2026-12 pin bump)
    inputs.sops-nix.nixosModules.sops
    # inputs.hermes-agent.nixosModules.default
  ];

  networking.hostName = "iroh";

  # dix >= 3.0 for nh's remote diffing during deploys
  environment.systemPackages = [
    pkgs.unstable.dix
    pkgs.unstable.opencode
    pkgs.unstable.zellij # keeps remote coding sessions alive across phone sleep
  ];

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
    "d /mnt/at-1/grafana 0750 grafana grafana -"
    "d /mnt/at-1/life-assistant 0700 lifeassistant lifeassistant -"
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

  # ── Life Assistant backup receiver ──
  # Private WebDAV endpoint for the Android app's encrypted data-lake backups.
  # Tailnet-only on :8443 (never funneled); separate from Silverbullet and
  # everything else. App encrypts files client-side before upload.
  users.users.lifeassistant = {
    isSystemUser = true;
    group = "lifeassistant";
    home = "/mnt/at-1/life-assistant";
  };
  users.groups.lifeassistant = {};
  systemd.services.life-assistant-backup = {
    description = "Life Assistant encrypted backup WebDAV receiver";
    wantedBy = ["multi-user.target"];
    after = ["mnt-at\\x2d1.mount" "network-online.target"];
    requires = ["mnt-at\\x2d1.mount"];
    wants = ["network-online.target"];
    serviceConfig = {
      EnvironmentFile = config.sops.secrets."life-assistant-backup-env".path;
      User = "lifeassistant";
      Group = "lifeassistant";
      ExecStart = "${pkgs.rclone}/bin/rclone serve webdav /mnt/at-1/life-assistant --addr 127.0.0.1:8099 --user lifeassistant --pass=\${LIFE_ASSISTANT_BACKUP_PASSWORD}";
      Restart = "on-failure";
      RestartSec = 3;
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      ReadWritePaths = ["/mnt/at-1/life-assistant"];
    };
  };
  systemd.services.life-assistant-backup-serve = {
    description = "Expose Life Assistant backup receiver on the tailnet (8443 only)";
    after = ["tailscaled.service" "life-assistant-backup.service"];
    wants = ["tailscaled.service"];
    requires = ["life-assistant-backup.service"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.unstable.tailscale}/bin/tailscale serve --bg --https=8443 http://127.0.0.1:8099";
    };
  };

  # ── sops secrets ──
  sops = {
    secrets."tapo-cloud" = {
      # TP-Link cloud email + password for tapo_control (dotenv format)
      format = "dotenv";
      sopsFile = ../secrets/tapo.env;
    };
    secrets."life-assistant-backup-env" = {
      # Basic-auth password for the WebDAV receiver; dotenv format.
      format = "dotenv";
      sopsFile = ../secrets/life-assistant.env;
    };
  };

  # ── Home Assistant ──
  # State lives on the NVMe; configuration.yaml is HA-managed (cfg.config stays
  # null) so plugins/UI edits in /mnt/at-1/hass work without rebuilds.
  # `stream` is needed to turn the cameras' RTSP into HLS live view.
  services.home-assistant = {
    enable = true;
    # tapo_control requires HA >= 2026.9; nixpkgs-unstable has 2026.11
    package = haPkg.overrideAttrs (oldAttrs: {doInstallCheck = false;});
    configDir = "/mnt/at-1/hass";
    # `stream` turns the cameras' RTSP into HLS live view. go2rtc is NOT used:
    # its ffmpeg-based producers fail in the NixOS service context, and every
    # still-image poll re-triggering them destabilised HA's own HLS streams.
    extraComponents = [
      "stream"
      # HA 2026.11 default_config hard-requires the go2rtc component; it must
      # be importable even though the external go2rtc server is disabled
      "go2rtc"
      # tapo_control dependencies
      "onvif"
      "media_source"
      "whisper"
      "piper"
      "wyoming"
      "assist_pipeline"
      "conversation"
      "esphome" # Home Assistant Voice PE device
      "met" # Met.no weather (needs the core location set)
      # LLM conversation agent (opencode-go via local caddy proxy)
      "openai_conversation"
      # dependencies of extended_openai_conversation
      "rest"
      "scrape"
      "energy"
      # Music Assistant integration (connects to the local MA server)
      "music_assistant"
    ];    # runtime deps of default_config's dhcp/ssdp/usb sub-components, which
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
      tapoControl
      extendedOpenaiConversation
    ];
  };

  systemd.services.home-assistant = {
    after = ["mnt-at\\x2d1.mount"];
    requires = ["mnt-at\\x2d1.mount"];
  };

  # ── go2rtc: NOT used for streaming. Its ffmpeg exec producers fail with
  # EPERM in the NixOS service context, which repeatedly killed the healthy
  # HLS streams whenever a still image was polled. Disabled; HA's built-in
  # stream component (HLS, direct RTSP) serves live video instead.
  # services.go2rtc.enable = false;

  # Bluetooth for Home Assistant: used for onboarding Improv-capable devices
  # (e.g. Home Assistant Voice PE) and BLE device tracking
  hardware.bluetooth.enable = true;

  # custom sentences for the built-in intents (extra German phrasings that
  # STT often produces); loaded from the HA config dir
  systemd.services.home-assistant.preStart = lib.mkAfter ''
    mkdir -p /mnt/at-1/hass/custom_sentences/de
    cp -f ${../modules/hass-custom/custom_sentences/de/mehr-phrasen.yaml} /mnt/at-1/hass/custom_sentences/de/mehr-phrasen.yaml
  '';

  # ── Monitoring: Prometheus + Grafana ──
  # Scrapes node_exporter on all cluster hosts; TSDB and Grafana state live on
  # the NVMe. Dashboards are provisioned from ./grafana-dashboards.
  sops = {
    secrets."grafana-admin" = {
      # dotenv: GRAFANA_ADMIN_PASSWORD=...
      format = "dotenv";
      sopsFile = ../secrets/grafana-admin.env;
    };
    secrets."grafana-key" = {
      # raw random string, used via Grafana's $__file{} file-provider
      format = "binary";
      sopsFile = ../secrets/grafana-key.env;
      owner = "grafana";
    };
  };
  services.prometheus = {
    enable = true;
    port = 9090;
    retentionTime = "90d";
    extraFlags = ["--storage.tsdb.retention.size=20GB"];
    globalConfig.scrape_interval = "15s";
    scrapeConfigs = [
      {
        job_name = "node";
        static_configs = [
          {
            targets = [
              "localhost:9100" # iroh
              "jinora.fritz.box:9100"
              "opal.fritz.box:9100"
              "toph.fritz.box:9002" # toph runs its own exporter/port
            ];
          }
        ];
      }
    ];
  };
  systemd.services.prometheus = {
    after = ["mnt-at\\x2d1.mount"];
    requires = ["mnt-at\\x2d1.mount"];
  };

  services.grafana = {
    enable = true;
    dataDir = "/mnt/at-1/grafana";
    settings = {
      server = {
        http_addr = "0.0.0.0";
        # 3000 is taken by silverbullet (tailscale serve target)
        http_port = 3001;
        domain = "iroh.fritz.box";
      };
      security.admin_user = "chuu";
      # file-providers: values resolved by Grafana at runtime from sops secrets
      security.secret_key = "$__file{/run/secrets/grafana-key}";
      "auth.anonymous".enabled = false;
      analytics.reporting_enabled = false;
    };
    provision = {
      datasources.settings.datasources = [
        {
          name = "prometheus";
          type = "prometheus";
          uid = "prometheus";
          access = "proxy";
          url = "http://127.0.0.1:9090";
          isDefault = true;
        }
      ];
      dashboards.settings.providers = [
        {
          name = "default";
          type = "file";
          options.path = "${../modules/grafana-dashboards}";
        }
      ];
    };
  };
  systemd.services.grafana = {
    after = ["mnt-at\\x2d1.mount"];
    requires = ["mnt-at\\x2d1.mount"];
    # GF_SECURITY_ADMIN_PASSWORD, set on first start (fresh data dir)
    serviceConfig.EnvironmentFile = config.sops.secrets."grafana-admin".path;
  };

  # ── Wyoming servers for the voice assistant ──
  # Local STT (faster-whisper, German) and TTS (piper, German voice).
  # Home Assistant connects to these via its whisper/piper integrations.
  services.wyoming.faster-whisper.servers."whisper" = {
    enable = true;
    uri = "tcp://127.0.0.1:10300";
    model = "base-int8";
    language = "de";
    device = "cpu";
    beamSize = 5;
  };
  services.wyoming.piper.servers."piper" = {
    enable = true;
    uri = "tcp://127.0.0.1:10200";
    voice = "de_DE-eva_k-x_low";
  };
  # downloaded voice files must stay readable by future DynamicUser instances;
  # also accept the hyphenated voice spelling some clients send
  systemd.services.wyoming-piper-piper.serviceConfig.UMask = lib.mkForce "0022";
  systemd.services.wyoming-piper-piper.preStart = ''
    ln -sf /var/lib/wyoming/piper/de_DE-thorsten-medium.onnx /var/lib/private/wyoming/piper/de-DE-thorsten-medium.onnx
    ln -sf /var/lib/wyoming/piper/de_DE-thorsten-medium.onnx.json /var/lib/private/wyoming/piper/de-DE-thorsten-medium.onnx.json
  '';

  # ── Music Assistant: single cluster instance (moved from opal, data migrated
  # from /var/lib/music-assistant on opal to preserve the YouTube Music login).
  services.music-assistant = {
    enable = true;
    # the web_music client pin is patched out of maPackage
    package = maPackage;
  };
  systemd.services.music-assistant = {
    # deno on PATH: yt-dlp runs its JS challenge solver through it (without it
    # YouTube extraction fails with "The page needs to be reloaded")
    path = [pkgs.deno];
    # current yt-dlp + ejs, taking precedence over the versions baked into the
    # music-assistant python environment
    # current yt-dlp + ejs PREPENDED to the module-generated PYTHONPATH
    # (mkForce alone would drop the music-assistant env paths)
    environment.PYTHONPATH = lib.mkForce "${ytdlpNew}/${ytdlpNew.pythonModule.sitePackages}:${ejsNew}/${ejsNew.pythonModule.sitePackages}:${
        builtins.concatStringsSep ":" (builtins.filter
          # bgutil plugin out of yt-dlp's path: it only mints PO tokens for
          # web-family clients and preempts yt-dlp's builtin webpo provider,
          # which handles the default (tv) clients — without it URLs carry a
          # pot token and stream fine
          (p: !lib.hasInfix "bgutil-ytdlp-pot-provider" p)
          (lib.splitString ":" (pkgs.music-assistant.override {
            providers = [
              "builtin"
              "chromecast"
              "dlna"
              "fanarttv"
              "filesystem_local"
              "filesystem_smb"
              "hass"
              "hass_players"
              "lrclib"
              "radiobrowser"
              "sendspin"
              "theaudiodb"
              "ytmusic"
            ];
          }).pythonPath))
      }";
  };

  # PO Token generator server: YouTube requires "proof of origin" tokens for
  # streaming; Music Assistant's YouTube Music provider fetches them from this
  # local HTTP server (http://127.0.0.1:4416). Official docker image (arm64).
  virtualisation.docker.enable = true;
  virtualisation.oci-containers.backend = "docker";
  virtualisation.oci-containers.containers.bgutil-pot = {
    # matches the pot plugin version injected into music-assistant's PYTHONPATH
    image = "brainicism/bgutil-ytdlp-pot-provider:latest";
    ports = ["127.0.0.1:4416:4416"];
    autoStart = true;
  };

  # OpenAI-compatible reverse proxy to opencode-go (LLM agent for Assist).
  # Injects the x-opencode-session header the Go endpoint requires; HA's
  # openai_conversation points at http://127.0.0.1:8080/v1.
  services.caddy = {
    enable = true;
    virtualHosts."http://127.0.0.1:8080".extraConfig = ''
      rewrite * /zen/go{uri}
      reverse_proxy https://opencode.ai {
        header_up Host opencode.ai
        header_up x-opencode-session ha-voice-iroh-stable-session-01
      }
    '';
  };

  # 32G swapfile already on the NVMe (was enabled manually before)
  swapDevices = [{
    device = "/mnt/at-1/swapfile";
  }];
}
