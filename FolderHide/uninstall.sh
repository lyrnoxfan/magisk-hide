#!/system/bin/sh
MODDIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$MODDIR/scripts/core.sh"
fh_unmount_all
if [ ! -e "$FH_BASE/keep-data" ]; then
  rm -rf "$FH_BASE"
fi
