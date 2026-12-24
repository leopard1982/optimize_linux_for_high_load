#!/usr/bin/env bash
# Pasang semuanya di level user (tanpa sudo).
set -e
D=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user"
install -m 755 "$D"/bin/* "$HOME/.local/bin/"
for f in "$D"/systemd/*.service "$D"/systemd/*.slice; do install -m 644 "$f" "$HOME/.config/systemd/user/"; done
for d in "$D"/systemd/*.d; do mkdir -p "$HOME/.config/systemd/user/$(basename "$d")"; cp "$d"/*.conf "$HOME/.config/systemd/user/$(basename "$d")/"; done
systemctl --user daemon-reload
# terapkan langsung ke unit yang sedang berjalan (tanpa restart)
systemctl --user set-property --runtime devbuild.slice MemoryHigh=7G 2>/dev/null || true
systemctl --user set-property --runtime plasma-plasmashell.service MemoryLow=700M 2>/dev/null || true
systemctl --user set-property --runtime plasma-kwin_x11.service MemoryLow=300M 2>/dev/null || true
for u in $(systemctl --user list-units --plain --no-legend 'app-com.google.Chrome-*.scope' | awk '{print $1}'); do systemctl --user set-property --runtime "$u" MemoryHigh=2500M; done
systemctl --user enable crash-recorder.service && systemctl --user restart crash-recorder.service
systemctl --user enable battery-profile.service && systemctl --user restart battery-profile.service
"$HOME/.local/bin/gradle-tune"
"$HOME/.local/bin/studio-tune"
echo "OK. Pakai: dev-heavy <perintah>. Rekaman: ~/.local/share/crashlog/"
