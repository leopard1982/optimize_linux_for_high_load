#!/usr/bin/env bash
# Uji rendam (soak) di BATERAI sampai kapasitas mencapai TARGET%. Siklus: beban tinggi (JVM pengganti Studio+Gradle,
# beban dalam emulator, query DB paralel) lalu beban rendah (idle, emulator tetap menyala). Sampel tiap 10 detik.
# Berhenti: kapasitas <= TARGET (REACHED), charger dicolok, suhu >= T_MAX, RAM tersedia < MEM_MIN, emulator mati, atau MAXMIN menit.
# PASSIVE=1 EMU=0: tanpa beban buatan, hanya merekam beban nyata (Zoom/Discord/Kdenlive dst.) dan menjaga batas aman.
# Pakai: [PGPASSWORD=.. MYSQL_PWD=..] TARGET=19 ./tests/soak-until.sh        Hasil: $OUT (csv), $LOG, marker $LOG.result
HERE=$(cd "$(dirname "$0")" && pwd); export PATH=$HOME/.local/bin:$PATH
TARGET=${TARGET:-19}; MAXMIN=${MAXMIN:-150}; HIGH=${HIGH:-180}; LOW=${LOW:-300}; EMU=${EMU:-1}
T_MAX=${T_MAX:-88}; MEM_MIN=${MEM_MIN:-500}; OUT=${OUT:-/tmp/soak.csv}; LOG=${LOG:-/tmp/soak.log}
SDK="${ANDROID_HOME:-$HOME/Android/Sdk}"; export ANDROID_HOME="$SDK" ANDROID_SDK_ROOT="$SDK"; export PATH=$PATH:$SDK/platform-tools
B=/sys/class/power_supply/BAT0; for h in /sys/class/hwmon/hwmon*; do [ "$(cat $h/name)" = coretemp ] && CT=$h/temp1_input; done
: > "$LOG"; log() { echo "$(date +%T) $*" | tee -a "$LOG"; }
cap() { cat $B/capacity; }; [ "$(cat $B/status)" = Discharging ] || { log "ABORT: harus Discharging"; echo "ABORT_NOT_DISCHARGING" > "$LOG.result"; exit 2; }
[ "$(cap)" -gt $((TARGET+3)) ] || { log "ABORT: kapasitas $(cap)% terlalu dekat target"; echo "ABORT_TOO_CLOSE" > "$LOG.result"; exit 2; }
echo "t_s,fase,bat_pct,status,daya_W,energi_uWh,cpu_C,mem_avail_MB,psi_mem10,psi_cpu10,load1" > "$OUT"
PHASE=start; T0=$(date +%s); E0=$(cat $B/energy_now); P0=$(cap)
sample() { echo "$(( $(date +%s)-T0 )),$PHASE,$(cap),$(cat $B/status),$(awk '{printf "%.2f",$1/1e6}' $B/power_now),$(cat $B/energy_now),$(( $(cat $CT)/1000 )),$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo),$(awk '/^some/{sub("avg10=","",$2);print $2}' /proc/pressure/memory),$(awk '/^some/{sub("avg10=","",$2);print $2}' /proc/pressure/cpu),$(cut -d' ' -f1 /proc/loadavg)" >> "$OUT"; }
STOP=""; EPID=""
check() { sample; local c=$(cap) t=$(( $(cat $CT)/1000 )) m=$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo)
  [ "$c" -le "$TARGET" ] && STOP="REACHED"
  [ "$(cat $B/status)" != Discharging ] && STOP="CHARGER (status $(cat $B/status))"
  [ "$(awk '/^some/{sub("avg10=","",$2);print int($2)}' /proc/pressure/memory)" -ge "${PSI_MAX:-40}" ] && STOP="GUARD PSI memori"
  [ "$t" -ge "$T_MAX" ] && STOP="GUARD suhu ${t}C"; [ "$m" -lt "$MEM_MIN" ] && STOP="GUARD RAM ${m}MB"
  [ $(( ($(date +%s)-T0)/60 )) -ge "$MAXMIN" ] && STOP="BATAS WAKTU ${MAXMIN}m"
  [ -n "$EPID" ] && ! kill -0 $EPID 2>/dev/null && STOP="EMULATOR MATI"; }
