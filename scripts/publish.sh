#!/usr/bin/env bash
set -euo pipefail
shopt -s nullglob
: "${GH_TOKEN:?Missing GitHub token}"
: "${GITHUB_REPOSITORY:?Missing repository}"
: "${GITHUB_SHA:?Missing commit SHA}"
tag=packages
stage=${1:-stage}
old=${2:-old}
assets=("$stage"/*.pkg.tar.zst "$stage"/*.pkg.tar.zst.sig)
((${#assets[@]})) || { echo 'No release assets' >&2; exit 1; }
for db in personal.db personal.db.sig personal.files personal.files.sig; do
  [[ -s "$stage/$db" ]] || { echo "Missing $db" >&2; exit 1; }
done
if gh release view "$tag" --repo "$GITHUB_REPOSITORY" >/dev/null 2>&1; then
  # Upload new payloads first, never delete or replace old versioned packages.
  for asset in "${assets[@]}"; do
    [[ -f "$old/${asset##*/}" ]] && continue
    gh release upload "$tag" "$asset" --repo "$GITHUB_REPOSITORY"
  done
  # Publish the install index last; signatures fail closed during replacement.
  for db in personal.files.sig personal.files personal.db.sig personal.db; do
    gh release upload "$tag" "$stage/$db" --clobber --repo "$GITHUB_REPOSITORY"
  done
  if [[ $(gh release view "$tag" --json isDraft --jq .isDraft --repo "$GITHUB_REPOSITORY") == true ]]; then
    gh release edit "$tag" --draft=false --latest=false --repo "$GITHUB_REPOSITORY"
  fi
else
  gh release create "$tag" "${assets[@]}" "$stage/personal.files" "$stage/personal.files.sig" "$stage/personal.db" "$stage/personal.db.sig" \
    --repo "$GITHUB_REPOSITORY" --target "$GITHUB_SHA" --title 'Personal package repository' \
    --notes 'Current pacman repository and retained package versions.' --latest=false
fi
