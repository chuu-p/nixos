{
  lib,
  fetchFromGitHub,
  rustPlatform,
}:

rustPlatform.buildRustPackage rec {
  pname = "bgutil-ytdlp-pot-provider-rs";
  version = "0.8.1";

  src = fetchFromGitHub {
    owner = "jim60105";
    repo = "bgutil-ytdlp-pot-provider-rs";
    tag = "v0.8.1";
    hash = "sha256-vfachB6zrj8+Cs5NPy8NSaK6O2xVOyiUkE129rkEDZA=";
  };

  cargoHash = "sha256-g08YhQmvEGmCnA2YQi0T/qgdjM3hpWhmfleh6sQ2sRk=";

  # openssl-sys needs the system OpenSSL + pkg-config
  buildInputs = [ pkgs.openssl ];
  nativeBuildInputs = [ pkgs.pkg-config ];
  # cargoHash filled after first build attempt

  meta = {
    description = "Rust implementation of the bgutil yt-dlp PO Token provider HTTP server";
    homepage = "https://github.com/jim60105/bgutil-ytdlp-pot-provider-rs";
    license = lib.licenses.gpl3Plus;
    mainProgram = "bgutil-pot";
  };
}
