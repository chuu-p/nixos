{
  config,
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
  # login prompt via greetd/tuigreet
  security.pam.services.greetd.fprintAuth = true;
  # hyprlock does fingerprint auth natively over fprintd dbus; PAM is only
  # needed for the typed-password fallback
  security.pam.services.hyprlock = {};

  # tuigreet only calls PAM when Enter is pressed, so fingerprint must come
  # AFTER the password rule — otherwise typing a password first waits out the
  # fingerprint prompt (~30 s). The KDE polkit agent handles fingerprint
  # prompts natively and keeps the default (fingerprint-first) order.
  security.pam.services.greetd.rules.auth.fprintd.order =
    config.security.pam.services.greetd.rules.auth.unix.order + 10;
}
