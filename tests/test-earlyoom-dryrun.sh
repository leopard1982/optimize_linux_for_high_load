#!/usr/bin/env bash
# Uji PEMILIHAN korban earlyoom tanpa membunuh apa pun (--dryrun, ambang dipaksa agar terpicu).
ARGS=(--dryrun -m 99 -s 100 -r 1
 --prefer '^(java|kotlin-compiler|node|chrome|chromium|brave|firefox|qemu.*|emulator.*|dockerd)$'
 --avoid '^(plasmashell|kwin_x11|kwin_wayland|Xorg|sshd|code|systemd|postgres|sddm|dbus-daemon|pipewire|wireplumber|kded6)$'
 --sort-by-rss)
out=$(timeout 5 earlyoom "${ARGS[@]}" 2>&1)
echo "$out" | grep -E 'sending|dryrun|Out of memory|process' | head -4
victim=$(echo "$out" | grep -o -E 'SIGTERM to process [0-9]+ uid [0-9]+ "[^"]+"' | head -1 | sed -E 's/.*"([^"]+)"/\1/')
echo "korban terpilih: ${victim:-<tidak ada>}"
case "$victim" in plasmashell|kwin_x11|Xorg|systemd|sddm|dbus-daemon|pipewire|kded6) echo "GAGAL: proses desktop terpilih"; exit 1;; "") echo "GAGAL: tidak ada korban (earlyoom tidak terpicu)"; exit 1;; esac
echo "LOLOS: korban bukan proses inti desktop"
