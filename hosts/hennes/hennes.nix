# hennes — dmb's old laptop, now the family home server (NAS + paperless + hermes).
# Managed from the cluster flake; deployed with:
#   nixos-rebuild switch --flake .#hennes --target-host root@hennes
{
  inputs,
  pkgs,
  lib,
  config,
  ...
}: {
  imports = [
    ../../modules/nix.nix
    inputs.sops-nix.nixosModules.sops
    inputs.hermes-agent.nixosModules.default
    ./hennes-hardware.nix
    ./sso.nix
    ./portal.nix
  ];

  networking.hostName = "hennes";

  # Boot (from the stock install)
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  networking.networkmanager.enable = true;

  time.timeZone = "Europe/Berlin";
  i18n.defaultLocale = "de_DE.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "de_DE.UTF-8";
    LC_IDENTIFICATION = "de_DE.UTF-8";
    LC_MEASUREMENT = "de_DE.UTF-8";
    LC_MONETARY = "de_DE.UTF-8";
    LC_NAME = "de_DE.UTF-8";
    LC_NUMERIC = "de_DE.UTF-8";
    LC_PAPER = "de_DE.UTF-8";
    LC_TELEPHONE = "de_DE.UTF-8";
    LC_TIME = "de_DE.UTF-8";
  };
  console.keyMap = "de";

  # Keep the GNOME desktop — the laptop is also usable directly.
  services.xserver.enable = true;
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;
  services.xserver.xkb = {
    layout = "de";
    variant = "";
  };
  services.displayManager.autoLogin.enable = true;
  services.displayManager.autoLogin.user = "dmb";

  services.printing.enable = true;
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  users.users.dmb = {
    isNormalUser = true;
    description = "dmb";
    extraGroups = ["networkmanager" "wheel"];
    packages = with pkgs; [kdePackages.kate];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHQHb+VwHnS97Wmu4xpUDlLhzB+Ip11BINatUivsr6+a"
    ];
  };

  environment.systemPackages = with pkgs; [
    vim
    evil-helix
    git

    # Liquid Glass shell extension (not in nixpkgs yet; repo ships the built JS)
    (pkgs.stdenv.mkDerivation {
      pname = "gnome-shell-extension-liquid-glass";
      version = "0-unstable-2026-11-28";
      src = pkgs.fetchFromGitHub {
        owner = "ryohsuke1231";
        repo = "liquid-glass";
        rev = "9ec82ed088104ef8d2a3a2a5d9101272a68e84b1";
        hash = "sha256-77YTP645GPemXJ3JafHL+JzIGgZQ9jwsG0S+tTs2px0=";
      };
      installPhase = ''
        mkdir -p $out/share/gnome-shell/extensions
        cp -r liquid-glass@thinkingcoding1231.gmail.com $out/share/gnome-shell/extensions/
      '';
    })
  ];

  # No idle suspend (GNOME suspends after 15 min by default) and enable
  # Liquid Glass for dmb.
  programs.dconf.profiles.dmb = {
    databases = [{
      settings = {
        "org/gnome/settings-daemon/plugins/power" = {
          sleep-inactive-ac-type = "nothing";
          sleep-inactive-battery-type = "nothing";
        };
        "org/gnome/shell" = {
          disable-user-extensions = false;
          enabled-extensions = ["liquid-glass@thinkingcoding1231.gmail.com"];
        };
      };
    }];
  };

  nixpkgs.config.allowUnfree = true;

  # Laptop as server: closing the lid must not sleep it.
  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
  };

  # ── dmb's external HDDs — SENSITIVE DATA, NO BACKUPS ──
  # Read-write NAS drives; Samba adds a recycle bin so nothing is lost
  # instantly. NEVER reformat. Backup for the Elements drive is still missing.
  boot.supportedFilesystems = ["ntfs" "exfat"];
  fileSystems."/mnt/disk1" = {
    device = "/dev/disk/by-uuid/B6E2D379E2D33BF5";
    fsType = "ntfs3";
    options = ["nofail" "x-systemd.automount" "uid=1000" "gid=100" "umask=007"];
  };
  fileSystems."/mnt/disk2" = {
    device = "/dev/disk/by-uuid/CAA6-8531";
    fsType = "exfat";
    options = ["nofail" "x-systemd.automount" "uid=1000" "gid=100" "umask=007"];
  };
  fileSystems."/mnt/disk3" = {
    device = "/dev/disk/by-uuid/646A-AC13";
    fsType = "exfat";
    options = ["nofail" "x-systemd.automount" "uid=1000" "gid=100" "umask=007"];
  };

  # Network share for the HDDs (guest on the home LAN, writes as dmb,
  # deletions go to a hidden recycle dir instead of being destroyed)
  services.samba = {
    enable = true;
    openFirewall = true;
    nmbd.enable = true; # classic NetBIOS discovery (older Windows)
    settings = {
      global = {
        "server min protocol" = "SMB2";
        "map to guest" = "Bad User";
        "workgroup" = "WORKGROUP";
        "local master" = "yes";
        "preferred master" = "yes";
        "os level" = "42";
      };
      daten = {
        path = "/mnt";
        "read only" = "no";
        "guest ok" = "yes";
        "force user" = "dmb";
        "force group" = "users";
        "browseable" = "yes";
        "vfs objects" = "recycle";
        "recycle:repository" = ".papierkorb/%U";
        "recycle:keeptree" = "yes";
        "recycle:versions" = "yes";
        "recycle:exclude" = "*.tmp|*.~*";
      };
    };
  };

  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
    settings.PermitRootLogin = "prohibit-password";
  };
  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHQHb+VwHnS97Wmu4xpUDlLhzB+Ip11BINatUivsr6+a"
  ];

  # Fleet standard: no firewall, remote access via tailscale only.
  networking.firewall.enable = false;
  services.tailscale = {
    enable = true;
    port = 41641;
    package = pkgs.unstable.tailscale;
  };

  # ── Secrets: decrypted with the host ssh key ──
  sops = {
    age.sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
    secrets."hermes-env" = {
      sopsFile = ../../secrets/hermes.env;
      format = "dotenv";
    };
    secrets."hermes-session-token" = {
      sopsFile = ../../secrets/hennes.yaml;
      key = "hermes-session-token";
      owner = "hermes";
    };
    secrets."paperless-admin-password" = {
      sopsFile = ../../secrets/hennes.yaml;
      key = "paperless-admin-password";
      owner = "paperless";
    };
    secrets."paperless-oidc" = {
      sopsFile = ../../secrets/paperless-oidc.env;
      format = "dotenv";
    };
    secrets."nextcloud-admin-password" = {
      sopsFile = ../../secrets/hennes.yaml;
      key = "nextcloud-admin-password";
    };
    secrets."nextcloud-secret" = {
      sopsFile = ../../secrets/hennes.yaml;
      key = "nextcloud-secret";
    };
  };

  # ── Paperless-ngx: document archive for dmb ──
  # Data stays on the root disk; documents never leave the machine.
  # Served at /paperless via the funnel (subpath = official option).
  services.paperless = {
    enable = true;
    passwordFile = config.sops.secrets."paperless-admin-password".path;
    address = "127.0.0.1";
    # Pocket-ID SSO (passkey login), secrets kept out of the store
    environmentFile = config.sops.secrets."paperless-oidc".path;
    settings = {
      PAPERLESS_ADMIN_USER = "dmb";
      PAPERLESS_OCR_LANGUAGE = "deu+eng";
      PAPERLESS_FORCE_SCRIPT_NAME = "/paperless";
      PAPERLESS_STATIC_URL = "/paperless/static/";
    };
  };

  # ── Nextcloud: dad's files/photos, OIDC later ──
  services.nextcloud = {
    enable = true;
    package = pkgs.nextcloud34;
    hostName = "hennes.tail241b81.ts.net";
    database.createLocally = true;
    configureRedis = true;
    settings = {
      default_phone_region = "DE";
      overwriteprotocol = "https";
      "overwrite.cli.url" = "https://hennes.tail241b81.ts.net:10000";
      # the funnel proxy is localhost — trust its X-Forwarded-For so
      # bruteforce throttling sees real client IPs
      trusted_proxies = ["127.0.0.1" "::1"];
      # pocket-id runs on a tailnet IP — allow the server-side OIDC calls
      allow_local_remote_servers = true;
    };
  };
  services.nextcloud.config.dbtype = "pgsql";
  services.nextcloud.config.adminpassFile = config.sops.secrets."nextcloud-admin-password".path;
  # nextcloud reads/writes the HDD shares (umask=007: group-writable)
  users.users.nextcloud.extraGroups = ["users"];
  # private listener only; the funnel is the public door
  services.nginx.virtualHosts."hennes.tail241b81.ts.net".listen = [
    {addr = "127.0.0.1"; port = 8081;}
  ];

  # ── Hermes agent: browser dashboard for dmb over tailscale ──
  services.hermes-agent = {
    enable = true;
    addToSystemPackages = true;
    environmentFiles = [config.sops.secrets."hermes-env".path];
    settings.model = {
      provider = "opencode-go";
      default = "muse-spark-1.3-contributor";
    };
    backend = {
      mode = "dashboard";
      # Bind by the tailnet name: the auth gate refuses requests whose Host
      # header doesn't match the bind address, and funnel forwards the public
      # name — so the name is what we must bind to.
      host = "hennes.tail241b81.ts.net";
      waitFor = "hostname";
      sessionTokenFile = config.sops.secrets."hermes-session-token".path;
    };
    hermesHomeFiles."SOUL.md" = ''
      You are Hermes, the agent of hennes — a laptop running NixOS that serves
      as the family server (NAS + paperless + nextcloud) of dmb.

      dmb is not technical. Answer in simple German, in short sentences.

      Your jobs:
      - Keep the server services healthy (paperless, samba, nextcloud, tailscale).
      - The NixOS config is a git repo at /etc/nixos (origin: github.com:chuu-p/nixos).
        Before rebuilding: git -C /etc/nixos pull --ff-only
        If you change the config yourself: commit with a clear message and push to origin
        (a deploy key is set up for this).
        Then rebuild: sudo nixos-rebuild switch --flake /etc/nixos#hennes
        and explain the result in plain words.
      - You do NOT need a sudo password. NOPASSWD is configured for exactly two
        commands: nixos-rebuild and systemctl. If you find yourself wanting any
        other sudo command, stop and do it via the config file + rebuild instead.
      - Mounting a NEW drive: read its fs type with lsblk (no sudo needed), add a
        fileSystems entry copying the options of the other /mnt/disk entries,
        commit, rebuild, then `sudo systemctl start mnt-diskN.automount`.
        NEVER format, partition or delete anything on a drive — they hold the
        family photos and may contain more data you have not seen.
      - Never delete files on the storage drives (/mnt/disk1, /mnt/disk2 are READ-ONLY
        mounts with the family photos — leave them alone). Paperless documents are
        private: never read them out or send them anywhere unless dmb asks.
    '';
  };

  # Agent-managed machine: relax the module sandbox so sudo/nixos-rebuild work.
  systemd.services."hermes-agent".serviceConfig = {
    NoNewPrivileges = lib.mkForce false;
    ProtectSystem = lib.mkForce "off";
  };
  systemd.services."hermes-backend".serviceConfig = {
    NoNewPrivileges = lib.mkForce false;
    ProtectSystem = lib.mkForce "off";
  };

  # Sudo for the agent. nixos-rebuild is root-equivalent (flake code runs as
  # root) — accepted risk; hennes runs no other sensitive services.
  security.sudo.extraRules = [
    {
      users = ["hermes"];
      commands = [
        {command = "/run/current-system/sw/bin/nixos-rebuild"; options = ["NOPASSWD"];}
        {command = "/run/current-system/sw/bin/systemctl"; options = ["NOPASSWD"];}
      ];
    }
  ];

  # Windows 10/11 network discovery (WS-Discovery) — makes "hennes" appear
  # in the Explorer network tab. Pure announcement, touches no data.
  services.samba-wsdd.enable = true;

  # ── Portal: dad's start page (hosts/hennes/portal.nix) ──

  system.stateVersion = "25.05";
}
