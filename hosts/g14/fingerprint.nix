{
  pkgs,
  lib,
  ...
}: {
  services.fprintd = {
    enable = true;
    # G14's Goodix 27c6:521d needs the community driver instead of upstream libfprint
    package = pkgs.fprintd.override {
      libfprint = pkgs.callPackage ./libfprint-27c6-521d.nix {};
    };
  };

  # Fingerprint prompts for polkit (this is what powers KeePassXC Quick Unlock)
  # and for the swaylock lock screen. "sufficient" — the password prompt stays
  # as fallback.
  security.pam.services.polkit-1.fprintAuth = true;
  security.pam.services.swaylock.fprintAuth = true;
  # login prompt via greetd/tuigreet
  security.pam.services.greetd.fprintAuth = true;
}
