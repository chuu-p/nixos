{ config, pkgs, lib, ... }: let
  mediaDuck = pkgs.writeShellApplication {
    name = "airi-media-duck";
    runtimeInputs = [ pkgs.python3 pkgs.pulseaudio pkgs.playerctl ];
    text = ''
      exec python3 ${../../airi/media-duck.py} "$@"
    '';
  };
in {
  home.file.".config/opencode/plugins/airi-bridge/index.ts".source =
    ../../airi/opencode-bridge/index.ts;

  home.packages = [ mediaDuck ];

  systemd.user.services.airi-media-duck = {
    Unit = {
      Description = "Pause media while AIRI speaks";
      PartOf = [ "graphical-session.target" ];
      After = [ "pipewire-pulse.service" "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${mediaDuck}/bin/airi-media-duck";
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "sway-session.target" ];
  };
}
