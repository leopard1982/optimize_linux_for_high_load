#!/usr/bin/env bash
# Ukur tarikan daya baterai (rata-rata dan puncak) saat idle dan beban tinggi, dengan/tanpa pembatas.
# Wajib Discharging. Beban: 4 thread di devbuild.slice selama ${LOAD:-30}s per skenario.
B=/sys/class/power_supply/BAT0; LOAD=${LOAD:-30}
[ "$(cat $B/status)" = Discharging ] || { echo "Cabut charger dulu."; exit 2; }
for h in /sys/class/hwmon/hwmon*; do [ "$(cat $h/name)" = coretemp ] && CT=$h/temp1_input; done
measure() { # label detik
  local s=0 n=0 mx=0 tmax=0 v yes_n=0 ys=0
  for i in $(seq 1 $2); do v=$(cat $B/power_now); s=$((s+v)); n=$((n+1)); [ $v -gt $mx ] && mx=$v
    t=$(( $(cat $CT)/1000 )); [ $t -gt $tmax ] && tmax=$t
    yes_n=$(pgrep -xc yes); [ "$yes_n" -gt "$ys" ] && ys=$yes_n; sleep 1; done
  awk -v y=$ys -v l="$1" -v s=$s -v n=$n -v mx=$mx -v t=$tmax 'BEGIN{printf "%-34s rata-rata %5.2f W | PUNCAK %5.2f W | suhu maks %dC | beban(yes) maks %d\n", l, s/n/1e6, mx/1e6, t, y}'
}
load() { for i in 1 2 3 4; do timeout $((LOAD+2)) dev-heavy yes > /dev/null & done; }
battery-profile apply-ac; sleep 3
measure "idle, tanpa pembatas" 20
battery-profile apply-bat; sleep 3
measure "idle, dengan pembatas" 20
battery-profile apply-ac; sleep 2; load; sleep 3; measure "BEBAN 4 thread, tanpa pembatas" $LOAD; wait
sleep 8
battery-profile apply-bat; sleep 2; load; sleep 3; measure "BEBAN 4 thread, dengan pembatas" $LOAD; wait
battery-profile apply-bat   # biarkan pembatas aktif (kondisi baterai)
