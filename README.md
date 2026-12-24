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
