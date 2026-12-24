#!/usr/bin/env bash
# Uji emulator Android dengan pengaman: berhenti otomatis bila suhu/memori berbahaya.
# Butuh: SDK di $ANDROID_HOME (default ~/Android/Sdk) dengan paket "emulator" dan system image android-34 google_apis x86_64.
# Berjalan di AC saja (ALLOW_BATTERY=1 untuk memaksa). Hasil ringkas dicetak di akhir; data mentah di $OUT.
SDK="${ANDROID_HOME:-$HOME/Android/Sdk}"; export ANDROID_HOME="$SDK" ANDROID_SDK_ROOT="$SDK"
EMU="$SDK/emulator/emulator"; AVD=hl_test; IMG="system-images;android-34;google_apis;x86_64"
OUT="${OUT:-/tmp/emulator-test.csv}"; T_MAX=${T_MAX:-88}; MEM_MIN=${MEM_MIN:-600}; PSI_MAX=${PSI_MAX:-40}
BOOT_TIMEOUT=${BOOT_TIMEOUT:-300}; IDLE=${IDLE:-45}; STRESS=${STRESS:-60}
[ -x "$EMU" ] || { echo "emulator belum terpasang: sdkmanager \"emulator\" \"$IMG\""; exit 2; }
if [ "$(cat /sys/class/power_supply/ADP0/online 2>/dev/null)" != 1 ] && [ -z "$ALLOW_BATTERY" ]; then
  echo "Menolak berjalan di baterai (colok charger, atau ALLOW_BATTERY=1)."; exit 2; fi
for h in /sys/class/hwmon/hwmon*; do [ "$(cat $h/name)" = coretemp ] && CT=$h/temp1_input; done
sample() { echo "$(date +%T),$(( $(cat $CT)/1000 )),$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo),$(awk '/^some/{sub("avg10=","",$2);print $2}' /proc/pressure/memory),$(awk '/^some/{sub("avg10=","",$2);print $2}' /proc/pressure/cpu),$(cat /sys/devices/system/cpu/intel_pstate/max_perf_pct),$(awk '{s+=$1} END{printf "%d", s/NR/1000}' /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq),$1"; }
echo "waktu,cpu_C,mem_avail_MB,psi_mem10,psi_cpu10,batas_pct,frek_MHz,fase" > "$OUT"
sync
if ! "$SDK/cmdline-tools/latest/bin/avdmanager" list avd 2>/dev/null | grep -q "Name: $AVD"; then
  echo no | "$SDK/cmdline-tools/latest/bin/avdmanager" create avd -n $AVD -k "$IMG" -d pixel_5 >/dev/null 2>&1 || { echo "gagal membuat AVD"; exit 2; }
  C="$HOME/.android/avd/$AVD.avd/config.ini"
  sed -i -E 's/^hw.ramSize=.*/hw.ramSize=2048/; s/^hw.cpu.ncore=.*/hw.cpu.ncore=2/' "$C"
  grep -q '^hw.ramSize=' "$C" || echo 'hw.ramSize=2048' >> "$C"; grep -q '^hw.cpu.ncore=' "$C" || echo 'hw.cpu.ncore=2' >> "$C"
