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
