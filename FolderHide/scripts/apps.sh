#!/system/bin/sh
# Cached package metadata is intentionally not collected automatically at boot.
# Root clients can invoke this action via a future API bridge.
fh_apps(){ cmd package list packages 2>/dev/null | sed 's/^package://' | awk 'BEGIN{print "{\"success\":true,\"data\":["} {if(n++)printf ","; printf "{\"package\":\"%s\"}",$0} END{print "]}"}'; }
