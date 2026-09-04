#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")" && pwd)
version=$(sed -n 's/^version=//p' "$root/module.prop" | head -n1)
[ -n "$version" ] || { printf 'module.prop has no version\n' >&2; exit 1; }
output_dir=${OUTPUT_DIR:-"$root/Releases"}
name="FolderHide-v${version}.zip"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/module" "$output_dir"
for f in module.prop customize.sh post-fs-data.sh service.sh uninstall.sh action.sh system.prop scripts config webroot; do
  cp -a "$root/$f" "$tmp/module/"
done
rm -f "$output_dir/$name"
(cd "$tmp/module" && zip -X -qr "$output_dir/$name" .)
printf 'Built %s\n' "$output_dir/$name"
