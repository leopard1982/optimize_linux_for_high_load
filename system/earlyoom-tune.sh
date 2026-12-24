#!/bin/sh
# Jalankan dengan sudo. Mengubah ambang earlyoom agar bertindak SEBELUM swap disk dipakai berat (penyebab hang).
# -s 70 = bertindak bila swap kosong <= 70%, yaitu setelah ±7 GB terpakai (zram penuh), bukan 21 GB.
set -e
F=/etc/default/earlyoom
[ -f $F.bak-before-tune ] || cp $F $F.bak-before-tune
cat > $F <<'CONF'
# Dikelola oleh optimize_linux_for_high_load (system/earlyoom-tune.sh)
EARLYOOM_ARGS="-m 8 -s 70 -p \
--prefer '^(java|kotlin-compiler|node|chrome|chromium|brave|firefox|qemu.*|emulator.*|dockerd)$' \
--avoid '^(plasmashell|kwin_x11|kwin_wayland|Xorg|sshd|code|systemd|postgres|sddm|dbus-daemon|pipewire|wireplumber|kded6)$' \
--sort-by-rss -r 60"
CONF
systemctl restart earlyoom
sleep 1; systemctl is-active earlyoom
echo "OK. Kembalikan: sudo cp $F.bak-before-tune $F && sudo systemctl restart earlyoom"