cleanup() { pkill -x -u $(id -u) yes 2>/dev/null; for p in $JV; do kill $p 2>/dev/null; done; [ -n "$EPID" ] && { adb emu kill >/dev/null 2>&1; sleep 3; kill $EPID 2>/dev/null; }; }
trap 'cleanup' EXIT
JV=""
if [ "$EMU" = 1 ]; then
  AVD=hl_test; dev-heavy "$SDK/emulator/emulator" -avd $AVD -no-snapshot -no-audio -no-boot-anim -gpu auto > /tmp/soak-emu.log 2>&1 & EPID=$!
  PHASE=boot; log "emulator boot..."; until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do check; [ -n "$STOP" ] && break; sleep 3; [ $(( $(date +%s)-T0 )) -gt 400 ] && STOP="BOOT LAMA"; done
fi
run_phase() { # nama detik
  PHASE=$1; local end=$(( $(date +%s)+$2 )); log "fase $1 ($2s) bat=$(cap)%"
  while [ $(date +%s) -lt $end ] && [ -z "$STOP" ]; do check; sleep 10; done; }
cycle=0
while [ -z "$STOP" ]; do
  cycle=$((cycle+1)); log "== siklus $cycle: bat=$(cap)%"
  if [ "${PASSIVE:-0}" = 1 ]; then run_phase "nyata" 600; continue; fi   # mode pasif: hanya merekam beban aplikasi nyata
  JV=""; dev-heavy java -Xmx2300m "$HERE/Hog.java" ${HOG1:-1800} 1 $HIGH >/dev/null 2>&1 & JV="$JV $!"
  dev-heavy java -Xmx1800m "$HERE/Hog.java" ${HOG2:-1300} 2 $HIGH >/dev/null 2>&1 & JV="$JV $!"
  [ "$EMU" = 1 ] && adb shell "timeout $HIGH sh -c 'while :; do :; done' & timeout $HIGH sh -c 'while :; do :; done'" >/dev/null 2>&1 &
  if [ -n "$PGPASSWORD$MYSQL_PWD" ]; then "$HERE/db-load.sh" >> "$LOG" 2>&1 & JV="$JV $!"; fi
  run_phase "tinggi" $HIGH; for p in $JV; do kill $p 2>/dev/null; done; wait 2>/dev/null
  [ -n "$STOP" ] && break
  run_phase "rendah" $LOW
done
cleanup; trap - EXIT
log "BERHENTI: $STOP | bat $P0% -> $(cap)% dalam $(( ($(date +%s)-T0)/60 )) menit"
echo "$STOP" > "$LOG.result"
python3 -I - "$OUT" <<'PY' | tee -a "$LOG"
import sys,csv,statistics as st
r=list(csv.DictReader(open(sys.argv[1])))
for ph in ("boot","tinggi","rendah","nyata"):
    x=[q for q in r if q["fase"]==ph]
    if len(x)<2: continue
    w=[float(q["daya_W"]) for q in x]; dt=int(x[-1]["t_s"])-int(x[0]["t_s"]); de=int(x[0]["energi_uWh"])-int(x[-1]["energi_uWh"])
    print(f"  fase {ph:<7} {len(x):3d} sampel | daya median {st.median(w):5.1f} W puncak {max(w):5.1f} W | dari selisih energi {de*0.0036/max(dt,1):5.2f} W | suhu maks {max(int(q['cpu_C']) for q in x)}C | RAM min {min(int(q['mem_avail_MB']) for q in x)}MB | PSI mem maks {max(float(q['psi_mem10']) for q in x):.1f}")
tot=int(r[-1]["t_s"]); print(f"  total {tot//60} menit, baterai {r[0]['bat_pct']}% -> {r[-1]['bat_pct']}%, rata-rata {(int(r[0]['bat_pct'])-int(r[-1]['bat_pct']))/max(tot/60,0.01):.2f} %/menit")
PY
[ "$STOP" = REACHED ]
