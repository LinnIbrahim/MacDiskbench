# MacDiskbench

**[Download MacDiskbench.dmg](https://github.com/LinnIbrahim/MacDiskbench/releases/latest/download/MacDiskbench.dmg)**
(macOS 13+, Apple silicon and Intel, under 1 MB)

A small storage benchmark for macOS. It measures internal disks, external USB or
Thunderbolt drives and SD cards. Swift, no third-party dependencies.

## Install

1. Open the downloaded `.dmg` and drag **MacDiskbench** onto **Applications**.
2. Open it. macOS will refuse the first time, because the app is not notarized
   by Apple (that needs a paid developer account).
3. Go to **System Settings > Privacy & Security**, scroll down and press
   **Open Anyway**. You only do this once.

## Local only

- The app runs in the macOS App Sandbox **without any network permission**, so
  macOS itself blocks it from connecting to anything. Check with
  `codesign -d --entitlements - /Applications/MacDiskbench.app`.
- No accounts, analytics, update checks, background processes or third-party code.
- It asks for no administrator password. Outside its own sandbox folder it may
  read and write under `/Volumes/`, to test external drives.
- Only local drives are listed; network shares are left out.

The command-line tool has no networking code either, but it is not sandboxed.

## Build from source

Needs macOS 13+ and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/LinnIbrahim/MacDiskbench.git
cd MacDiskbench
swift build -c release
```

## App

```sh
./build-app.sh            # makes MacDiskbench.app and MacDiskbench.dmg
open MacDiskbench.app
```

Pick a drive, a file size and the number of runs, then press **Run**. Every
result is headed with the name of the drive it was measured on, along with its
connection, size and folder. **Copy** puts a result on the clipboard, drive name
included. Results are not saved when the app closes.

## Command line

```sh
.build/release/diskbench list                        # show mounted drives
.build/release/diskbench run "/Volumes/My Drive"     # benchmark one drive
.build/release/diskbench run /                       # internal disk (tests in your home folder)
.build/release/diskbench all                         # every writable drive, one at a time
```

| Option | Default | Meaning |
| --- | --- | --- |
| `--size <MiB>` | 1024 | test file size |
| `--seconds <n>` | 5 | duration of each random test |
| `--runs <n>` | 3 | repeats per test; the median is shown |
| `--json <file>` | | also save the results as JSON |

## What it measures

| Test | Block size | Queue depth |
| --- | --- | --- |
| Sequential read and write | 1 MiB | 1 and 8 |
| Random read and write | 4 KiB | 1 and 32 |

Each row reports MB/s (1 MB = 1,000,000 bytes), IOPS, and average and 99th
percentile latency. Queue depth is the number of threads doing I/O at once.

## Method

- Works on a temporary file, so no formatting and no `sudo`. Existing files are
  not touched, and the temporary file is removed afterwards, also on Ctrl-C.
- The macOS page cache is bypassed (`F_NOCACHE`).
- Writes are synchronous (`O_DSYNC`): each returns only once the drive has it.
  Without this, the macOS exFAT driver holds small writes in memory and reports
  speeds the drive cannot reach. Random writes can therefore be lower than in
  tools that allow write buffering.
- Write timings include the final flush to the drive (`F_FULLFSYNC`, or `fsync`
  where that is unsupported).
- Data is random, so compression in the drive controller does not help. Each
  thread reuses one block, so a deduplicating drive could still benefit.

## Sample results

MB/s on one Mac. Internal: 1 GiB, 3 runs. USB SSD: 1 GiB, 1 run. SD card:
256 MiB, 1 run.

| Test | Internal SSD (APFS) | USB SSD (exFAT) | SD card (exFAT) |
| --- | ---: | ---: | ---: |
| SEQ 1M QD1 write | 6280 | 350 | 59 |
| SEQ 1M QD1 read | 3832 | 211 | 92 |
| SEQ 1M QD8 write | 6211 | 449 | 73 |
| SEQ 1M QD8 read | 7098 | 413 | 93 |
| RND 4K QD1 read | 74 | 25 | 13 |
| RND 4K QD1 write | 36 | 7.6 | 2.1 |
| RND 4K QD32 read | 855 | 164 | 9.9 |
| RND 4K QD32 write | 121 | 61 | 1.8 |

## Limits

- Results depend on the file system, free space, cable, port and temperature.
  Compare drives using the same settings.
- A small `--size` can fit inside a drive's own cache and overstate its speed.
  Use the default or larger for numbers you want to rely on.
- Read-only volumes, such as NTFS drives on macOS, are skipped.
