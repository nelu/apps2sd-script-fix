#!/system/bin/sh

TARGET="/data/adb/00000000apps2sd-main.sh"
TMP_BASE="/data/local/tmp/apps2sd-script-fix"
LOG="$TMP_BASE.log"
BASE="$TMP_BASE.base"
OUT="$TMP_BASE.out"
WAITFILE="$TMP_BASE.wait"

mkdir -p /data/local/tmp
exec >>"$LOG" 2>&1
echo "[$(date)] start"

count=0
while [ ! -f "$TARGET" ]
do
    count=`expr $count + 1`
    if test $count -ge 300
    then
        echo "target missing: $TARGET"
        exit 0
    else
        sleep 0.1
    fi
done

# Strip any previous injected block so we can patch cleanly.
awk '
BEGIN { skip=0 }
$0 == "# apps2sd-script-fix begin" { skip=1; next }
$0 == "# apps2sd-script-fix end" { skip=0; next }
skip == 0 { print }
' "$TARGET" > "$BASE"

# Normalize helper paths before we inspect the script.
sed -i 's@/data/adb/data/adb/apps2sd@/data/adb/apps2sd@g' "$BASE"
sed -i 's@^\([[:space:]]*\)/apps2sd sdcardfsm@\1/data/adb/apps2sd sdcardfsm@g' "$BASE"

MEDIA_ROOT=`sed -n 's@.*sdcardfsm "\(/mnt/media_rw/[^/"]*\).*@\1@p' "$BASE" | head -n 1`
STORAGE_PATH=""

if [ -n "$MEDIA_ROOT" ]
then
    STORAGE_PATH="/storage/${MEDIA_ROOT#/mnt/media_rw/}"
fi

if [ -z "$STORAGE_PATH" ] || [ -z "$MEDIA_ROOT" ]
then
    echo "unable to derive storage paths: storage=$STORAGE_PATH media=$MEDIA_ROOT"
    exit 0
fi

{
    echo "# apps2sd-script-fix begin"
    echo 'until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 1; done'
    echo "sleep 2"
    echo
    echo "count=0"
    echo 'while ! ls "/dev/block/vold/public:179,1" 1> /dev/null 2>&1;'
    echo "do"
    echo '    count=`expr $count + 1`'
    echo '    if test $count -ge 1800'
    echo "    then"
    echo "        break"
    echo "    else"
    echo "        sleep 0.1"
    echo "    fi"
    echo "done"
    echo
    echo "count=0"
    echo "while ! ls -d \"$MEDIA_ROOT\" 1> /dev/null 2>&1;"
    echo "do"
    echo '    count=`expr $count + 1`'
    echo '    if test $count -ge 1800'
    echo "    then"
    echo "        break"
    echo "    else"
    echo "        sleep 0.1"
    echo "    fi"
    echo "done"
    echo
    echo "count=0"
    echo "while ! mountpoint -q \"$STORAGE_PATH\""
    echo "do"
    echo '    count=`expr $count + 1`'
    echo '    if test $count -ge 1800'
    echo "    then"
    echo "        break"
    echo "    else"
    echo "        sleep 0.1"
    echo "    fi"
    echo "done"
    echo
    for SRC in `sed -n 's@.*sdcardfsm "\(/mnt/media_rw/[^"]*\)" ".*@\1@p' "$BASE" | sort -u`
    do
        echo "count=0"
        echo "while ! ls -d \"$SRC\" 1> /dev/null 2>&1;"
        echo "do"
        echo '    count=`expr $count + 1`'
        echo '    if test $count -ge 1800'
        echo "    then"
        echo "        break"
        echo "    else"
        echo "        sleep 0.1"
        echo "    fi"
        echo "done"
        echo
    done
    echo "sleep 1"
    echo "# apps2sd-script-fix end"
} > "$WAITFILE"

awk -v waitfile="$WAITFILE" '
BEGIN { injected=0 }
$0 ~ /^if ! ls "\/dev\/block\/vold\/public:179,1" 1> \/dev\/null 2>&1;$/ && injected == 0 {
    while ((getline line < waitfile) > 0) print line
    close(waitfile)
    injected=1
}
{ print }
' "$BASE" > "$OUT"

if ! grep -q '# apps2sd-script-fix begin' "$OUT"
then
    echo "failed to inject wait block"
    exit 0
fi

magisk --clone-attr "$TARGET" "$OUT"
mv -f "$OUT" "$TARGET"
rm -f "$BASE" "$WAITFILE"

if sh -n "$TARGET"
then
    echo "patched $TARGET using storage=$STORAGE_PATH media=$MEDIA_ROOT"
else
    echo "patched script failed syntax check"
fi