fi
HERE=$(cd "$(dirname "$0")" && pwd)
CHROME_PID=$(pgrep -xo chrome); CHROME0=$(pgrep -xc chrome); echo "Chrome sebelum uji: pid=${CHROME_PID:-tidak jalan}, ${CHROME0} proses"
LOG=/tmp/emulator-run.log; ABORT=""
dev-heavy "$EMU" -avd $AVD -no-snapshot -no-audio -no-boot-anim -gpu auto > $LOG 2>&1 &
EPID=$!; t0=$(date +%s); phase=boot; booted=""
guard() { # sample + pengaman; set ABORT bila berbahaya
  local line; line=$(sample "$phase"); echo "$line" >> "$OUT"
  IFS=, read -r _ t m pm pc _ _ _ <<< "$line"
  if [ "$t" -ge "$T_MAX" ]; then ABORT="suhu ${t}C >= $T_MAX"; fi
  if [ "$(cat /sys/class/power_supply/BAT0/status)" = Discharging ] && [ "$(cat /sys/class/power_supply/BAT0/capacity)" -le "${BAT_MIN:-30}" ]; then ABORT="baterai <= ${BAT_MIN:-30}%"; fi
  if [ "$m" -lt "$MEM_MIN" ]; then ABORT="memori tersedia ${m}MB < $MEM_MIN"; fi
  if awk "BEGIN{exit !($pm >= $PSI_MAX)}"; then ABORT="tekanan memori ${pm} >= $PSI_MAX"; fi
}
abort_now() { echo "!! PENGAMAN: $ABORT -> emulator dihentikan"; adb emu kill >/dev/null 2>&1; kill $EPID 2>/dev/null; sleep 2; pkill -x qemu-system-x86_64 2>/dev/null; summary; exit 3; }
summary() { awk -F, 'NR>1{if($2>mt)mt=$2; if(mm==""||$3<mm)mm=$3; if($4>mp)mp=$4; if($5>mc)mc=$5} END{printf "RINGKASAN: suhu puncak %dC | memori tersedia terendah %dMB | PSI memori puncak %.1f | PSI cpu puncak %.1f\n", mt,mm,mp,mc}' "$OUT"; }
echo "menunggu boot (maks ${BOOT_TIMEOUT}s)..."
until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do
  guard; [ -n "$ABORT" ] && abort_now
  kill -0 $EPID 2>/dev/null || { echo "emulator berhenti sendiri. 10 baris terakhir log:"; tail -10 $LOG; summary; exit 4; }
  [ $(( $(date +%s)-t0 )) -ge $BOOT_TIMEOUT ] && { ABORT="boot melebihi ${BOOT_TIMEOUT}s"; abort_now; }
  sleep 3
done
echo "boot selesai dalam $(( $(date +%s)-t0 )) detik"
phase=idle; python3 -I "$HERE/jitter.py" $IDLE "idle,emulator menyala" > /tmp/jitter-idle.txt &
JP1=$!
for i in $(seq 1 $((IDLE/3))); do guard; [ -n "$ABORT" ] && abort_now; sleep 3; done; wait $JP1; cat /tmp/jitter-idle.txt
phase=stress; echo "beban dalam emulator ${STRESS}s (2 core)..."
dev-heavy java -Xmx2300m "$HERE/Hog.java" 1800 1 $STRESS >/dev/null 2>&1 &   # pengganti Android Studio (1,8 GB resident)
dev-heavy java -Xmx1800m "$HERE/Hog.java" 1300 2 $STRESS >/dev/null 2>&1 &   # pengganti Gradle+Kotlin (1,3 GB, 2 thread)
python3 -I "$HERE/jitter.py" $((STRESS-5)) "beban penuh" > /tmp/jitter-stress.txt &
JP2=$!
adb shell "timeout $STRESS sh -c 'while :; do :; done' & timeout $STRESS sh -c 'while :; do :; done'" >/dev/null 2>&1 &
for i in $(seq 1 $((STRESS/3+2))); do guard; [ -n "$ABORT" ] && abort_now; sleep 3; done
phase=after; for i in 1 2 3 4; do guard; sleep 3; done; wait $JP2; cat /tmp/jitter-stress.txt
adb emu kill >/dev/null 2>&1; sleep 3; kill $EPID 2>/dev/null
summary
CHROME1=$(pgrep -xc chrome)
if [ -n "$CHROME_PID" ] && kill -0 "$CHROME_PID" 2>/dev/null; then echo "Chrome: proses utama $CHROME_PID masih hidup ($CHROME0 -> $CHROME1 proses)"; else echo "GAGAL: Chrome utama mati selama uji"; exit 5; fi
echo "LOLOS: emulator boot, bebani bersama Chrome, dan berhenti tanpa pengaman terpicu"
