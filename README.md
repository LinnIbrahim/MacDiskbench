# diskbench

A small storage benchmark for macOS. It measures internal disks, external USB or
Thunderbolt drives and SD cards. Swift, no third-party dependencies.

## Build

Needs macOS 12+ and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/LinnIbrahim/diskbench.git
cd diskbench
swift build -c release
```

## Use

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
- Write timings include the final flush to the drive (`F_FULLFSYNC`, or `fsync`
  where that is unsupported).
- Data is random, so compression in the drive controller does not help. Each
  thread reuses one block, so a deduplicating drive could still benefit.

## Sample results

MB/s on one Mac. USB SSD and internal: 512 MiB, 3 runs. SD card: 128 MiB, 1 run.

| Test | Internal SSD (APFS) | USB SSD (exFAT) | SD card (exFAT) |
| --- | ---: | ---: | ---: |
| SEQ 1M QD1 write | 5066 | 405 | 53 |
| SEQ 1M QD1 read | 3862 | 383 | 92 |
| SEQ 1M QD8 write | 6100 | 448 | 72 |
| SEQ 1M QD8 read | 7058 | 414 | 93 |
| RND 4K QD1 read | 74 | 25 | 13 |
| RND 4K QD1 write | 45 | 16 | 6.6 |
| RND 4K QD32 read | 952 | 164 | 10 |
| RND 4K QD32 write | 126 | 63 | 3.9 |

## Limits

- Results depend on the file system, free space, cable, port and temperature.
  Compare drives using the same settings.
- A small `--size` can fit inside a drive's own cache and overstate its speed.
  Use the default or larger for numbers you want to rely on.
- Read-only volumes, such as NTFS drives on macOS, are skipped.
