#!/usr/bin/env bash
# APK sandbox loop: runs on the Actions runner next to the emulator.
# Boots the emulator, installs apk/app.apk, launches it, then serves commands from
# branch "apk" of this repo (cmd/<id>.txt -> results/<id>/).
# Holds only the runner's own GITHUB_TOKEN.
set -u
BR=${APK_BRANCH:-apk}
REPO=${GITHUB_REPOSITORY:-blacklotusdev8/blacklotus_live_runner}
TOK=${GH_TOKEN:?GH_TOKEN missing}
URL="https://x-access-token:${TOK}@github.com/${REPO}.git"
R=/tmp/relay; rm -rf $R; mkdir -p $R/in $R/out $R/pub
mask() { sed "s/${TOK}/***/g"; }
START=$(date +%s)
log() { echo "$(date -u +%T) $*"; }

# ---------- control branch ----------
C=$R/clone; mkdir -p $C; cd $C
git init -q; git config user.name apk-runner; git config user.email apk-runner@users.noreply.github.com
if git fetch -q "$URL" "$BR" 2>/dev/null; then
  git checkout -q -B "$BR" FETCH_HEAD
else
  git checkout -q --orphan "$BR"
  printf 'apk sandbox control branch\n' > README.md
  git add -A; git commit -qm "apk session start"; git push -q -f "$URL" "HEAD:$BR" 2>&1 | mask
fi
write_session() {
  printf '{"run_id":"%s","started":"%s","ready":%s}\n' "${RUN_ID:-0}" "$(date -u +%FT%TZ)" "$1" > session.json
  git add -A; git commit -qm "session ${RUN_ID:-0} ready=$1"
  for i in 1 2 3; do git push -q "$URL" "HEAD:$BR" 2>/dev/null && return 0; git fetch -q "$URL" "$BR" && git reset -q --hard FETCH_HEAD; sleep 2; done
  return 1
}
write_session false

# ---------- emulator ----------
timeout 300 adb wait-for-device
timeout 420 adb shell 'while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2; done'
adb shell settings put global hide_error_dialogs 1 2>/dev/null
for ime in $(adb shell ime list -s | tr -d '\r'); do adb shell ime disable "$ime" >/dev/null 2>&1; done
adb logcat -c 2>/dev/null || true

ls -la apk/app.apk || { log "no apk/app.apk"; }
timeout 900 adb install -r -t apk/app.apk 2>&1 | tail -5
PKG=${APK_PACKAGE:-}
case "$PKG" in *[!a-zA-Z0-9_.]*) echo "apk_package must be [a-zA-Z0-9_.]+"; exit 2;; esac
if [ -z "$PKG" ]; then PKG=$(aapt2 dump packagename apk/app.apk 2>/dev/null | tr -d '\r'); fi
if [ -z "$PKG" ]; then PKG=$(adb shell pm list packages -3 | head -1 | sed 's/package://' | tr -d '\r'); fi
case "$PKG" in *[!a-zA-Z0-9_.]*) echo "detected package name looks wrong: $PKG"; exit 2;; esac
log "package: $PKG"
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS 2>/dev/null
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
log "launched"

# geometry for tap (permille of the landscape screenshot)
size=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1); W=${size%x*}; H=${size#*x}
if [ "$H" -gt "$W" ]; then T=$W; W=$H; H=$T; fi
log "screen ${W}x${H}"

nodlg() { adb shell dumpsys window 2>/dev/null | grep -qi "not responding\|isn't responding" && { adb shell input tap 352 220; sleep 1; }; }
tap() { adb shell input tap $(( W * $1 / 1000 )) $(( H * $2 / 1000 )); }
shot() { nodlg; adb exec-out screencap -p > "$O/$1.png"; echo "saved $1.png"; }

run_cmd() {
  line=$1; O=$2
  c=${line%% *}; rest=""
  [ "$line" != "$c" ] && rest=${line#* }
  rest=$(printf %s "$rest" | sed 's/^ *//; s/ *$//')
  case $c in
    tap) set -- $rest; tap "$1" "$2";;
    px) set -- $rest; adb shell input tap "$1" "$2";;
    swipe) set -- $rest; adb shell input swipe $((W*$1/1000)) $((H*$2/1000)) $((W*$3/1000)) $((H*$4/1000)) "${5:-300}";;
    key) adb shell input keyevent "$rest";;
    text) adb shell input text "$(printf %s "$rest" | sed 's/ /%s/g')";;
    shot) n=${rest:-screen}; shot "$n";;
    pull) adb pull "$rest" "$O/$(basename "$rest")" 2>&1 | tail -2;;
    adb) adb shell "$rest";;
    logcat) adb logcat -d -t "${rest:-300}" > "$O/logcat.txt"; echo "saved logcat.txt";;
    install) adb install -r -t "$rest" 2>&1 | tail -3;;
    launch) adb shell monkey -p "${rest:-$PKG}" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; echo launched;;
    sleep) sleep "$rest";;
    status) echo "pid=$(adb shell pidof "$PKG" | tr -d '\r')"; adb shell dumpsys activity top 2>/dev/null | grep -m3 'ACTIVITY\|mResumed' | tr -d '\r';;
    *) echo "unknown command: $c";;
  esac
}

write_session true
log "ready, waiting for commands on branch $BR"
LASTHB=0
while true; do
  now=$(date +%s); el=$((now-START))
  git fetch -q "$URL" "$BR" 2>/dev/null && git reset -q --hard FETCH_HEAD
  ids=""; changed=0
  for f in $(ls cmd/*.txt 2>/dev/null | sort); do
    id=$(basename "$f" .txt)
    [ -e results/$id/done ] && continue
    O=$R/out/$id; mkdir -p "$O"
    while IFS= read -r line || [ -n "$line" ]; do
      [ -z "$line" ] && continue
      echo "> $line" >> "$O/out.txt"
      run_cmd "$line" "$O" < /dev/null >> "$O/out.txt" 2>&1
    done < "$f"
    touch "$O/done"
  done
  for d in $R/out/*/; do
    [ -f "$d/done" ] || continue; id=$(basename "$d"); [ -e $R/pub/$id ] && continue
    mkdir -p results/$id; cp -r "$d". results/$id/; ids="$ids $id"; changed=1
  done
  if [ $changed = 0 ] && [ $((now-LASTHB)) -ge 120 ]; then
    printf '{"run_id":"%s","ts":"%s","elapsed_s":%s}\n' "${RUN_ID:-0}" "$(date -u +%FT%TZ)" "$el" > status.json
    changed=1; LASTHB=$now
  fi
  if [ $changed = 1 ]; then
    git add -A; git diff --cached --quiet || git commit -qm "results$ids"
    if git push -q "$URL" "HEAD:$BR" 2>/dev/null; then for id in $ids; do touch $R/pub/$id; done; fi
  fi
  [ $el -ge 19800 ] && { log "time limit"; exit 0; }
  sleep 3
done
