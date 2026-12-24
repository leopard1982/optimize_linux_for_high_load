#!/bin/sh
# Jalankan dengan sudo. Service latar belakang TETAP jalan, tapi kalah dari desktop saat rebutan CPU/IO.
# Hanya unit yang aktif yang diubah. Batalkan: hapus file 10-lowprio.conf lalu systemctl daemon-reload.
set -e
for u in mariadb.service postgresql@17-main.service tailscaled.service; do
  systemctl is-active --quiet "$u" || continue
  mkdir -p "/etc/systemd/system/$u.d"
  printf '[Service]\nCPUWeight=50\nIOWeight=50\n' > "/etc/systemd/system/$u.d/10-lowprio.conf"
  echo "drop-in: $u"
done
systemctl daemon-reload
for u in mariadb.service postgresql@17-main.service tailscaled.service; do
  systemctl is-active --quiet "$u" && printf '%-28s CPUWeight=%s\n' "$u" "$(systemctl show "$u" -p CPUWeight --value)"
done
