SKIPMOUNT=false
PROPFILE=false
POSTFSDATA=true
LATESTARTSERVICE=true

print_modname() {
  ui_print "*******************************"
  ui_print "   Apps2SD Script Fix Module   "
  ui_print "*******************************"
}

on_install() {
  ui_print "- Installing module files"
  unzip -o "$ZIPFILE" 'module.prop' 'customize.sh' 'post-fs-data.sh' 'service.sh' 'skip_mount' -d "$MODPATH" >&2
}

set_permissions() {
  set_perm_recursive "$MODPATH" 0 0 0755 0644
  set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
  set_perm "$MODPATH/service.sh" 0 0 0755
}
