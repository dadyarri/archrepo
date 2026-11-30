#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob
export GNUPGHOME=$(mktemp -d)
trap 'rm -rf "$GNUPGHOME"' EXIT
chmod 700 "$GNUPGHOME"
: "${ARCHREPO_GPG_PRIVATE_KEY:?Missing signing key}"
: "${REPO_GPG_FINGERPRINT:?Missing signing fingerprint}"
printf '%s\n' "$ARCHREPO_GPG_PRIVATE_KEY" | gpg --batch --import
unset ARCHREPO_GPG_PRIVATE_KEY
fingerprint=${REPO_GPG_FINGERPRINT^^}
gpg --batch --list-secret-keys "$fingerprint" >/dev/null
mkdir -p /stage
fresh=(/new/*.pkg.tar.zst)
((${#fresh[@]})) || { echo 'No packages to index' >&2; exit 1; }
metadata() {
  bsdtar -xOf "$1" .PKGINFO | sed -e '/^#/d' -e '/^builddate = /d' -e '/^packager = /d' | LC_ALL=C sort
}
for pkg in "${fresh[@]}"; do
  name=${pkg##*/}
  if [[ -f /old/$name ]]; then
    # Never replace a published package under the same filename.
    # For these metadata-only packages, a changed .PKGINFO requires a version bump.
    [[ -f /old/$name.sig ]] || { echo "Unsigned existing asset: $name; remove this incomplete upload before retrying" >&2; exit 1; }
    old_metadata=$(metadata "/old/$name")
    new_metadata=$(metadata "$pkg")
    if [[ "$old_metadata" != "$new_metadata" ]]; then
      diff -u <(printf '%s\n' "$old_metadata") <(printf '%s\n' "$new_metadata") || true
      echo "Metadata changed without pkgver/pkgrel bump: $name" >&2
      exit 1
    fi
    cp "/old/$name" "/stage/$name"
  else
    [[ ! -e /old/$name.sig ]] || { echo "Signature without package: $name" >&2; exit 1; }
    cp "$pkg" "/stage/$name"
  fi
  if [[ -f /old/$name.sig ]]; then
    cp "/old/$name.sig" "/stage/$name.sig"
    gpg --batch --verify "/stage/$name.sig" "/stage/$name"
  else
    printf '%s\n' "${REPO_GPG_PASSPHRASE:-}" | gpg --batch --yes --pinentry-mode loopback --passphrase-fd 0 --local-user "$fingerprint" --output "/stage/$name.sig" --detach-sign "/stage/$name"
    gpg --batch --verify "/stage/$name.sig" "/stage/$name"
  fi
done
cd /stage
repo-add --include-sigs personal.db.tar.gz ./*.pkg.tar.zst
# Release assets must be real files; repo-add normally creates symlinks.
for name in personal.db personal.files; do
  cp -L "$name" "$name.upload"
  mv -f "$name.upload" "$name"
  printf '%s\n' "${REPO_GPG_PASSPHRASE:-}" | gpg --batch --yes --pinentry-mode loopback --passphrase-fd 0 --local-user "$fingerprint" --output "$name.sig" --detach-sign "$name"
  gpg --batch --verify "$name.sig" "$name"
done
chmod a+r /stage/*
