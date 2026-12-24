#!/usr/bin/env bash
systemctl --user disable --now crash-recorder.service 2>/dev/null
"$HOME/.local/bin/gradle-tune" --remove 2>/dev/null; "$HOME/.local/bin/studio-tune" --remove 2>/dev/null
rm -f "$HOME/.local/bin/"{dev-heavy,gradle-tune,studio-tune,crash-recorder} \
      "$HOME/.config/systemd/user/"{devbuild.slice,crash-recorder.service}
systemctl --user daemon-reload; echo "dicopot (rekaman di ~/.local/share/crashlog dibiarkan)"
