#!/usr/bin/env bash
# Uji gradle-tune dan studio-tune di folder sementara (tidak menyentuh pengaturan asli).
D=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); fail=0
ok() { echo "  ok   $1"; }; bad() { echo "  GAGAL $1"; fail=1; }
export GRADLE_USER_HOME="$T/gradle"; mkdir -p "$GRADLE_USER_HOME"
printf 'org.gradle.daemon=true\nmy.custom=1' > "$GRADLE_USER_HOME/gradle.properties"   # tanpa newline akhir, sengaja
"$D/bin/gradle-tune" >/dev/null; "$D/bin/gradle-tune" >/dev/null                     # dua kali: harus idempoten
F="$GRADLE_USER_HOME/gradle.properties"
[ "$(grep -c '>>> optimize_linux_for_high_load' "$F")" = 1 ] && ok "gradle: satu blok setelah dua kali pasang" || bad "gradle: blok ganda"
grep -q '^my.custom=1$' "$F" && grep -q '^org.gradle.daemon=true$' "$F" && ok "gradle: isi pengguna utuh" || bad "gradle: isi pengguna rusak"
grep -q '^org.gradle.workers.max=2$' "$F" && ok "gradle: nilai terpasang" || bad "gradle: nilai hilang"
"$D/bin/gradle-tune" --remove >/dev/null
! grep -q 'optimize_linux' "$F" && grep -q '^my.custom=1$' "$F" && ok "gradle: --remove bersih, isi pengguna tetap" || bad "gradle: --remove"
cmp -s <(printf 'org.gradle.daemon=true\nmy.custom=1\n') "$F" && ok "gradle: file kembali identik (+newline akhir)" || bad "gradle: file tidak kembali identik"
export STUDIO_CONFIG_ROOT="$T/google"
out=$("$D/bin/studio-tune"); echo "$out" | grep -q 'belum pernah dijalankan' && ok "studio: tanpa folder -> pesan ramah, exit 0" || bad "studio: tanpa folder"
mkdir -p "$T/google/AndroidStudio2025.1" "$T/google/AndroidStudio2024.3"; echo '-Dmine=1' > "$T/google/AndroidStudio2025.1/studio.vmoptions"
"$D/bin/studio-tune" >/dev/null; "$D/bin/studio-tune" >/dev/null
V="$T/google/AndroidStudio2025.1/studio.vmoptions"
[ "$(grep -c '>>> optimize_linux' "$V")" = 1 ] && grep -q '^-Dmine=1$' "$V" && grep -q '^-Xmx2048m$' "$V" && ok "studio: idempoten, isi pengguna utuh" || bad "studio: pasang"
[ -f "$T/google/AndroidStudio2024.3/studio.vmoptions" ] && ok "studio: semua versi disetel" || bad "studio: versi kedua"
"$D/bin/studio-tune" --remove >/dev/null; ! grep -q optimize_linux "$V" && grep -q '^-Dmine=1$' "$V" && ok "studio: --remove bersih" || bad "studio: --remove"
rm -rf "$T"; [ $fail = 0 ] && echo "SEMUA LOLOS" || { echo "ADA YANG GAGAL"; exit 1; }
