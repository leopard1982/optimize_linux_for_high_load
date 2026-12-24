**English** · [Bahasa Indonesia](README.id.md)

# optimize_linux_for_high_load

User-level (no `sudo`) tooling for Debian/KDE laptops that must run heavy workloads (Android Studio, Gradle, emulators)
while the desktop stays responsive, cool and stable. Companion to
[fixing_apt_plasma](https://github.com/leopard1982/fixing_apt_plasma) (apt hook, plasmashell watchdog, `cool-guard` thermal controller).

## What it does

| Piece | Purpose |
|---|---|
| `systemd/devbuild.slice` | cgroup for heavy jobs: `CPUWeight=50` (desktop is 100), `IOWeight=50`, soft `MemoryHigh=6G`. Weights, not quotas: an idle desktop lets builds use every core; a busy desktop wins. Over the soft memory limit processes are slowed and pushed to swap/zram instead of being killed. |
| `bin/dev-heavy` | Runs any command inside that slice with lower `nice`/`ionice`: `dev-heavy studio.sh`, `dev-heavy ./gradlew assembleDebug`. `DEV_MEMHIGH=4G dev-heavy …` overrides the memory limit. |
| `bin/gradle-tune` | Idempotent block in `~/.gradle/gradle.properties`: 2 GB heap, 2 workers, low priority, build cache, daemon idle timeout 15 min (frees RAM). `--remove` undoes it. |
| `bin/studio-tune` | Same idea for every `~/.config/Google/AndroidStudio*/studio.vmoptions` (2 GB heap, 2 JIT threads). Needs Android Studio to have been started once. |
| `bin/crash-recorder` + service | "Black box": every 5 s writes CPU/NVMe temperature, frequency, power limits, battery voltage and power, free memory, swap, PSI pressure and the top process to `~/.local/share/crashlog/DATE.csv` (fsynced, 7 days kept). After a sudden power-off, `tail -n 30` of today's file shows what led to it. |

## Install / uninstall

```sh
./install.sh      # no sudo
./uninstall.sh
```

## Tests

```sh
./tests/test-tuning.sh       # gradle-tune / studio-tune logic in temporary folders (safe)
./tests/test-scheduling.sh   # real cgroup test; loads all CPU threads for ~35 s
```

Result on the development laptop (i3-1115G4, 4 threads, 11.7 GB RAM): tuning tests 9/9 pass; under full contention
4 busy threads in `devbuild.slice` received **39%** of CPU against 4 in the desktop slice (ideal for 100:50 is 33%).

## What is NOT proven

- Gradle runtime effect is untested: the installed Gradle (4.4.1) cannot run on Java 21, so only the file handling is tested.
  `org.gradle.priority` needs a newer Gradle; older versions ignore it.
- `studio-tune` was tested against simulated config folders, not a real Android Studio.
- No Android emulator run was measured. The emulator is the heaviest piece; on a 2-core/12 GB laptop a real phone over `adb`
  is far lighter. If you use the emulator: `dev-heavy emulator -avd NAME -cores 2 -memory 2048`.
- The cause of reported sudden power-offs while running the emulator is **not established**. Candidates: worn battery voltage sag,
  thermal limit, memory exhaustion. `crash-recorder` exists to collect evidence for the next occurrence.
- This improves responsiveness and stability. It does not change what the hardware can compute.

## Suggested system-level settings (not applied by this repo; need root)

- zram swap with zstd, `vm.swappiness` > 100 and `vm.page-cluster=0` work well with zram.
- An OOM guard such as `earlyoom` prevents full freezes.
- Cap sustained package power (RAPL) and throttle by temperature: see `cool-guard` in the companion repo.

## Update: RAM budget, battery, and measured results

- **RAM**: `earlyoom` runs with `-s 70 -p` (the old `-s 10` never fired before disk-swap thrash; see `system/earlyoom-tune.sh`, needs root).
  Chrome is capped with `MemoryHigh=2500M` (it keeps running, extra pages go to zram), the desktop is protected with `MemoryLow`
  (plasmashell 700M, kwin 300M), `devbuild.slice` has `MemoryHigh=7G`, Gradle 1.5 GB / Kotlin 768 MB, Studio 2 GB, emulator AVD 1.5 GB.
- **Services stay running** (MariaDB, PostgreSQL, Redis, Docker/Mongo, tailscale). `system/lowprio-services.sh` (root) gives the
  background databases `CPUWeight=50`/`IOWeight=50`, so they yield to the desktop under load instead of being stopped.
- **Battery**: `battery-profile` (user service) applies `CPUQuota=200%` to Chrome and `devbuild.slice` only while unplugged, and removes it on AC.
  Interactive call apps (Zoom, Discord, TeamViewer) are never capped. `cool-guard` (companion repo) has a battery profile (PL1 8 W / PL2 10 W, ceiling 55%).
- **Measured on battery (idle ~8.7 W)**: 4 busy threads raised draw by only ~1 W (9.8 W avg, 10.1 W peak) with CPU temperature at 43-44 C;
  no spike. `battery-profile` made no measurable difference in that test (10.0 W vs 9.75 W within noise), so treat it as a safety cap, not a saving.
  The Chrome A/B test was disturbed by apps launched during it and is not a conclusion.
- **Emulator**: test 1 was aborted by the safety guard (MemAvailable 325 MB); after tightening the budget test 2 passed
  (boot 24 s, desktop wake-up jitter p99 1.8 ms under load, peak 57 C, PSI memory peak 7).
- **Tests**: `tests/stability-check.sh` (parallel RAM/CPU/load/PSI/temperature/battery/services check), `tests/test-battery.sh`,
  `tests/db-load.sh` (Postgres, MariaDB, Redis, Mongo in parallel; credentials only via environment variables), `tests/soak-until.sh`.
- Caveats: the Java load is a stand-in for Studio/Gradle; real Android Studio was not run; zram is nearly full when many apps are open,
  so closing heavy Chrome tabs helps more than any tuning.
