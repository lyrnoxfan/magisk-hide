#!/system/bin/sh
# customize.sh is sourced by current Magisk/KernelSU installers. Legacy callback
# functions (on_install/set_permissions) are not invoked by these installers.
ui_print '- Installing FolderHide: file/directory masking, not root concealment'
[ "${API:-0}" -ge 29 ] || abort 'Android 10 or newer is required'
set_perm_recursive "$MODPATH" 0 0 0755 0644
for script in action.sh service.sh post-fs-data.sh uninstall.sh; do
  set_perm "$MODPATH/$script" 0 0 0755
done
set_perm_recursive "$MODPATH/scripts" 0 0 0755 0644
ui_print '- Reboot after installation. Existing configuration is preserved.'
ui_print '- App-specific hiding and root/Play Integrity bypass are not included.'
