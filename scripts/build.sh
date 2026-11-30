#!/usr/bin/env bash
set -euo pipefail
# Executed as root inside a disposable archlinux:base-devel container.
useradd -m builder
install -d -o builder -g builder /build
chown builder:builder /out
mapfile -d '' recipes < <(find /src/packages -type f -name PKGBUILD -print0 | sort -z)
((${#recipes[@]})) || { echo 'No PKGBUILD files found' >&2; exit 1; }
for recipe in "${recipes[@]}"; do
  work=$(mktemp -d /build/pkg.XXXXXX)
  cp -a "$(dirname "$recipe")/." "$work/"
  chown -R builder:builder "$work"
  runuser -u builder -- env PKGDEST=/out bash -c '
    cd "$1"
    makepkg --nodeps --noconfirm --nosign --cleanbuild --clean
  ' _ "$work"
  rm -rf "$work"
done
shopt -s nullglob
packages=(/out/*.pkg.tar.zst)
((${#packages[@]})) || { echo 'No package artifacts' >&2; exit 1; }
# GitHub runner must be able to read artifacts.
chmod a+r "${packages[@]}"
