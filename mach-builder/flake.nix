# Linux builder VM for macOS: runs nixpkgs' darwin-builder with a bigger disk
# so the raspberry-pi kernel (and other fat derivations) fit in the VM store.
#
# Usage on the Mac:
#   nix run ~/nixos#linux-builder        (after git pull)
# The VM listens on localhost:31022 (user: builder) — reached from g14
# through an ssh tunnel, so the Mac itself never talks to iroh.
#
# NB: recreating this VM (fresh disk) starts with an empty store; the first
# deploy after that rebuilds our custom derivations on the Mac once more.
{
  description = "darwin linux-builder VM with 64 GB disk / 8 GB RAM";
  # darwin channel: the linux-builder VM closure for this pin is in the
  # binary cache; unstable previews often are not and cannot be built on darwin
  inputs.nixpkgs.url = "https://channels.nixos.org/nixpkgs-26.05-darwin/nixexprs.tar.zst";

  outputs = { self, nixpkgs }: {
    apps = builtins.listToAttrs (map
      (system: {
        name = system;
        value = let
          linuxSystem = builtins.replaceStrings ["darwin"] ["linux"] system;
          pkgs = nixpkgs.legacyPackages.${system};
          darwin-builder = nixpkgs.lib.nixosSystem {
            system = linuxSystem;
            modules = [
              "${nixpkgs}/nixos/modules/profiles/nix-builder-vm.nix"
              {
                virtualisation = {
                  host.pkgs = pkgs;
                  darwin-builder.hostPort = 31022;
                  darwin-builder.diskSize = 65536;   # MB — default is only 20 GB
                  darwin-builder.memorySize = 8192;
                };
              }
            ];
          };
        in {
          linux-builder = {
            type = "app";
            program = "${nixpkgs.lib.getExe darwin-builder.config.system.build.macos-builder-installer}";
          };
        };
      }) ["aarch64-darwin" "x86_64-darwin"]);
  };
}
