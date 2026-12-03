# libfprint with the community goodixtls52xd driver for the Goodix 27c6:521d
# fingerprint sensor in the Zephyrus G14 (GA401) — not supported by upstream.
# Recipe mirrors the AUR package libfprint-goodix-521d (infinytum/libfprint, unstable).
{
  lib,
  stdenv,
  fetchFromGitHub,
  meson,
  ninja,
  pkg-config,
  glib,
  gusb,
  libgudev,
  libusb1,
  pixman,
  nss,
  openssl,
  udev,
}: let
  rev = "5e14af7f136265383ca27756455f00954eef5db1";
in
  stdenv.mkDerivation {
    pname = "libfprint-goodix-521d";
    version = "1.94.1";

    src = fetchFromGitHub {
      owner = "infinytum";
      repo = "libfprint";
      inherit rev;
      hash = "sha256-MFhPsTF0oLUMJ9BIRZnSHj9VRwtHJxvWv0WT5zz7vDY=";
    };

    # Same flag the AUR package adds: this fork predates GCC 14, which turned
    # incompatible-pointer-types into an error.
    env.NIX_CFLAGS_COMPILE = "-Wno-error=incompatible-pointer-types";

    postPatch = ''
      # fprintd's pkg-config check demands libfprint-2 >= 1.94.9; this fork
      # reports 1.94.1 but the AUR world runs it against modern fprintd fine.
      sed -i "s/version: '1.94.1',/version: '1.94.9',/" meson.build
      # fprintd 1.94.5 switches on FP_DEVICE_RETRY_TOO_FAST; this fork predates
      # it. Never returned by this driver — exists only to satisfy fprintd.
      sed -i 's/^  FP_DEVICE_RETRY_REMOVE_FINGER,$/  FP_DEVICE_RETRY_REMOVE_FINGER,\n  FP_DEVICE_RETRY_TOO_FAST,/' libfprint/fp-device.h
    '';

    nativeBuildInputs = [meson ninja pkg-config];
    buildInputs = [glib gusb libgudev libusb1 pixman nss openssl udev];

    mesonFlags = [
      "-Ddrivers=default" # includes goodixtls52xd (27c6:521d)
      "-Dintrospection=false"
      "-Ddoc=false"
      "-Dudev_hwdb=disabled"
      "-Dudev_rules_dir=${placeholder "out"}/lib/udev/rules.d"
    ];

    meta = with lib; {
      description = "libfprint with community Goodix 52xd driver (27c6:521d, 27c6:538d)";
      homepage = "https://github.com/infinytum/libfprint";
      license = licenses.lgpl21;
      platforms = platforms.linux;
    };
  }
