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

  # Fingerprint prompts for polkit (this is what powers KeePassXC Quick Unlock).
  # "sufficient" — the password prompt stays as fallback.
  security.pam.services.polkit-1.fprintAuth = true;
  # greeter: fingerprint-first — tuigreet relays the fprintd prompt BEFORE the
  # password field, so a touch logs you in directly (fallback: password).
  security.pam.services.greetd.fprintAuth = true;
  # hyprlock does fingerprint auth natively over fprintd dbus; fprintAuth must
  # be off here or PAM fights hyprlock for the sensor and password gets slow
  security.pam.services.hyprlock = {
    fprintAuth = false;
  };
}
