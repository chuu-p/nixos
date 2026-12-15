#!/usr/bin/env bash
# Deploy the nixos flake to iroh from any machine with ssh+rsync (e.g. the work Mac).
# Explicit ssh targets everywhere on purpose — no ~/.ssh/config entries needed.
# The build itself runs ON iroh, so no nix is required on the deploying machine.
set -euo pipefail

TARGET="chuu@192.168.178.82"
REPO_DIR="${1:-$HOME/nixos}"   # repo checkout on this machine

cd "$REPO_DIR"

# 1. sync repo to iroh (same excludes as the main-PC deploy)
rsync -a --delete --rsync-path="sudo rsync" \
  --exclude result --exclude .git --exclude backup \
  --exclude deploy.log --exclude nixos-switch.log --exclude nixos-wipe.log \
  --exclude archive.local --exclude temp --exclude cookie.txt \
  ./ "$TARGET:/mnt/at-1/nixos/"

# 2. build + activate on iroh
ssh "$TARGET" 'sudo nixos-rebuild switch --flake /mnt/at-1/nixos#iroh'

echo "✓ deploy finished"
