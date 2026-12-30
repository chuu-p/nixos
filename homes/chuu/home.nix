{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  browser = [
    "firefox.desktop"
  ];
  image-viewer = [
    "feh.desktop"
  ];
  media-player = [
    "mpv.desktop"
  ];
  ebook-viewer = [
    "calibre-ebook-viewer.desktop"
  ];
  text-editor = [
    "nvim.desktop"
  ];
  associations = {
    "x-scheme-handler/obsidian" = ["obsidian.desktop"];
    "application/epub+zip" = ebook-viewer;
    "application/json" = text-editor;
    "application/pdf" = ["org.gnome.Evince.desktop"];
    "application/vnd.amazon.ebook" = ebook-viewer;
    "application/x-extension-htm" = browser;
    "application/x-extension-html" = browser;
    "application/x-extension-shtml" = browser;
    "application/x-extension-xht" = browser;
    "application/x-extension-xhtml" = browser;
    "application/xhtml+xml" = browser;
    "audio/aac" = media-player;
    "audio/flac" = media-player;
    "audio/mpeg" = media-player;
    "audio/ogg" = media-player;
    "audio/wav" = media-player;
    "audio/webm" = media-player;
    "image/avif" = image-viewer;
    "image/bmp" = image-viewer;
    "image/gif" = image-viewer;
    "image/jpeg" = image-viewer;
    "image/png" = image-viewer;
    "image/tiff" = image-viewer;
    "image/vnd.microsoft.icon" = image-viewer;
    "image/webp" = image-viewer;
    "text/css" = text-editor;
    "text/html" = browser;
    "text/javascript" = text-editor;
    "video/mp4" = media-player;
    "video/mpeg" = media-player;
    "video/ogg" = media-player;
    "video/webm" = media-player;
    "video/x-msvideo" = media-player;
    "x-scheme-handler/about" = browser;
    "x-scheme-handler/chrome" = browser;
    "x-scheme-handler/ftp" = browser;
    "x-scheme-handler/http" = browser;
    "x-scheme-handler/https" = browser;
    "x-scheme-handler/unknown" = browser;
  };
in {
  home.username = "chuu"; # Replace with your username
  home.homeDirectory = "/home/chuu"; # Replace with your home directory
  home.stateVersion = "24.05"; # Please read the comment before changing.

  imports = [
    inputs.nix4nvchad.homeManagerModules.default
    ./airi.nix
  ];

  programs.swaylock.enable = true;
  # native fingerprint touch-unlock via fprintd dbus (swaylock can't do that)
  programs.hyprlock = {
    enable = true;
    settings = {
      # off by default upstream
      auth.fingerprint.enabled = true;
      # hyprlock reports scan status via the input-field placeholder, which
      # fades away on an empty field by default — keep it visible
      input-field.fade_on_empty = false;
    };
  };

  # idle: lock after 10 min, sleep after 20 min (suspend-then-hibernate on
  # battery: hibernate after the 30 min HibernateDelaySec set in g14.nix).
  # before-sleep locks before ANY suspend incl. lid close; swayidle delays
  # sleep by logind's inhibit window (~5 s), which hyprlock always beats.
  # The sleep timeout only acts while the screen is locked — otherwise a
  # timer that expired while blocked would suspend right after unlocking.
  services.swayidle = {
    enable = true;
    timeouts = [
      { timeout = 600; command = "pidof hyprlock || hyprlock"; }
      {
        timeout = 1200;
        # auto-sleep only on battery — on AC the machine stays awake
        command = "if pidof hyprlock >/dev/null && [ $(cat /sys/class/power_supply/AC0/online) != 1 ]; then systemctl suspend-then-hibernate; fi";
      }
    ];
    events.before-sleep = "pidof hyprlock || hyprlock";
  };

  # VNC into the sway session; firewall restricts 5900 to tailscale + LAN.
  services.wayvnc = {
    enable = true;
    autoStart = true;
    settings = {
      address = "0.0.0.0";
      port = 5900;
      enable_auth = true;
      enable_pam = true;
      # Absolute: the generated config is a /nix/store symlink, so relative
      # paths would resolve into the store instead of ~/.config/wayvnc.
      rsa_private_key_file = "${config.xdg.configHome}/wayvnc/rsa_key.pem";
    };
  };

  home.activation.wayvncRsaKey = lib.hm.dag.entryAfter ["linkGeneration"] ''
    if [ ! -f "${config.xdg.configHome}/wayvnc/rsa_key.pem" ]; then
      ${pkgs.openssh}/bin/ssh-keygen -m pem -f "${config.xdg.configHome}/wayvnc/rsa_key.pem" -t rsa -N ""
    fi
  '';

  programs.nvchad = {
    enable = true;
    extraPackages = with pkgs; [
      # LSP servers
      bash-language-server
      blueprint-compiler
      docker-compose-language-service
      dockerfile-language-server
      emmet-language-server
      vscode-langservers-extracted
      rust-analyzer
      rustc
      typescript-language-server
      vue-language-server
      nixd
      (python3.withPackages (ps:
        with ps; [
          python-lsp-server
          python-lsp-ruff
          flake8
        ]))
      # formatters
      prettier
      nixfmt
      rustfmt
      shfmt
    ];
    extraPlugins = ''
      return {
        {
          "zbirenbaum/copilot.lua",
          lazy = false,
          priority = 100,
          config = function()
            require("copilot").setup({
              suggestion = { enabled = false },
              panel = { enabled = false },
            })
          end,
        },
        {
          "zbirenbaum/copilot-cmp",
          lazy = false,
          config = function()
            require("copilot_cmp").setup()
          end,
        },
      }
    '';
    hm-activation = true;
    backup = false;
    extraConfig = ''
      local function setup_lsp(ft, server, opts)
        opts = opts or {}
        local config = vim.tbl_deep_extend("keep", opts, {
          on_attach = require("nvchad.configs.lspconfig").on_attach,
          capabilities = require("nvchad.configs.lspconfig").capabilities,
          filetypes = type(ft) == "table" and ft or { ft },
        })
        vim.lsp.config(server, config)
        vim.lsp.enable(server)
      end

      setup_lsp("sh", "bashls")
      setup_lsp("dockerfile", "dockerls")
      setup_lsp("yaml", "docker_compose_language_service")
      setup_lsp({ "html", "css", "scss", "less", "javascriptreact", "typescriptreact" }, "emmet_language_server")
      setup_lsp("css", "cssls")
      setup_lsp("html", "html")
      setup_lsp("json", "jsonls")
      setup_lsp({ "javascript", "typescript", "javascriptreact", "typescriptreact", "vue" }, "eslint")
      setup_lsp("rust", "rust_analyzer")
      setup_lsp({ "javascript", "typescript", "javascriptreact", "typescriptreact" }, "ts_ls")
      setup_lsp("vue", "volar")
      setup_lsp("python", "pylsp", {
        settings = {
          pylsp = {
            plugins = {
              pycodestyle = { enabled = false },
              flake8 = { enabled = true },
              ruff = { enabled = true },
            },
          },
        },
      })
      setup_lsp("nix", "nixd", {
        settings = {
          nixd = {
            nixpkgs = { expr = "import <nixpkgs> { }" },
            formatting = { command = { "nixfmt" } },
          },
        },
      })
    '';
  };

  home.sessionVariables = {
    EDITOR = "nvim";
    ATUIN_NOBIND = "true";
    RUST_LOG = "asusctl=error,zbus=error,tracing=error"; # Fix asusctl
  };
  home.sessionPath = ["${config.home.homeDirectory}/git/nixos/PATH"];

  home.shellAliases = {
    l = "ls -alh";
    ll = "ls -l";
    ls = "ls --color=tty";
    kubectl = "sudo k3s kubectl";
    sudo = "sudo ";
    prettier = "npx prettier --write";
    g = "git";
    cg = "cargo";
    j = "just";
    zj = "zellij";
  };

  programs.atuin = {
    enable = true;
    enableFishIntegration = false;
    settings = {
      auto_sync = false;
      search_mode = "fuzzy";
    };
  };

  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      set fish_greeting # Disable greeting
      function fish_hybrid_key_bindings
        fish_default_key_bindings -M insert
        fish_vi_key_bindings --no-erase
      end
      function fish_user_key_bindings
        bind -M insert jk "if commandline -P; commandline -f cancel; else; set fish_bind_mode default; commandline -f backward-char force-repaint; end"
      end
      set -g fish_key_bindings fish_hybrid_key_bindings
      fish_user_key_bindings
    '';
    functions = {
      y = ''
        set tmp (mktemp -t "yazi-cwd.XXXXXX")
        yazi $argv --cwd-file="$tmp"
        if set cwd (command cat -- "$tmp"); and [ -n "$cwd" ]; and [ "$cwd" != "$PWD" ]
          builtin cd -- "$cwd"
        end
        rm -f -- "$tmp"
      '';
    };
    plugins = [
      {
        name = "done";
        src = pkgs.fishPlugins.done.src;
      }
      {
        name = "hydro";
        src = pkgs.fishPlugins.hydro.src;
      }
    ];
  };

  programs.mpv = {
    enable = true;
    config = {
      gpu-api = "opengl";
    };
  };

  home.file.".config/git/allowed-signers" = {
    text = builtins.readFile ./.config/allowed-signers;
  };

  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "chuu-p";
        email = "chuu801@pm.me";
        signingkey = "${config.home.homeDirectory}/.ssh/id_ed25519.pub";
      };
      init = {
        defaultBranch = "macho";
      };
      commit = {
        gpgsign = true;
      };
      alias = {
        a = "add";
        b = "branch";
        c = "commit";
        cfg = "config";
        chp = "cherry-pick";
        co = "checkout";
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
        sw = "switch";
      };
      gpg = {
        format = "ssh";
        ssh.allowedSignersFile = "~/.config/git/allowed-signers";
      };
    };
  };

  programs.kitty = {
    enable = true;
  };

  # KeePassXC-Browser native-messaging manifest: Firefox is installed at the
  # NixOS level, so the HM keepassxc module's auto-wiring doesn't reach it.
  home.file.".mozilla/native-messaging-hosts/org.keepassxc.keepassxc_browser.json".source =
    "${pkgs.keepassxc}/lib/mozilla/native-messaging-hosts/org.keepassxc.keepassxc_browser.json";

  # programs.keepassxc = {
  #   autostart = true;
  #   enable = true;
  #   settings = {
  #     # For available settings, see https://github.com/keepassxreboot/keepassxc/blob/develop/src/core/Config.cpp
  #     FdoSecrets.Enabled = true; # Enable Secret Service Integration
  #   };
  # };
  #
  # xdg.autostart.enable = true; # Enable creation of XDG autostart entries.

  wayland.windowManager.sway = {
    enable = true;
    wrapperFeatures.gtk = true; # Fixes common issues with GTK 3 apps
    config = rec {
      input = {
        "type:touchpad" = {
          # Enables or disables tap for specified input device.
          tap = "enabled";
          # disable-while-typing
          dwt = "enabled";
          # Enables or disables natural (inverted) scrolling for the specified input device.
          natural_scroll = "enabled";
          middle_emulation = "enabled";
        };

        # Provide all keyboards connected the following configuration
        "type:keyboard" = {
          xkb_layout = "us";
          xkb_options = "caps:super";
        };
      };

      output = {
        eDP-1 = {
          # Set HIDP scale (pixel integer scaling)
          scale = "1.33";
        };
      };

      # Use kitty as default terminal
      terminal = "kitty";
      modifier = "Mod4";
      startup = [
        # import session env into systemd/DBus activation env, else services
        # started on demand (xdg-desktop-portal-wlr for flameshot screenshots)
        # inherit a stale WAYLAND_DISPLAY and fail with "failed to connect to display"
        {command = "exec dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY SWAYSOCK XDG_SESSION_TYPE XDG_CURRENT_DESKTOP";}
        # polkit agent: required for fingerprint Quick Unlock of KeePassXC (sway has none)
        {command = "exec ${pkgs.kdePackages.polkit-kde-agent-1}/libexec/polkit-kde-authentication-agent-1";}
        {command = "exec keepassxc --minimized";}
        {command = "exec flameshot";}
        {command = "exec mullvad-gui";}
        {command = "exec fcitx5";}
        {command = "exec obsidian";}
        # {command = "exec nextcloud-talk-desktop";}
        # {command = "exec nextcloud";}
        {command = "exec protonmail-bridge-gui --no-window";}
        {command = "exec thunderbird";}
        {command = "exec kdeconnect-indicator";}
        {command = "exec kdeconnectd";}
      ];

      keybindings = import ../_shared/sway/sway-keybindings.nix "Mod4";

      floating = {
        criteria = [
          {
            title = "Volume Control";
          }
        ];
      };

      bars = [
        {
          position = "top";
          # statusCommand = "${pkgs.i3status}/bin/i3status -c ~/git/nixos/homes/_shared/sway/i3status.conf";
          statusCommand = "~/git/nixos/homes/_shared/sway/i3status.sh";
          # statusCommand = "${pkgs.i3status-rust}/bin/i3status-rs ~/git/nixos/homes/_shared/sway/config.toml";
          fonts = {
            # names = ["Space Mono"];
            # style = "Regular";
            size = 10.0;
          };
        }
      ];

      window = {
        hideEdgeBorders = "both";
        titlebar = false;
        commands = [
          {
            command = "border pixel 2";
            criteria = {
              class = "InputOutput";
            };
          }
        ];
      };
    };
  };

  programs.yazi = {
    enable = true;
    shellWrapperName = "yy";
    settings = {
      opener = {
        play = [{ run = ''mpv --force-window "$@"''; desc = "MPV"; }];
      };
    };
    initLua = ''
      -- show disk in status bar
      Status:children_add(function()
          local command = "df -kh .|awk '!/^Filesystem/{printf \" %s FREE \", $(NF-2)}'"
          local info = ui.Span(io.popen(command):read('*a')):fg("green")
          return info
      end, 1500, Header.RIGHT)
      require("git"):setup()
    '';
    plugins = {
      mount = pkgs.yaziPlugins.mount;
      lazygit = pkgs.yaziPlugins.lazygit;
      git = pkgs.yaziPlugins.git;
      bypass = pkgs.yaziPlugins.bypass;
    };
  };

  services.dunst.enable = true;

  services.batsignal.enable = true;

  # https://github.com/Nimor111/home.nix/blob/master/home.nix
  # https://github.com/jonringer/nixpkgs-config/blob/master/home.nix
  home.file.".config/redshift/hooks/brightness.sh" = {
    text = builtins.readFile ./.config/brightness.sh;
    executable = true;
  };

  xdg.mimeApps = {
    enable = true;
    defaultApplications = associations;
    associations.added = associations;
  };
}
