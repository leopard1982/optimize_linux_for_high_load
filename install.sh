#!/usr/bin/env bash
# Pasang semuanya di level user (tanpa sudo).
set -e
D=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user"
install -m 755 "$D"/bin/* "$HOME/.local/bin/"
install -m 644 "$D"/systemd/* "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now crash-recorder.service
"$HOME/.local/bin/gradle-tune"
"$HOME/.local/bin/studio-tune"
echo "OK. Pakai: dev-heavy <perintah>. Rekaman: ~/.local/share/crashlog/"
