#!/usr/bin/env bash
# Screenshots of the debug build on an emulator: each screen is opened with `-e shot <name>`
# on pretend TVs (see ui/Shot.kt). Same screens as the iOS run, plus the Turn off sheet.
set -u -x
PKG=com.krishna.miniremote
# Every adb call gets a time limit, so one stuck command can't hang the whole run.
a() { timeout 40 adb "$@"; }
timeout 120 adb install -r app/build/outputs/apk/debug/app-debug.apk
a shell settings put global adb_enabled 1
# The software-rendered emulator is slow enough for the launcher to "stop responding" behind the
# app; turn the launcher off and hide error dialogs so they don't cover the screenshots.
for l in com.google.android.apps.nexuslauncher com.android.launcher3; do a shell pm disable-user --user 0 $l >/dev/null 2>&1 || true; done
a shell settings put global hide_error_dialogs 1
a shell settings put secure anr_show_background 0
# A clean status bar: 9:41, full battery and signal, no notifications. Sent again for every
# screen, since System UI can drop demo mode while the app restarts.
bar() {
  a shell settings put global sysui_demo_allowed 1
  a shell am broadcast -a com.android.systemui.demo -e command enter >/dev/null
  a shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941 >/dev/null
  a shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false >/dev/null
  a shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 >/dev/null
  a shell am broadcast -a com.android.systemui.demo -e command network -e mobile show -e level 4 -e datatype none >/dev/null
  a shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false >/dev/null
}
a shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null || true
mkdir -p shots
i=1
for s in home depth flat welcome welcome2 welcome3 welcome4 tour page2 page3 more moreapps depthmore sleep keys apps devices scan settings settingsheet settingsheet2 gestures privacy policy update log news power trackpad touch touchdepth live light navy review unlock unlockplus unlocktouch unlockfull unlockbasic lockcontrol locklook freesettings; do
  a shell am force-stop $PKG
  a shell pm clear $PKG >/dev/null
  a shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null || true
  a shell am start -n $PKG/.IconPebble -e shot "$s" >/dev/null
  # The software-rendered emulator is slow: wait for a first frame, then for the screen to open.
  for _ in $(seq 1 30); do a shell dumpsys window | grep -q "mCurrentFocus.*$PKG/" && break; sleep 1; done
  sleep 14
  bar
  a shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null 2>&1 || true
  sleep 1
  echo "shot $i $s"
  timeout 40 adb exec-out screencap -p > "shots/$(printf %02d $i)-$s.png"
  i=$((i+1))
done
# Turned on its side. "turned-phone" must stay upright. The other two use the "turned" shot, which
# doesn't ask to stay upright, because Android 16 ignores that on tablets: a tablet, then a
# window too short for the upright remote.
a shell settings put system accelerometer_rotation 0
turned() {
  a shell am force-stop $PKG
  a shell settings put system user_rotation 1
  a shell am start -n $PKG/.IconPebble -e shot "$2" >/dev/null
  sleep 20
  bar; sleep 1
  timeout 40 adb exec-out screencap -p > "shots/turned-$1.png"
}
turned phone home
a shell wm size 1440x2560; a shell wm density 288; sleep 4
turned tablet turned
a shell wm size reset; a shell wm density reset; sleep 4
turned short turned
a shell settings put system user_rotation 0
ls -la shots
