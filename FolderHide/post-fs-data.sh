#!/system/bin/sh
MODDIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$MODDIR/scripts/core.sh"
fh_bootstrap
# Do not mount here: credential-encrypted storage and app processes are not ready.
