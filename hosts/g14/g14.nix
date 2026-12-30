# █▀▀ ▄█ █░█
# █▄█ ░█ ▀▀█
{
  inputs,
  config,
  pkgs,
  callPackage,
  ...
}: {
  imports = [
    ../_shared/vscode.nix
    ../_shared/packages-dev.nix
    ../_shared/packages-base.nix
    ../_shared/packages-media.nix
    ../_shared/packages-desktop.nix
    ../../modules/nix.nix
    ../../modules/nixpkgs.nix
    ../../modules/stylix.nix
    ../../modules/sops.nix
    ../../modules/airi.nix
    ./fingerprint.nix
  ];

    # cachix.pull = [ "chuu-p" ];

  # nix = {
  #   distributedBuilds = true;
  #   buildMachines = [
  #     {
  #       hostName = "jinora";
  #       sshUser = "chuu";
  #       system = "aarch64-linux";
  #       protocol = "ssh-ng";
  #       maxJobs = 1;
  #       speedFactor = 2;
  #       supportedFeatures = ["nixos-test" "benchmark" "big-parallel" "kvm"];
  #       mandatoryFeatures = [];
  #     }
  #     {
  #       hostName = "iroh";
  #       sshUser = "chuu";
  #       system = "aarch64-linux";
  #       protocol = "ssh-ng";
  #       maxJobs = 1;
  #       speedFactor = 2;
  #       supportedFeatures = ["nixos-test" "benchmark" "big-parallel" "kvm"];
  #       mandatoryFeatures = [];
  #     }
  #     {
  #       hostName = "opal";
  #       sshUser = "chuu";
  #       system = "aarch64-linux";
  #       protocol = "ssh-ng";
  #       maxJobs = 1;
  #       speedFactor = 4;
  #       supportedFeatures = ["nixos-test" "benchmark" "big-parallel" "kvm"];
  #       mandatoryFeatures = [];
  #     }
  #     {
  #       hostName = "toph";
  #       sshUser = "chuu";
  #       system = "aarch64-linux";
  #       protocol = "ssh-ng";
  #       maxJobs = 1;
  #       speedFactor = 4;
  #       supportedFeatures = ["nixos-test" "benchmark" "big-parallel" "kvm"];
  #       mandatoryFeatures = [];
  #     }
  #     # {
  #     #   hostName = "nixos-wsl";
  #     #   sshUser = "chuu";
  #     #   systems = ["x86_64-linux" "aarch64-linux"];
  #     #   protocol = "ssh-ng";
  #     #   maxJobs = 6;
  #     #   speedFactor = 10;
  #     #   supportedFeatures = ["nixos-test" "benchmark" "big-parallel" "kvm"];
  #     #   mandatoryFeatures = [];
  #     # }
  #   ];
  # };
  #
  powerManagement.powertop.enable = true;

  environment.variables = {
    GTK_IM_MODULE = "fcitx";
    QT_IM_MODULE = "fcitx";
    XMODIFIERS = "@im=fcitx";
    MOZ_ENABLE_WAYLAND = "1";
    NIXOS_OZONE_WL = "1";
  };

  boot.binfmt.emulatedSystems = ["aarch64-linux"];

  systemd.sleep.settings = {
    Sleep = {
      HibernateDelaySec = "30min";
    };
  };

  users.users = {
    chuu.openssh.authorizedKeys.keys = [
      (builtins.readFile ../../homes/chuu/chuu.pub)
    ];
    root.openssh.authorizedKeys.keys = [
      (builtins.readFile ../../homes/chuu/chuu.pub)
    ];
  };

  # only keep the last five generations (otherwise boot partition can fill up too much)
  documentation.man.cache.enable = false;

  services.postgresql = {
    enable = true;
    ensureDatabases = ["shop"];
    authentication = pkgs.lib.mkOverride 10 ''
      #type database  DBuser  auth-method
      local all       all     trust
      host  all       all     127.0.0.1/32 trust
    '';
  };

  services.postgrest = {
    enable = true;
    settings = {
      db-uri = {
        host = "127.0.0.1";
        dbname = "shop";
        user = "postgres";
      };
      db-anon-role = "postgres";
      db-schema = "public";
      server-port = 3000;
      server-unix-socket = null;
    };
  };

  services.udev.extraRules = ''
    # HyperX Cloud Stinger 2 Wireless USB dongle: let the seat user read the battery (hidapitester)
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="03f0", ATTRS{idProduct}=="0d93", TAG+="uaccess"
    # Your rule goes here
    SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTRS{idVendor}=="057e", ATTRS{idProduct}=="0337", MODE="0666"
    # Razer BlackWidow V3 TKL: never USB-autosuspend (razerkbd lighting fails while suspended)
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="1532", ATTR{idProduct}=="0a24", TEST=="power/control", ATTR{power/control}="on"
  '';

  hardware = {
    nvidia = {
      dynamicBoost.enable = false;
      modesetting.enable = true;
      powerManagement.enable = true;
      open = true;
      nvidiaSettings = true;
      # package = config.boot.kernelPackages.nvidiaPackages.stable;
      prime = {
        # intelBusId = "PCI:0@0:2:0";
        nvidiaBusId = "PCI:1:0:0";
        amdgpuBusId = "PCI:4:0:0"; # If you have an AMD iGPU
      };
    };
    bluetooth.enable = true;
    bluetooth.powerOnBoot = true;
    openrazer.enable = true;
  };

  boot = {
    loader = {
      systemd-boot.enable = true;
      systemd-boot.configurationLimit = 5;
      efi.canTouchEfiVariables = true;
    };
    kernelParams = [
      "quiet"
      "splash"
      "boot.shell_on_fail"
      "udev.log_priority=3"
      "rd.systemd.show_status=auto"
    ];
    initrd.luks.devices.cryptroot.device = "/dev/disk/by-uuid/f91f391f-67ab-4099-9ed3-b783d39900e2";
  };

  networking = {
    hostName = "g14"; # Define your hostname.
    networkmanager.enable = true;
    # wayvnc listens on 5900; only tailscale and RFC1918 networks may reach it.
    firewall.extraCommands = ''
      iptables -w -A nixos-fw -i tailscale0 -p tcp --dport 5900 -j nixos-fw-accept
      iptables -w -A nixos-fw -p tcp --dport 5900 -s 10.0.0.0/8 -j nixos-fw-accept
      iptables -w -A nixos-fw -p tcp --dport 5900 -s 172.16.0.0/12 -j nixos-fw-accept
      iptables -w -A nixos-fw -p tcp --dport 5900 -s 192.168.0.0/16 -j nixos-fw-accept
    '';
  };

  time.timeZone = "Europe/Berlin";

  i18n = {
    defaultLocale = "en_US.UTF-8";
    extraLocaleSettings = {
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
    inputMethod = {
      type = "fcitx5";
      enable = true;
      fcitx5.addons = with pkgs; [
        fcitx5-mozc
        fcitx5-gtk
      ];
    };
  };

  services = {
    greetd = {
      enable = true;
      settings = {
        default_session = {
          command = "${pkgs.tuigreet}/bin/tuigreet --time --cmd 'sway --unsupported-gpu'";
          user = "chuu";
        };
      };
    };
    redshift = {
      enable = true;
      temperature = {
        day = 5700;
        night = 3000;
      };
    };
    mullvad-vpn = {
      enable = true;
      package = pkgs.mullvad-vpn;
    };
    tailscale.enable = true;
    gnome.gnome-keyring.enable = true;
    blueman.enable = true;
    printing.enable = true;
    avahi.enable = true;
    pulseaudio.enable = false;
    atuin.enable = true;
    flatpak.enable = true;
    logind.settings = {
      Login = {
        # battery: suspend now, hibernate after HibernateDelaySec (30 min)
        HandleLidSwitch = "suspend-then-hibernate";
        HandleLidSwitchExternalPower = "ignore";
        HandlePowerKey = "ignore";
      };
    };
    syncthing = {
      enable = true;
      openDefaultPorts = true;
      group = "users";
      user = "chuu";
      dataDir = "/home/chuu/sync"; # Default folder for new synced folders
      configDir = "/home/chuu/sync/.config/syncthing";
      overrideDevices = true; # overrides any devices added or deleted through the WebUI
      overrideFolders = true; # overrides any folders added or deleted through the WebUI
    };
    openssh = {
      enable = true;
      settings.PasswordAuthentication = false; # Disable password-based SSH login for security
      settings.PermitRootLogin = "prohibit-password"; # Allow root login only with a key
      settings.Banner = ./ssh-banner.txt;
    };
    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      jack.enable = true; # Enables PipeWire's JACK support
    };
  };

  console.keyMap = "us";

  location = {
    latitude = 50.9;
    longitude = 6.9;
    provider = "manual";
  };

  xdg.portal = {
    enable = true;
    wlr.enable = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
      pkgs.xdg-desktop-portal-wlr
      # Only provides org.freedesktop.impl.portal.RemoteDesktop, needed so KDE
      # Connect's mousepad plugin can inject mouse/keyboard events over Wayland.
      # Neither the wlr nor the gtk backend implements it, which made remote
      # input fail with "RemoteDesktop portal not authenticated" / no such
      # interface. Drives sway via zwlr_virtual_pointer + zwp_virtual_keyboard.
      pkgs.xdg-desktop-portal-luminous
    ];
    config = {
      common = {
        default = [
          "gtk"
        ];
        # Keep screen sharing/screenshots on wlr, since luminous also claims
        # these interfaces and would otherwise race for them.
        "org.freedesktop.impl.portal.ScreenCast" = ["wlr"];
        "org.freedesktop.impl.portal.Screenshot" = ["wlr"];
        # KDE Connect mouse + keyboard sharing from the phone.
        "org.freedesktop.impl.portal.RemoteDesktop" = ["luminous"];
      };
    };
  };

  security = {
    rtkit.enable = true;
    polkit.enable = true;
    # wayvnc authenticates VNC logins against the user's Unix password.
    # No fingerprint: the VNC client only has a password prompt.
    pam.services.wayvnc = {
      fprintAuth = false;
    };
    sudo.extraRules = [
      {
        users = ["chuu"];
        commands = [
          {
            command = "ALL";
            options = ["NOPASSWD"];
          }
        ];
      }
    ];
  };

  users.users.chuu = {
    isNormalUser = true;
    description = "chuu";
    extraGroups = ["podman" "networkmanager" "wheel" "syncthing" "audio" "jackaudio" "openrazer" "input"];
    shell = pkgs.fish;
    packages = with pkgs; [
    ];
  };

  virtualisation = {
    containers.enable = true;
    podman = {
      enable = true;
      dockerCompat = true;
      defaultNetwork.settings.dns_enabled = true; # Required for containers under podman-compose to be able to talk to each other.
    };
  };

  programs = {
    kdeconnect.enable = true;
    direnv.enable = true;
    # This enables AppImage support.
    appimage = {
      enable = true;
      binfmt = true;
      package = pkgs.appimage-run.override {
        extraPkgs = pkgs: [
          pkgs.curl
          pkgs.libmpg123
        ];
      };
    };
    fish.enable = true;
    steam = {
      enable = true;
      package = pkgs.steam.override {
        extraPkgs = pkgs':
          with pkgs'; [
            libxcursor
            libxi
            libxinerama
            libxscrnsaver
            libpng
            libpulseaudio
            libvorbis
            stdenv.cc.cc.lib # Provides libstdc++.so.6
            libkrb5
            keyutils
          ];
      };
    };
    nix-ld = {
      enable = true;
      libraries = with pkgs; [
        glib
      ];
    };
    firefox = {
      enable = true;
      package = pkgs.firefox-bin; # pre-built, avoids compiling from source
    };
    obs-studio = {
      enable = true;
      enableVirtualCamera = true;
      plugins = with pkgs.obs-studio-plugins; [
        droidcam-obs
        wlrobs
        waveform
        obs-websocket
        obs-backgroundremoval
        obs-pipewire-audio-capture
        obs-vaapi #optional AMD hardware acceleration
        input-overlay
        obs-gstreamer
        obs-tuna
      ];
    };
    git = {
      enable = true;
      config = {
        init = {
          defaultBranch = "macho";
        };
        alias = {
          a = "add";
          b = "branch";
          c = "commit";
          cfg = "config";
          chp = "cherry-pick";
          co = "checkout";
          cl = "clone";
          d = "diff";
          f = "fetch";
          graph = "log --graph";
          i = "init --template=";
          l = "log";
          last = "log -1";
          m = "merge";
          pl = "pull";
          ps = "push";
          r = "reset";
          rb = "rebase";
          re = "remote";
          rm = "remote";
          s = "status";
          wd = "diff --word-diff=color";
          dni = "diff --no-index";
          sw = "switch";
        };
        core = {
          pager = "delta";
        };
        interactive = {
          diffFilter = "delta --color-only";
        };
        delta = {
          navigate = "true";
          dark = "true";
          line-numbers = "true";
          options = {
            syntax-theme = "ansi"; # Replace with your chosen theme
          };
        };
        merge = {
          conflictstyle = "zdiff3";
        };
      };
    };
  };

  fonts.packages = with pkgs; [
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-cjk-serif
  ];

  system.stateVersion = "25.05";
}
