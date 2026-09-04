SKIPMOUNT=false
PROPFILE=false
POSTFSDATA=true
LATESTARTSERVICE=true
on_install() {
  ui_print '- Installing FolderHide'
  ui_print '- User data is stored in /data/adb/folderhide and survives updates.'
}
set_permissions() {
  set_perm_recursive "$MODPATH" 0 0 0755 0644
  set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
  set_perm "$MODPATH/service.sh" 0 0 0755
  set_perm "$MODPATH/action.sh" 0 0 0755
  set_perm_recursive "$MODPATH/scripts" 0 0 0755 0755
}
