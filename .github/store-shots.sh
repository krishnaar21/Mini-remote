#!/usr/bin/env bash
# Clean app screens for the Google Play listing (see .github/workflows/store-screens.yml): the
# screenshot build on pretend TVs with made-up apps ("store-" shots in MainActivity / RemoteVM),
# at phone and tablet sizes.
set -u -x
PKG=com.krishna.miniremote
a() { timeout 40 adb "$@"; }
timeout 120 adb install -r app/build/outputs/apk/debug/app-debug.apk
a shell settings put global adb_enabled 1
for l in com.google.android.apps.nexuslauncher com.android.launcher3; do a shell pm disable-user --user 0 $l >/dev/null 2>&1 || true; done
a shell settings put global hide_error_dialogs 1
a shell settings put secure anr_show_background 0
a shell settings put global sysui_demo_allowed 1
demo() { a shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
bar() {
  demo enter
  demo clock -e hhmm 0941
  demo battery -e level 100 -e plugged false
  demo network -e wifi show -e level 4 -e fully true
  demo network -e mobile hide
  demo notifications -e visible false
}
# shoot <folder> <screens…>
shoot() {
  local dir=$1; shift; mkdir -p "shots/$dir"
  for s in "$@"; do
    a shell am force-stop $PKG
    a shell pm clear $PKG >/dev/null
    a shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null || true
    a shell am start -n $PKG/.IconPebble -e shot "store-$s" >/dev/null
    for _ in $(seq 1 30); do a shell dumpsys window | grep -q "mCurrentFocus.*$PKG/" && break; sleep 1; done
    sleep 14
    if [ "${s#light-}" = keys ]; then a shell input text "cooking%sshows"; sleep 3; fi
    bar; sleep 1
    timeout 40 adb exec-out screencap -p > "shots/$dir/$s.png"
  done
}
size() { a shell wm size "$1"; a shell wm density "$2"; sleep 4; }
# The tall 20:9 shape of current large phones.
size 1344x2992 480
shoot phone home light navy touch trackpad page2 page3 apps devices keys sleep settingsheet more live welcome \
  light-devices light-touch light-trackpad light-keys light-apps light-sleep light-settingsheet light-live
if [ "${PHONE_ONLY:-false}" != true ]; then
# 7 inch: 600 dp wide. 10 inch: 800 dp wide. (On its side: add 2560x1440 at 288 back when
# Later.LANDSCAPE is on; until then the app stays upright.)
size 1080x1920 288
shoot tablet7 home light devices settingsheet touch sleep
size 1440x2560 288
shoot tablet10 home light devices settingsheet touch sleep
fi
a shell wm size reset; a shell wm density reset
ls -laR shots
