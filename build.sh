#!/usr/bin/env bash
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")" && pwd)
name=FolderHide-v1.0.0.zip
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/module"
for f in module.prop customize.sh post-fs-data.sh service.sh uninstall.sh action.sh system.prop scripts config webroot; do cp -a "$root/$f" "$tmp/module/"; done
(cd "$tmp/module" && zip -qr "$root/$name" .)
printf 'Built %s\n' "$root/$name"
