#!/usr/bin/env bash
# Uji penjadwalan sungguhan (butuh install.sh sudah dijalankan). Membebani semua thread ±35 detik.
fail=0; ok() { echo "  ok   $1"; }; bad() { echo "  GAGAL $1"; fail=1; }
CG=/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service
# 1) dev-heavy memasukkan proses ke devbuild.slice dengan bobot 50
w=$(systemctl --user show devbuild.slice -p CPUWeight --value)
[ "$w" = 50 ] && ok "devbuild.slice CPUWeight=50" || bad "CPUWeight=$w"
inside=$(dev-heavy cat /proc/self/cgroup); echo "$inside" | grep -q 'devbuild.slice' && ok "dev-heavy -> $(echo "$inside" | sed 's|.*/||')" || bad "tidak di devbuild.slice: $inside"
mh=$(DEV_MEMHIGH=3G dev-heavy bash -c 'cat /sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup)/memory.high'); [ "$mh" = 3221225472 ] && ok "DEV_MEMHIGH=3G diterapkan" || bad "memory.high=$mh"
# 2) pembagian CPU saat rebutan: 4 beban di desktop (bobot 100) vs 4 beban di devbuild (bobot 50)
systemd-run --user --scope --quiet --slice=app.slice --unit=hog-desktop -- bash -c 'for i in 1 2 3 4; do timeout 22 yes >/dev/null & done; wait' &
systemd-run --user --scope --quiet --slice=devbuild.slice --unit=hog-build -- bash -c 'for i in 1 2 3 4; do timeout 22 yes >/dev/null & done; wait' &
sleep 4
rd() { awk '/usage_usec/{print $2}' "$1/cpu.stat"; }
A=$CG/app.slice/hog-desktop.scope; B=$CG/devbuild.slice/hog-build.scope
a0=$(rd $A); b0=$(rd $B); sleep 14; a1=$(rd $A); b1=$(rd $B)
wait
da=$((a1-a0)); db=$((b1-b0)); pct=$(( 100*db/(da+db) ))
echo "  info CPU desktop=$((da/1000000))s build=$((db/1000000))s dalam 14s -> build mendapat ${pct}% (ideal 33%)"
[ "$pct" -ge 25 ] && [ "$pct" -le 42 ] && ok "pembagian sesuai bobot 100:50 (25-42%)" || bad "pembagian di luar harapan: ${pct}%"
[ $fail = 0 ] && echo "SEMUA LOLOS" || { echo "ADA YANG GAGAL"; exit 1; }
