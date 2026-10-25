#!/system/bin/sh
MODDIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$MODDIR/scripts/core.sh"
fh_bootstrap
# Do not mount before credential-encrypted storage is available.
