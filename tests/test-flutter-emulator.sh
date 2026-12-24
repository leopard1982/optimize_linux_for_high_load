#!/usr/bin/env bash
# Uji gabungan NYATA: emulator Android + build Flutter release (Gradle sungguhan) bersamaan, dipantau paralel.
# Build berjalan di SALINAN proyek (argumen 1) di folder kerja, proyek asli tidak disentuh.
# Pengaman (menghentikan build & emulator): RAM tersedia < MEM_MIN, PSI memori >= PSI_MAX, suhu >= T_MAX, baterai <= BAT_MIN, charger berubah.
# Pakai: tests/test-flutter-emulator.sh /jalur/proyek [folder_kerja]
SRC=$1; WORK=${2:-/tmp/flutter-test}; MEM_MIN=${MEM_MIN:-400}; PSI_MAX=${PSI_MAX:-50}; T_MAX=${T_MAX:-88}; BAT_MIN=${BAT_MIN:-25}
export PATH=$HOME/.local/bin:$HOME/opt/flutter/bin:$PATH ANDROID_HOME=$HOME/Android/Sdk ANDROID_SDK_ROOT=$HOME/Android/Sdk; export PATH=$PATH:$ANDROID_HOME/platform-tools
B=/sys/class/power_supply/BAT0; for h in /sys/class/hwmon/hwmon*; do [ "$(cat $h/name)" = coretemp ] && CT=$h/temp1_input; done
rm -rf "$WORK"; mkdir -p "$WORK"; P="$WORK/app"; cp -r "$SRC" "$P"; rm -rf "$P/build" "$P/android/.gradle"; touch "$WORK/.marker"
LOG="$WORK/run.log"; CSV="$WORK/samples.csv"; echo "t,fase,bat,daya_W,cpu_C,mem_avail,swap_used,psi_mem,psi_cpu,load" > $CSV
STATUS0=$(cat $B/status); T0=$(date +%s); PH=boot; ABORT=""
S() { echo "$(( $(date +%s)-T0 )),$PH,$(cat $B/capacity),$(awk '{printf "%.1f",$1/1e6}' $B/power_now),$(( $(cat $CT)/1000 )),$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo),$(free -m|awk '/Swap/{print $3}'),$(awk '/^some/{sub("avg10=","",$2);print $2}' /proc/pressure/memory),$(awk '/^some/{sub("avg10=","",$2);print $2}' /proc/pressure/cpu),$(cut -d' ' -f1 /proc/loadavg)" >> $CSV; }
guard() { S; local m=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo) p=$(awk '/^some/{sub("avg10=","",$2);print int($2)}' /proc/pressure/memory) t=$(( $(cat $CT)/1000 )) c=$(cat $B/capacity)
  [ "$m" -lt $MEM_MIN ] && ABORT="RAM ${m}MB"; [ "$p" -ge $PSI_MAX ] && ABORT="PSI memori $p"; [ "$t" -ge $T_MAX ] && ABORT="suhu ${t}C"
  [ "$(cat $B/status)" != "$STATUS0" ] && ABORT="sumber daya berubah"; [ "$STATUS0" = Discharging ] && [ "$c" -le $BAT_MIN ] && ABORT="baterai ${c}%"; }
stopall() { systemctl --user stop flutter-test.scope 2>/dev/null; adb emu kill >/dev/null 2>&1; sleep 3; kill $EPID 2>/dev/null; }
trap stopall EXIT
echo "mulai $(date +%T) bat=$(cat $B/capacity)% $STATUS0 RAM tersedia $(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)MB" | tee $LOG
dev-heavy "$ANDROID_HOME/emulator/emulator" -avd hl_test -no-snapshot -no-audio -no-boot-anim -gpu auto > $WORK/emu.log 2>&1 & EPID=$!
until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do guard; [ -n "$ABORT" ] && break; kill -0 $EPID 2>/dev/null || { ABORT="emulator mati"; break; }; sleep 3; [ $(( $(date +%s)-T0 )) -gt 300 ] && { ABORT="boot >300s"; break; }; done
BOOT=$(( $(date +%s)-T0 )); echo "emulator siap setelah ${BOOT}s ${ABORT:+(ABORT: $ABORT)}" | tee -a $LOG
if [ -z "$ABORT" ]; then
  PH=build; BT=$(date +%s)
  ( cd "$P" && systemd-run --user --scope --unit=flutter-test --collect --slice=devbuild.slice -p CPUQuota=200% -p MemoryHigh=4500M -p MemoryMax=6G -p MemorySwapMax=4G \
      nice -n 5 ionice -c2 -n6 sh -c 'flutter pub get --offline && flutter build apk --release --target-platform android-arm64 --no-pub' > $WORK/build.log 2>&1; echo "build_exit=$?" >> $WORK/build.log ) &
  until grep -q '^build_exit=' $WORK/build.log 2>/dev/null; do guard; [ -n "$ABORT" ] && { echo "ABORT: $ABORT -> menghentikan build" | tee -a $LOG; stopall; break; }; sleep 3; done
  echo "build selesai dalam $(( $(date +%s)-BT ))s: $(grep '^build_exit=' $WORK/build.log) ${ABORT:+(ABORT: $ABORT)}" | tee -a $LOG
  PH=sesudah; for i in 1 2 3 4 5; do guard; sleep 3; done
fi
echo "emulator masih hidup di akhir: $(kill -0 $EPID 2>/dev/null && echo ya || echo tidak)" | tee -a $LOG
python3 -I - "$CSV" <<'PY' | tee -a $LOG
import sys,csv,statistics as st
r=list(csv.DictReader(open(sys.argv[1])))
for ph in ("boot","build","sesudah"):
    x=[q for q in r if q["fase"]==ph]
    if not x: continue
    f=lambda k:[float(q[k]) for q in x]
    print(f"  fase {ph:<8} {len(x):3d} sampel | daya median {st.median(f('daya_W')):.1f} W puncak {max(f('daya_W')):.1f} W | suhu maks {max(f('cpu_C')):.0f}C | RAM min {min(f('mem_avail')):.0f}MB | swap {min(f('swap_used')):.0f}->{max(f('swap_used')):.0f}MB | PSI mem maks {max(f('psi_mem')):.1f} cpu maks {max(f('psi_cpu')):.1f} | load maks {max(f('load')):.1f}")
print(f"  baterai {r[0]['bat']}% -> {r[-1]['bat']}% dalam {int(r[-1]['t'])//60} menit {int(r[-1]['t'])%60} dtk")
PY
