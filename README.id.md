[English](README.md) · **Bahasa Indonesia**

# optimize_linux_for_high_load

Peralatan level user (tanpa `sudo`) untuk laptop Debian/KDE yang harus menjalankan beban berat (Android Studio, Gradle, emulator)
sambil menjaga desktop tetap responsif, dingin, dan stabil. Pelengkap
[fixing_apt_plasma](https://github.com/leopard1982/fixing_apt_plasma) (hook apt, pengawas plasmashell, pengendali suhu `cool-guard`).

## Isi

| Bagian | Fungsi |
|---|---|
| `systemd/devbuild.slice` | cgroup untuk pekerjaan berat: `CPUWeight=50` (desktop 100), `IOWeight=50`, batas lunak `MemoryHigh=6G`. Memakai bobot, bukan kuota: saat desktop menganggur build memakai semua core; saat desktop sibuk, desktop menang. Melewati batas lunak memori, proses diperlambat dan dipindah ke swap/zram, bukan dibunuh. |
| `bin/dev-heavy` | Menjalankan perintah apa pun di slice itu dengan `nice`/`ionice` lebih rendah: `dev-heavy studio.sh`, `dev-heavy ./gradlew assembleDebug`. `DEV_MEMHIGH=4G dev-heavy …` mengganti batas memori. |
| `bin/gradle-tune` | Blok idempoten di `~/.gradle/gradle.properties`: heap 2 GB, 2 worker, prioritas rendah, build cache, daemon berhenti setelah 15 menit menganggur (membebaskan RAM). `--remove` membatalkan. |
| `bin/studio-tune` | Gagasan sama untuk setiap `~/.config/Google/AndroidStudio*/studio.vmoptions` (heap 2 GB, 2 thread JIT). Android Studio harus pernah dijalankan sekali. |
| `bin/crash-recorder` + service | "Kotak hitam": tiap 5 detik menulis suhu CPU/NVMe, frekuensi, batas daya, tegangan dan daya baterai, memori bebas, swap, tekanan PSI, dan proses teratas ke `~/.local/share/crashlog/TANGGAL.csv` (di-fsync, disimpan 7 hari). Setelah mati mendadak, `tail -n 30` file hari itu menunjukkan apa yang mendahuluinya. |

## Pasang / copot

```sh
./install.sh      # tanpa sudo
./uninstall.sh
```

## Uji

```sh
./tests/test-tuning.sh       # logika gradle-tune / studio-tune di folder sementara (aman)
./tests/test-scheduling.sh   # uji cgroup sungguhan; membebani semua thread ±35 detik
```

Hasil di laptop pengembangan (i3-1115G4, 4 thread, RAM 11,7 GB): uji penyetelan 9/9 lolos; pada rebutan penuh,
4 thread sibuk di `devbuild.slice` mendapat **39%** CPU dibanding 4 thread di slice desktop (ideal untuk 100:50 adalah 33%).

## Yang BELUM terbukti

- Efek Gradle saat berjalan belum diuji: Gradle terpasang (4.4.1) tidak bisa jalan di Java 21, jadi yang diuji hanya penanganan file.
  `org.gradle.priority` butuh Gradle lebih baru; versi lama mengabaikannya.
- `studio-tune` diuji pada folder konfigurasi tiruan, bukan Android Studio asli.
- Emulator Android belum diukur. Emulator adalah bagian terberat; di laptop 2 core/12 GB, HP asli lewat `adb` jauh lebih ringan.
  Bila memakai emulator: `dev-heavy emulator -avd NAMA -cores 2 -memory 2048`.
- Penyebab laptop mati mendadak saat emulator berjalan **belum diketahui**. Kandidat: tegangan baterai aus anjlok, batas panas,
  memori habis. `crash-recorder` ada untuk mengumpulkan bukti pada kejadian berikutnya.
- Ini meningkatkan responsivitas dan stabilitas. Ini tidak mengubah kemampuan hitung perangkat kerasnya.

## Pengaturan tingkat sistem yang disarankan (tidak dipasang repo ini; butuh root)

- Swap zram dengan zstd, `vm.swappiness` > 100 dan `vm.page-cluster=0` cocok dengan zram.
- Penjaga OOM seperti `earlyoom` mencegah beku total.
- Batasi daya paket jangka panjang (RAPL) dan redam berdasarkan suhu: lihat `cool-guard` di repo pendamping.

## Pembaruan: anggaran RAM, baterai, audio, dan hasil ukur

- **RAM**: `earlyoom` memakai `-s 70 -p` (`-s 10` lama tidak pernah bekerja sebelum swap disk macet; lihat `system/earlyoom-tune.sh`, perlu root).
  Chrome dibatasi `MemoryHigh=2500M` (tetap berjalan, kelebihan ke zram), desktop dilindungi `MemoryLow` (plasmashell 700M, kwin 300M),
  `devbuild.slice` `MemoryHigh=7G`, Gradle 1,5 GB / Kotlin 768 MB, Studio 2 GB, AVD emulator 1,5 GB.
- **Semua service tetap hidup** (MariaDB, PostgreSQL, Redis, Docker/Mongo, tailscale). `system/lowprio-services.sh` (root) memberi database latar
  `CPUWeight=50`/`IOWeight=50` sehingga mengalah ke desktop saat beban tinggi, tanpa dimatikan.
- **Baterai**: `battery-profile` (service user) menahan `devbuild.slice` (build) dengan kuota CPU berdasarkan daya baterai terukur, dicabut saat AC.
  **Chrome sengaja TIDAK diberi `CPUQuota`**: kuota cgroup adalah batas keras per 100 ms yang menghentikan semua thread, termasuk thread audio, dan membuat audio YouTube putus-putus. Aplikasi panggilan (Zoom, Discord, TeamViewer) tidak pernah dibatasi. `cool-guard` (repo pendamping) punya profil baterai (PL1 8 W / PL2 10 W, plafon 55%).
- **Terukur di baterai (idle ~8,7 W)**: 4 thread sibuk hanya menaikkan daya ~1 W (rata-rata 9,8 W, puncak 10,1 W), suhu CPU 43-44 C; tanpa lonjakan.
  `battery-profile` tidak memberi selisih terukur pada uji itu (10,0 W vs 9,75 W, dalam derau), jadi anggap sebagai pembatas pengaman, bukan penghemat.
  Uji A/B Chrome terganggu aplikasi yang dibuka saat uji sehingga bukan kesimpulan.
- **Emulator**: uji 1 dihentikan pengaman (MemAvailable 325 MB); setelah anggaran diperketat uji 2 lulus
  (boot 24 dtk, jitter p99 1,8 ms saat beban, puncak 57 C, puncak PSI memori 7).
- **Uji**: `tests/stability-check.sh`, `tests/test-battery.sh`, `tests/db-load.sh` (Postgres, MariaDB, Redis, Mongo paralel; kredensial hanya lewat variabel lingkungan), `tests/soak-until.sh`.
- Catatan: beban Java hanyalah pengganti Studio/Gradle; Android Studio asli belum dijalankan; zram hampir penuh saat banyak aplikasi terbuka,
  jadi menutup tab Chrome yang berat lebih berpengaruh daripada tuning apa pun.

### Pelajaran dari pengukuran (termasuk koreksi)

- **Audio**: PipeWire/WirePlumber/pipewire-pulse diberi `CPUWeight=1000`, `IOWeight=500`, `MemoryLow=64M` (`systemd/pipewire*.service.d`). Suara tetap bersih dengan OBS, GIMP, Inkscape, Zoom, dan Kdenlive terbuka.
- **Batas frekuensi bisa menambah daya.** Di laptop uji, aturan baterai yang sudah ada mengunci CPU ke **800 MHz saat baterai <=50%**; menaikkannya ke 2000 MHz menurunkan daya dari 10,6-11,3 W ke 9,7-9,9 W (pekerjaan selesai lebih cepat, CPU kembali idle) dan menghilangkan video tersendat. Periksa `scaling_max_freq` sebelum menambah batas sendiri.
- **Target daya tetap tidak tercapai hanya dengan batas CPU.** Dengan banyak aplikasi terbuka daya 11-12,5 W; menekan `max_perf_pct` ke lantai hanya menghemat ~0,5 W. Hampir idle terukur 7,6-8,7 W. `cool-guard` punya target daya berumpan balik opsional (`BAT_W_MAX`, mati bawaan) yang melepas diri bila CPU terbukti bukan penyebab.
- Uji nyata Gradle + emulator: build release Flutter (AGP diperbaiki pada salinan) 722 dtk, puncak RAM scope ~3,9 GB, tanpa OOM. Emulator berhenti bersih sekitar menit ke-3 tanpa sebab yang terbukti, jadi sebagian besar build berjalan tanpa emulator.
- Hibernate-resume dan perilaku baterai rendah bergantung pada mesin; verifikasi di mesin Anda.
