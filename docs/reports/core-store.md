# core/store: persistence of world deltas

Date: 2026-12-01. Branch `feat/core-store`. Go 1.26.2, macOS 26 (Darwin 25.5), Apple M2 (8 cores), 24 GB RAM, internal SSD.

Status tags:
- **VERIFIED**: executed here. The numbers come from the runs described.
- **VERIFIED (CI)**: executed on GitHub Actions.
- **SOURCED**: taken from upstream docs or source code. Not executed.
- **UNVERIFIED**: not executed. The reason is given.

> **Measurement caveat.** Other agents were building and testing on the same machine throughout. The load average was 15–134 on 8 cores (recorded at the start and end of each run, in `docs/reports/core-store-data/run*.txt`). Absolute latencies are therefore pessimistic and noisy. Every engine ran under the same conditions, interleaved inside each run, and each configuration was run three times. The tables show medians and the run-to-run spread. Sizes, ratios and byte counts are deterministic.

## TL;DR

- **Decision: a custom, versioned, append-only chunk-file store** (`core/store`). Its only new dependency is `github.com/klauspost/compress` (zstd; BSD-3-Clause, plus MIT for one vendored file). SQLite, Pebble and bbolt were evaluated on a model of Ultrareal's workload and rejected. They were never added to `core/go.mod`; the evaluation lives in the nested module `core/store/storebench`.
- **Why custom: compared with each alternative (medians, 10^5 modified chunks, ~2.1 records per chunk):**
  - On disk it is the smallest: 1011 B/chunk. Pebble needs 1046–1139, SQLite 1285 and bbolt 2361.
  - Bulk load is the fastest: 3.0 s for 220 MB of raw deltas. bbolt takes 8.0 s, Pebble 12.6 s and SQLite 16.1 s.
  - Random chunk reads are the fastest: p50 6 µs and p99 65 µs for all six kinds of a chunk. bbolt reads in 11 / 81 µs, tuned Pebble in 45 / 1056 µs and SQLite in 68 / 1540 µs.
  - Incremental saves are as fast as the best engine: 3.0 / 4.1 / 5.7 ms p50 for 1 / 20 / 200 chunks, with one fsync per save. bbolt takes 5.9 / 8.5 / 19.2 ms and SQLite needs 61.7 ms for 200 chunks.
  - A **named snapshot costs ~150 bytes and 5–30 ms**, because it is a manifest. bbolt and SQLite must copy the whole world (1.9 s / 221 MB and 2.7 s / 124 MB). Pebble checkpoints cost 120–230 ms and +5 MB.
  - It adds **+371 KB** to a stripped darwin/arm64 binary and 0 extra modules. Pebble adds +13.7 MB and 30 modules, SQLite +4.3 MB and 10 modules, bbolt +118 KB and 2 modules.
  - **The price is an in-memory index.** It holds 81–128 B of heap per record (measured), so 10^6 records take ~100 MB. Open is O(records): 55 ms for 2.1×10^5 records and 0.2–0.5 s for 10^6.
  - Small records (one ~69 B record per chunk at 10^6 chunks) take 91 B/chunk. Pebble stores them in 72–86 B/chunk because it compresses across records in blocks; bbolt needs 208 and SQLite 119.
- **Built:** every capability in the brief is implemented and tested:
  - incremental atomic commits;
  - crash recovery, tested by interrupting every file-system operation of commit, seal, reset, compaction, restore and migration, with torn writes and lost directory entries;
  - CRC-32C per record and per trailer. Corruption is reported per record and the rest loads;
  - zstd with a measured policy;
  - format v1 with a byte-level golden fixture and a migration mechanism, tested with a synthetic v2 migration;
  - clone (hard links), selective and full reset;
  - named snapshots and restore;
  - a timestamped event log;
  - a cache/save directory split;
  - a single-writer lock (flock / Windows share mode);
  - in-memory mode on the same code path.
- **Tests:** 35 tests and 2 fuzz targets (seed corpus) all PASS, clean under `-race`. One helper process test is skipped by design. Each fuzz target also ran for 45–60 s here.

---

## 1. Workload model (what was measured)

`core/store/storebench/workload.go` generates deterministic, structured records shaped like the protocol's event payloads, so compression behaves realistically. The content is synthetic; real delta encodings do not exist yet.

| kind | content | share of chunks | size |
|---|---|---|---|
| terrain | TerrainEdit folds: f64 x,y,z + f32 radius, delta (32 B each); 3% are 112×112 f32 heightfield patches quantized to 1 cm | 60% | 32 B – 2 KB typical, ~50 KB patches |
| buildings | per damaged building: u64 id, n × (u32 component, u8 state, f32 health) | 30% | 0.1 – 4 KB |
| props | ObjectMoved: u64 id, f64 pos, f32 quat, u8 sleeping (49 B each) | 40% | 49 B – 2 KB |
| vegetation | bitset of destroyed instances (≤ 4096 per chunk) | 50% | 36 – 516 B |
| debris | DebrisSettled poses (52 B each) | 15% | 52 B – 3 KB |
| misc | small JSON text | 10% | 60 – 90 B |

- **Full profile:** a chunk carries 1–6 of these kinds, ~2.1 records per chunk on average, and ~1.05 KB raw per record.
- **Small profile** (10^6 case, scaled down to fit the ~5 GB disk budget): one record of 16–147 B per chunk (mean 69 B).
- **Scales:** 10^3, 10^4 and 10^5 chunks use the full profile. 10^6 chunks use the small profile (68.7 MB raw instead of the ~2.2 GB that 10^6 full chunks would need).
- **Every run does the following:**
  1. A bulk load, committed in batches of 5000 chunks.
  2. 30 incremental saves each touching 1, 20 and 200 chunks. 80% of the touched chunks are re-modified and 20% are new, and every save is durable (fsync).
  3. 20 000 random chunk reads. Each read asks for all six kinds, as streaming would; most kinds miss.
  4. One historical snapshot.
  5. Three reopenings, taking the median of open time and first read.
- **Same rules for every engine:**
  - All of them buffer the pending changes of a save and commit them as one atomic batch.
  - All of them store the same bytes: the same zstd policy is applied at the application level to bbolt, Pebble and SQLite.
  - Durability is equal. Go's `File.Sync`, bbolt and Pebble issue `F_FULLFSYNC` on darwin (SOURCED: `bbolt/boltsync_unix.go`, `pebble/vfs/default_unix.go`), and SQLite runs with `journal_mode=WAL`, `synchronous=FULL`, `fullfsync=1`. A single `F_FULLFSYNC` measured 2.9–3.3 ms on this SSD (VERIFIED, scratch test), which is the floor for any durable save.
- **Engine configurations:**
  - bbolt v1.5.0: defaults.
  - Pebble v2.1.7: defaults, plus a "tuned" variant with a 64 MiB block cache and 10-bit bloom filters on all levels.
  - modernc.org/sqlite v1.62.0: pure Go, one connection, `INSERT OR REPLACE` into `d(k BLOB PRIMARY KEY, v BLOB)`.
- "Cold" open: macOS cannot drop the page cache without root, so reopen and first-read times are with a warm OS cache (UNVERIFIED for a truly cold disk).
- The working data went to a temporary directory and was deleted after each engine. Free disk went from 8.5 GB to 5.7 GB during the session because of other agents' work; the benchmark data itself was removed.

## 2. Evaluation

### 2.1 Results (VERIFIED; medians of 3 runs, raw data in `docs/reports/core-store-data/`)

"read chunk" is the latency to get all six kinds of one random chunk. "+MB" for a snapshot counts new bytes only; hard links are not counted.

#### 1,000 chunks, full profile (2,086 records, 2.2 MB raw payload)

| engine | bulk load s | on disk after load MB (B/chunk) | after 90 saves MB | read chunk p50 / p99 µs | reopen ms | save 1 chunk p50 / p99 ms | save 20 p50 / p99 ms | save 200 p50 / p99 ms | snapshot ms / +MB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| custom | 0.05 | 1.0 (1026) | 7.5 | 27 / 431 | 18.8 | 3.2 / 15.0 | 4.8 / 7.5 | 12.5 / 86.8 | 29.2 / 0.00 |
| bbolt | 0.24 | 4.2 (4194) | 16.8 | 23 / 175 | 7.2 | 7.0 / 24.2 | 9.1 / 25.8 | 21.9 / 56.5 | 51.7 / 9.45 |
| pebble | 0.11 | 1.0 (1010) | 14.7 | 86 / 530 | 29.3 | 2.9 / 5.2 | 3.5 / 6.0 | 5.7 / 31.5 | 80.0 / 1.73 |
| pebble-tuned | 0.10 | 1.0 (1010) | 10.7 | 31 / 198 | 19.0 | 3.1 / 25.1 | 3.5 / 7.7 | 5.4 / 23.1 | 40.6 / 1.73 |
| sqlite | 0.10 | 1.3 (1285) | 11.1 | 96 / 404 | 1.6 | 3.4 / 11.8 | 5.2 / 33.7 | 18.2 / 72.4 | 139.3 / 4.74 |

#### 10,000 chunks, full profile (21,120 records, 22.4 MB raw payload)

| engine | bulk load s | on disk after load MB (B/chunk) | after 90 saves MB | read chunk p50 / p99 µs | reopen ms | save 1 chunk p50 / p99 ms | save 20 p50 / p99 ms | save 200 p50 / p99 ms | snapshot ms / +MB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| custom | 0.44 | 10.1 (1007) | 16.8 | 12 / 98 | 16.4 | 3.4 / 31.5 | 4.5 / 6.0 | 9.1 / 16.2 | 16.3 / 0.00 |
| bbolt | 1.29 | 39.4 (3935) | 39.4 | 14 / 112 | 11.7 | 6.3 / 9.8 | 7.8 / 14.7 | 23.5 / 68.2 | 137.3 / 28.08 |
| pebble | 0.88 | 14.9 (1495) | 26.3 | 108 / 746 | 32.1 | 3.1 / 4.6 | 3.9 / 7.1 | 5.5 / 22.6 | 121.2 / 5.03 |
| pebble-tuned | 1.00 | 15.0 (1496) | 26.6 | 37 / 292 | 45.9 | 3.9 / 14.3 | 3.6 / 9.1 | 6.9 / 57.3 | 153.0 / 5.03 |
| sqlite | 1.24 | 18.1 (1808) | 25.3 | 53 / 137 | 1.0 | 3.4 / 8.4 | 4.4 / 30.7 | 14.7 / 57.3 | 249.2 / 17.26 |

#### 100,000 chunks, full profile (211,718 records, 220.2 MB raw payload)

| engine | bulk load s | on disk after load MB (B/chunk) | after 90 saves MB | read chunk p50 / p99 µs | reopen ms | save 1 chunk p50 / p99 ms | save 20 p50 / p99 ms | save 200 p50 / p99 ms | snapshot ms / +MB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| custom | 3.01 | 101.1 (1011) | 108.3 | 6 / 65 | 55.5 | 3.0 / 5.6 | 4.1 / 5.0 | 5.7 / 24.4 | 5.8 / 0.00 |
| bbolt | 7.98 | 236.1 (2361) | 236.1 | 11 / 81 | 15.3 | 5.9 / 9.4 | 8.5 / 14.0 | 19.2 / 28.5 | 1863.6 / 220.68 |
| pebble | 12.56 | 104.6 (1046) | 123.6 | 209 / 4890 | 35.1 | 3.3 / 17.7 | 4.1 / 14.8 | 6.0 / 15.5 | 117.8 / 5.10 |
| pebble-tuned | 12.54 | 113.9 (1139) | 124.4 | 45 / 1056 | 23.8 | 3.4 / 4.8 | 3.3 / 7.4 | 4.1 / 22.1 | 228.4 / 5.10 |
| sqlite | 16.09 | 128.5 (1285) | 135.7 | 68 / 1540 | 1.3 | 3.4 / 19.4 | 7.8 / 62.7 | 61.7 / 147.3 | 2725.2 / 123.65 |

#### 1,000,000 chunks, small profile (1,000,000 records, 68.7 MB raw payload)

| engine | bulk load s | on disk after load MB (B/chunk) | after 90 saves MB | read chunk p50 / p99 µs | reopen ms | save 1 chunk p50 / p99 ms | save 20 p50 / p99 ms | save 200 p50 / p99 ms | snapshot ms / +MB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| custom | 5.84 | 90.6 (91) | 91.2 | 2 / 118 | 321.5 | 3.0 / 5.3 | 3.2 / 4.5 | 3.7 / 10.2 | 4.7 / 0.00 |
| bbolt | 23.41 | 208.3 (208) | 208.3 | 7 / 26 | 16.0 | 6.0 / 9.7 | 8.1 / 11.9 | 19.2 / 25.8 | 2586.5 / 199.36 |
| pebble | 14.11 | 72.2 (72) | 75.2 | 125 / 1657 | 31.6 | 3.7 / 12.6 | 3.5 / 9.9 | 3.7 / 6.8 | 147.1 / 2.07 |
| pebble-tuned | 13.98 | 86.0 (86) | 89.7 | 56 / 433 | 51.6 | 3.8 / 12.8 | 3.3 / 5.0 | 4.0 / 8.9 | 155.5 / 3.22 |
| sqlite | 142.35 | 119.4 (119) | 120.0 | 65 / 1246 | 2.0 | 2.8 / 8.1 | 15.6 / 136.0 | 103.7 / 289.3 | 3746.9 / 108.29 |

#### Run-to-run spread (min–max over the three runs)

| case | engine | save 1 chunk p50 ms | save 200 p50 ms | read p50 µs | reopen ms |
|---|---|---:|---:|---:|---:|
| 10,000 full | custom | 3.0–3.6 | 5.1–11.3 | 6–13 | 7.2–32.7 |
| 10,000 full | bbolt | 6.0–6.6 | 17.0–25.1 | 11–16 | 9.8–15.5 |
| 10,000 full | pebble | 3.0–3.4 | 5.1–6.0 | 56–116 | 18.8–82.5 |
| 10,000 full | pebble-tuned | 3.0–13.5 | 4.5–17.3 | 26–37 | 21.0–180.2 |
| 10,000 full | sqlite | 3.2–3.7 | 13.2–19.6 | 39–81 | 0.9–1.3 |
| 100,000 full | custom | 3.0–3.0 | 5.6–9.7 | 4–10 | 31.1–121.9 |
| 100,000 full | bbolt | 5.9–6.2 | 16.1–23.1 | 6–13 | 5.4–16.5 |
| 100,000 full | pebble | 3.0–5.9 | 3.5–6.5 | 109–296 | 26.0–36.1 |
| 100,000 full | pebble-tuned | 3.1–3.4 | 4.0–4.7 | 32–52 | 21.6–40.6 |
| 100,000 full | sqlite | 2.9–4.7 | 51.4–212.7 | 31–88 | 0.8–1.7 |
| 1,000,000 small | custom | 2.0–3.1 | 3.5–4.7 | 1–2 | 268.2–478.9 |
| 1,000,000 small | bbolt | 5.8–6.9 | 18.1–31.7 | 5–9 | 6.1–17.6 |
| 1,000,000 small | pebble | 3.0–15.3 | 3.3–15.6 | 119–125 | 15.3–31.9 |
| 1,000,000 small | pebble-tuned | 2.9–45.7 | 2.9–66.4 | 39–70 | 27.6–107.1 |
| 1,000,000 small | sqlite | 2.5–14.3 | 74.2–113.3 | 55–78 | 1.4–2.1 |

How to read these numbers:
- **Saves:** a 1-chunk save costs ~3 ms in every engine that issues a single `F_FULLFSYNC` (custom, Pebble, SQLite). bbolt issues two syncs (data pages, then the meta page) and pays ~6 ms. At 200 chunks, SQLite's B-tree page writes dominate.
- **Reads:** custom answers misses from its in-memory index and serves hits with one `pread`. That is the structural reason its read numbers are lowest. Pebble without bloom filters searches several levels for every miss.
- **Space:** bbolt's page-level copy-on-write gives 2.3–4× the size of the other engines, and its file never shrinks without a full rewrite. Custom and Pebble both grow until compaction: custom until `Compact()` is called, Pebble in the background.
- **Reopen:** custom builds its whole index at open. The other engines read their indexes lazily, so they open in O(1).

### 2.2 Binary size and dependency weight (VERIFIED)

Each probe is a minimal program that opens a store, puts, commits and gets (`core/store/storebench/probes`). Every probe, including the baseline, already links zstd, which the game needs anyway. Builds use `CGO_ENABLED=0 go build -trimpath -ldflags='-s -w'`.

| engine | darwin/arm64 | Δ vs baseline | windows/amd64 | Δ | linux/amd64 | Δ | non-std packages | extra modules |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| baseline (zstd only) | 2.30 MB | – | 2.52 MB | – | 2.44 MB | – | 8 | 0 |
| **custom (core/store)** | 2.67 MB | **+371 KB** | 2.99 MB | +470 KB | 2.88 MB | +438 KB | 8 | **0** |
| bbolt | 2.42 MB | +118 KB | 2.84 MB | +313 KB | 2.52 MB | +82 KB | 13 | 2 (bbolt, x/sys) |
| pebble | 16.02 MB | +13.7 MB | 17.30 MB | +14.8 MB | 16.88 MB | +14.4 MB | 182 | 30 (incl. sentry-go, prometheus, protobuf, DataDog/zstd) |
| sqlite (modernc) | 6.64 MB | +4.3 MB | 6.89 MB | +4.4 MB | 6.87 MB | +4.4 MB | 45 | 10 (modernc libc/memory/mathutil, uuid, …) |

### 2.3 Licenses

| component | license | status |
|---|---|---|
| **github.com/klauspost/compress v1.20.4** (kept; only the `zstd`, `huff0`, `fse`, `internal/*` packages are linked) | BSD-3-Clause. The linked `zstd/internal/xxhash` is MIT (Caleb Spare) and `internal/snapref` is BSD-3-Clause (Snappy-Go authors). The repository's Apache-2.0 part (`gzhttp`) is not linked. | kept |
| go.etcd.io/bbolt | MIT | rejected |
| github.com/cockroachdb/pebble/v2 | BSD-3-Clause (plus transitive MIT/BSD/Apache-2.0) | rejected |
| modernc.org/sqlite | BSD-3-Clause (SQLite itself is public domain) | rejected |

klauspost/compress is pinned to v1.20.4 (released 2026-11-09) rather than v1.20.5 (released 2026-11-19), to keep a ≥2-week cooldown on new releases.

The DECISIONS.md line for the integrator to add (top-level docs were out of scope for this task): *"core/store: custom append-only chunk store; dependency github.com/klauspost/compress (BSD-3-Clause, MIT for zstd/internal/xxhash), justified by measured 2.2× size reduction of deltas, docs/reports/core-store.md"*.

### 2.4 Crash safety

| engine | mechanism | evidence |
|---|---|---|
| custom | Append-only. A commit is durable once its trailer (manifest + checksum) is fsynced. On open, anything after the last valid trailer is discarded. | VERIFIED by `TestCrashAtEveryStep`: every mutating FS call of commit/seal/reset/compact/restore is interrupted, in three crash models (unsynced data lost; unsynced directory entries lost too; torn partial writes). Also by `TestCrashDuringRecovery`, `TestMigrationCrash` and the truncation/corruption tests on real files. |
| bbolt | Copy-on-write B+tree with a double-buffered meta page | SOURCED (bbolt docs); not crash-tested here |
| Pebble | WAL plus LSM, synced WAL commits | SOURCED (Pebble docs); not crash-tested here |
| SQLite | WAL with `synchronous=FULL` | SOURCED (sqlite.org); not crash-tested here |

### 2.5 Compression: when zstd helps (VERIFIED, `go run . -compression`)

The study used 4,247 test records from 2,000 chunks. Ratios are raw/compressed. Per-record encode and decode times are in the raw output (`docs/reports/core-store-data`); they were measured under the load described above.

| size class | records | fastest | default | better | default + 32 KB trained dict | zstd output smaller than input | store policy ratio |
|---|---:|---:|---:|---:|---:|---:|---:|
| < 64 B | 231 | 0.95 | 0.95 | 0.95 | 0.93 | 24% | 1.00 (stored raw) |
| 64–255 B | 1428 | 1.32 | 1.33 | 1.33 | 1.53 | 42% | 1.40 |
| 256 B–1 KiB | 1601 | 1.55 | 1.57 | 1.57 | 1.72 | 99% | 1.56 |
| 1–8 KiB | 953 | 1.39 | 1.38 | 1.39 | 1.47 | 100% | 1.38 |
| ≥ 8 KiB | 34 | 13.0 | 15.1 | 15.9 | 16.6 | 100% | 15.1 |
| **all** | 4247 | 2.22 | 2.24 | 2.25 | 2.42 | 76% | 2.24 |

| kind | default ratio | with trained dict |
|---|---:|---:|
| terrain | 4.87 | 5.08 |
| buildings | 1.59 | 2.17 |
| props | 1.35 | 1.36 |
| vegetation | 7.29 | 6.95 |
| debris | 1.15 | 1.15 |
| misc (tiny JSON) | 0.88 | 1.63 |

Findings and choices:
- **Small records:** below 64 B, zstd always makes things bigger because of frame overhead. **Policy: compress records ≥ 64 B, and keep the result only if it is at least 1/16 smaller.** Between 64 and 255 B, zstd wins in only 42% of cases, and the policy captures those (1.40 vs 1.33).
- **Level:** `SpeedFastest` reaches 99% of the default level's ratio (2.22 vs 2.24) and encodes 25–40% faster (`BenchmarkEncoderOptions`: 13.6–14.8 µs vs 22.9–24.7 µs per typical record under load). **The store uses `SpeedFastest`** with lower-memory encoders.
- **Batching per chunk** (all records of a chunk in one frame) gave **2.25 vs 2.24**, so no gain: the kinds of one chunk share no structure. **Records stay individually compressed and addressable.**
- **A trained dictionary** gives +8% overall (2.42) and helps buildings and tiny text the most. **Not implemented.** The gain was measured on synthetic data from the same generator the dictionary was trained on, which is optimistic. Real delta encodings do not exist yet. A dictionary would also add a stored, versioned artifact per save. Adding one later is a format change (new codec value + format v2 + migration).
- **CPU cost:** compression dominates the commit's CPU (`BenchmarkCommitMemory` profile: about 2/3 in `EncodeAll`, mostly Huffman table builds for small blocks). Commits with ≥ 256 KiB of payload compress in parallel on up to 8 goroutines (bulk loads, big saves).

## 3. Decision and rationale

**Custom append-only chunk files.** The deciding requirements, scored on the measurements above:

| requirement | custom | bbolt | Pebble | SQLite |
|---|---|---|---|---|
| Incremental save cost ∝ change | ✔ 1 fsync, ~3–6 ms | ✔ 2 fsyncs, 6–19 ms | ✔ ~3–6 ms | ✘ 60–100 ms at 200 chunks (10^5–10^6) |
| Random read latency while streaming | **best** (6 µs p50 / 65 µs p99 @10^5) | good | slow without bloom filters; ok tuned | slower |
| On-disk size (typical deltas) | **best** | 2.3–4× worse, never shrinks | ≈ custom | +27% |
| Named snapshots / historical mode | **~150 B manifest, shares files** | full copy (≈ world size, seconds) | checkpoint dir via hard links (~5 MB, 0.1–0.2 s) | full copy (seconds) |
| Clone | hard links | full copy | checkpoint | full copy |
| Binary / deps | **+0.4 MB, 0 modules** | **+0.1 MB**, 2 | +14 MB, 30 | +4.4 MB, 10 |
| Cold open | O(records): 55 ms @2×10^5, 0.3 s @10^6 | O(1) | O(1) | O(1) |
| RAM | index in memory, ~80–130 B/record | mmap / page cache | block cache | page cache |
| Maturity / risk | our code (mitigated by exhaustive crash tests, fuzzing, golden format) | very mature | very mature | very mature |

bbolt is the only lightweight alternative. Its size (2.3–4×, never shrinking), its double-fsync saves and its full-copy snapshots fail the historical-mode and size requirements. Pebble is fast and has cheap checkpoints, but it adds 14 MB and 30 modules (including sentry-go and prometheus) to a shipped game, and its reads need tuning. SQLite is slow at batch saves of 200 chunks and has full-copy snapshots. The custom store's real costs are the in-memory index and an O(records) open; both are bounded and quantified (§7, §8).

## 4. API summary for the integrator

```go
import "ultrareal/core/store"

s, err := store.Open(dir, store.Options{})  // takes the LOCK; recovers; migrates; GC
s := store.OpenMemory()                      // persistence disabled; same semantics, no disk
defer s.Close()                              // discards uncommitted changes

// Chunk records (kinds 0..63; KindTerrain, KindBuildings, KindProps, KindVegetation, KindDebris, KindMisc)
s.Put(c world.ChunkCoord, kind store.Kind, data []byte) error   // copies data
s.Get(c, kind) ([]byte, bool, error)     // pending changes visible; corrupt => errors.Is(err, store.ErrCorrupt)
s.Delete(c, kind) error                  // back to generated content
s.DeleteChunk(c) error                   // selective chunk reset
s.ResetWorld() error                     // full reset; keeps meta and snapshots; clears the event log
s.Kinds(c) []store.Kind                  // kinds stored for c, ascending
s.Chunks() iter.Seq[world.ChunkCoord]    // modified chunks, ascending (X, Z)
s.Len() int

// Meta (config JSON, seed, sim time...; small values, ≤ 1 MiB each, rewritten in every commit)
s.PutMeta(key string, v []byte) error; s.GetMeta(key) ([]byte, bool, error); s.DeleteMeta(key) error; s.MetaKeys() []string

// Durability
st, err := s.Commit()   // atomic + durable; returns Stats{Seq, Records, Events, RawBytes, BytesWritten, Syncs, Duration}
                        // on error the pending changes are kept and Commit can be retried

// Historical mode
s.AppendEvent(simTime float64, payload []byte) error   // non-decreasing times (ErrEventOrder)
s.Events(from, to float64) iter.Seq2[store.Event, error] // from <= t < to, includes pending
s.Snapshot(name string) error     // captures the last commit; any UTF-8 name ≤ 128 bytes
s.Snapshots() []store.SnapshotInfo
s.Restore(name string) error      // rewind; durable; discards pending; keeps the snapshot
s.DeleteSnapshot(name string) error
s.Clone(dstDir string) error      // committed state + snapshots + events -> new save (hard links)

// Maintenance
s.Compact() (store.CompactStats, error) // reclaim space; call off the hot path (loading screen / background)
s.Verify() ([]store.CorruptRecord, error)
s.Recovery() store.Recovery              // what Open repaired (torn tail bytes, fallback scans, corrupt records)
s.CacheDir() string                      // regenerable data; "" in memory mode
```

Concurrency model:
- The store is safe for **one writer goroutine plus any number of concurrent readers**. The engine's save goroutine is the writer; stream workers are readers.
- `Get`, `GetMeta`, `Kinds`, `Chunks`, `Events`, `Snapshots` and `Verify` take a read lock and never wait for disk writes.
- Writers (`Put`, `Delete*`, `PutMeta`, `AppendEvent`, `Commit`, `Snapshot`, `Restore`, `Compact`, `Clone`) are serialized by a writer mutex, so several writers are safe too: they simply queue.
- `Commit` and `Compact` do their I/O without the read lock, so readers proceed during a save. `TestConcurrentReadersAndWriter` runs under `-race`.
- Iterators capture their set when iteration starts; calling writers from inside the loop body is allowed.

Persistence modes (from `world.PersistenceMode`):
- **Disabled:** `OpenMemory`.
- **SeedOnly:** `Open` plus only `PutMeta`.
- **Persistent:** records and meta.
- **Historical:** also `AppendEvent` and `Snapshot`.

## 5. On-disk layout and format (version 1)

```
<dir>/LOCK                        single-writer lock: flock(LOCK_EX|LOCK_NB) on unix, share-mode-0 handle on Windows
<dir>/save/                       IRREPLACEABLE: back this up / sync it
<dir>/save/data/NNNNNNNNNN.dat    data files (append-only records + commit trailers)
<dir>/save/events/NNNNNNNNNN.evl  event log files (append-only blocks)
<dir>/save/snapshots/<hex(name)>.snap   named snapshots (hex keeps names portable / case-safe)
<dir>/cache/                      REGENERABLE: never needed to load; delete at will (TestDirectoryLayout)
<dir>/save.migrating, save.old    exist only during a format migration
```

Format rules:
- All integers are little-endian. Floats are IEEE-754 bit patterns. No Go struct is dumped.
- CRC-32C (Castagnoli) is used throughout.
- File ids (`NNNNNNNNNN`, decimal, 10 digits) come from one monotonically increasing counter shared by data and event files.

**File header** (data and event files, 24 B): `[8]magic ("ULTRDATA" / "ULTREVNT")`, `u32 formatVersion`, `u32 fileID`, `u32 flags=0`, `u32 crc32c(bytes 0..19)`.

**Record:**

```
u32     crc32c(all following bytes of the record)
u8      flags   bits 0-1 op (1 put, 2 delete kind, 3 delete chunk), bits 2-3 codec (0 raw, 1 zstd), 4-7 zero
u8      kind    0..63
varint  cx, cz  zig-zag LEB128
put:    uvarint storedLen, [uvarint rawLen if codec != raw], payload[storedLen]
```

Typical header: 10–12 B. Varints must be canonical and at most 5 bytes long.

**Trailer** (ends every commit and every compaction output):

```
"TRLR" u32 bodyLen
body:  u64 seq, u64 prevTrailerStart (0 = none), u64 recordsStart, u32 flags (1 = has manifest, 2 = full index),
       u32 nEntries, u32 indexLen, index stream, u32 manifestLen, manifest
footer (24 B, always the last bytes of the committed file prefix):
       u64 trailerStart, u32 crc32c(tag..body), u32 0, [8]"ULTRCMIT"
```

**Index stream** (entries in file-offset order, base = `recordsStart`, or 24 for a full index): `uvarint gap` (offset minus end of previous record), `u8 flags`, `u8 kind`, `varint dcx, dcz` (delta to the previous entry's chunk), and for puts `uvarint storedLen [uvarint rawLen]`. A contiguous entry takes 7–9 B.

**Manifest:**

```
u32 formatVersion, u64 seq, u32 nextFileID, u32 appendFile, u32 eventAppendFile,
u32 n, n × (u32 id, u64 length)                  data files, oldest first; later files win; the carrier
                                                 (last) file's length is written as 0 = "up to this trailer"
u32 n, n × (u16 keyLen, key, u32 valLen, val)    meta, sorted by key
u32 n, n × (u32 id, u64 length, f64 minT, f64 maxT, u64 count)   event files
```

**Event block:**

```
u32 crc32c, u8 codec, [3]0, u32 count, u32 rawLen, u32 storedLen, f64 minT, f64 maxT, payload
```

The raw payload is `count × (f64 t, u32 len, bytes)`.

**Snapshot file:**

```
"ULTRSNAP" u32 version, u16 nameLen, name, u32 manifestLen, manifest, u32 crc32c(all before)
```

It is written as tmp + fsync + rename + directory fsync.

How the pieces work together:
- **Commit:**
  1. Append the records, sorted (chunk tombstones first, then (chunk, kind) order).
  2. Append the trailer, whose index lists the commit's records and whose manifest describes the whole state.
  3. Issue one fsync. New files also get a directory fsync. Events, if any, go to the event file and are fsynced first.
  - The **commit point** is the durable trailer.
- **Sealing:** when the append file passes `RollSize` (32 MiB), the commit's trailer carries a **full deduplicated index** of the file, so later opens read one trailer per sealed file.
- **Open:**
  1. Find the highest-numbered data file whose tail is a valid manifest trailer. Only the append file receives commits, and a new append file always gets the highest id.
  2. If that tail is torn, scan backwards for the previous valid trailer.
  3. Walk each live file's trailer chain backwards to the nearest full index.
  4. If a chain is damaged, re-index that file by scanning records forward, resynchronizing on valid records or trailers.
  5. Truncate garbage after the committed end of the append files.
  6. Delete files that neither the current state nor any snapshot references.
- **Immutability:** bytes below a file's committed length are never rewritten. Snapshots and clones reference file prefixes. After `Restore` or `Clone`, new commits go to a new file, so two timelines never append to the same file.
- **Versioning:** every file and manifest records `formatVersion`. A newer save fails with `ErrFormatTooNew`.
  - An older save is migrated by a chain of `migration{from, record, meta}` steps. The whole chain is resolved before any step runs.
  - Each step copies the save (snapshots oldest-first, then the current state) into `save.migrating` and then swaps directories (`save` → `save.old` → remove). An interrupted migration is completed or rolled back on the next open.
  - Format 1 ships with no migrations. `TestMigrateV1FixtureToV2` exercises the mechanism with a synthetic v2.

## 6. Guarantees

- After `Commit` returns nil, a crash or power loss leaves exactly that state.
  - A crash during `Commit` (or `Restore`, `Compact`, migration) leaves the previous committed state, or the new one if the crash came after the commit point.
  - `TestCrashAtEveryStep` checks that it is always one of the two. It also checks that the new state survives whenever the operation returned success.
- Any single-byte change in a trailer is detected (`TestRecordRoundTrip`).
  - A corrupt record yields `ErrCorrupt` from `Get` and `Verify` for that record only (`TestCorruptRecordIsIsolated`).
  - A corrupt trailer causes a re-index by scan, losing nothing (`TestCorruptTrailerFallsBackToScan`).
  - A corrupt record header is skipped with resynchronization (`TestCorruptRecordHeaderInScan`).
  - A corrupt snapshot file disables garbage collection, so the files it may need survive (`TestCorruptSnapshotDisablesGC`).
- A commit writes only the changed records plus a trailer whose size depends on the number of live files, the meta size and the number of event files, not on world size. `TestIncrementalCommitCost`: a 1-record save writes under 1 KB, within 64 B of the same size in a 100-chunk and a 5000-chunk world, with exactly 1 fsync.

## 7. Tests and benchmarks

### Tests (`go test ./store/`; VERIFIED locally and under `-race`; VERIFIED (CI) on ubuntu, plus cross-builds for linux/darwin/windows × amd64/arm64 with `CGO_ENABLED=0`)

| test | what it proves | result |
|---|---|---|
| TestRecordSemantics (table, disk + memfs) | put/overwrite/delete/delete-chunk/reset/empty payload; pending, committed and reopened views identical | PASS |
| TestRandomizedAgainstModel (disk + memfs) | 40 rounds of random puts/deletes/chunk deletes/meta/events vs a model, with sealing (64 KiB roll), forced compaction and reopen | PASS |
| TestMetaAndReset | meta survives ResetWorld; events cleared; order/validation errors | PASS |
| TestEventRanges (disk + memfs) | range queries across several event files, pending + committed, after reopen | PASS |
| TestIncrementalCommitCost | commit bytes independent of world size; 1 fsync | PASS |
| TestCompressionPolicy (table) | zstd used only when it pays; raw below threshold; CompressNone | PASS |
| TestConcurrentReadersAndWriter | 4 readers vs writer with commits, compaction, snapshots under `-race` | PASS |
| TestClosedStore, TestUncommittedChangesDiscardedOnClose | lifecycle | PASS |
| TestDirectoryLayout | layout; cache deletable; memory mode has no cache dir | PASS |
| TestSingleWriterLock (+ TestLockHelperProcess child) | second open refused in-process and from another process; reopen after Close | PASS (helper SKIPs when run directly) |
| TestSnapshotNames, TestKindRange | name validation and portability (case, `..`, `con`, UTF-8); kinds 0..63 | PASS |
| TestSnapshotRestore (disk + memfs) | snapshots, restore discards pending, timeline continues, later snapshot intact after restore + compaction + reopen | PASS |
| TestSnapshotsAreCheapAndPinFiles | snapshot of a 2000-chunk world < 512 B; pins files through reset; DeleteSnapshot frees them | PASS |
| TestClone, TestCloneFromMemory | clone shares files by hard link; both saves evolve independently, including the shared append file | PASS |
| TestCompactReclaimsSpace | 30× overwrite → compaction halves (or better) the bytes; data intact; second Compact is a no-op | PASS |
| TestCompactSkipsCleanWorld | many sealed files without garbage are not rewritten (regression test for the file-count trigger) | PASS |
| TestCrashAtEveryStep | 3 crash models × 5 operations (commit, commit-seal, commit-reset, compact, restore), every FS op (5–25 crash points each) | PASS |
| TestCrashDuringRecovery | crash again while Open repairs a torn commit (49 points), then keep writing | PASS |
| TestTruncatedTail (table: 1, 8, 24, 25, 100, 1000 B) | truncated last commit → previous state, reported, next commit OK | PASS |
| TestGarbageAfterTail | junk after the tail is discarded and truncated once | PASS |
| TestCorruptRecordIsIsolated / TestCorruptTrailerFallsBackToScan / TestCorruptRecordHeaderInScan / TestCorruptNewestTrailer / TestCorruptSnapshotDisablesGC / TestCompactDropsCorruptRecord | integrity checks on real files (see §6) | PASS |
| TestRecordRoundTrip | encoder/decoder symmetry; every single-byte trailer corruption detected | PASS |
| TestFormatV1Golden | writing the fixture scenario reproduces `testdata/format-v1` byte for byte | PASS |
| TestReadFormatV1Fixture | the committed v1 fixture reads back (current state and snapshot) | PASS |
| TestMigrateV1FixtureToV2 | v1 fixture opened by a v2 reader is migrated (records, meta, snapshot, events); v1 reader then refuses with ErrFormatTooNew; no re-migration | PASS |
| TestMigrationNeedsPath | missing step → error, save untouched | PASS |
| TestMigrationCrash | crash at every one of 28 FS ops of a migration → next open completes it | PASS |
| FuzzOpenDataFile | opening arbitrary data-file bytes never panics, store stays writable (seed corpus in `go test`; fuzzed 60 s here) | PASS |
| FuzzDecoders | every on-disk decoder on arbitrary bytes (fuzzed 45 s here) | PASS |

### Go benchmarks (`go test -bench . -benchmem ./store/`; VERIFIED; load average 100–120 during this run; the first OpenSmall line is from a quieter period earlier)

```
BenchmarkPut-8                                   1750 ns/op   285.73 MB/s     512 B/op     1 allocs/op
BenchmarkGet/chunks=1000-8                       7250 ns/op                   334 B/op     1 allocs/op
BenchmarkGet/chunks=10000-8                      5779 ns/op                   338 B/op     1 allocs/op
BenchmarkGet/chunks=100000-8                     7862 ns/op                   338 B/op     1 allocs/op
BenchmarkCommit/chunks=1000/touched=1-8       5669275 ns/op   1085 B/commit  4864 B/op    22 allocs/op
BenchmarkCommit/chunks=1000/touched=20-8      4562365 ns/op  11790 B/commit 51036 B/op    81 allocs/op
BenchmarkCommit/chunks=1000/touched=200-8    13498987 ns/op 103928 B/commit 511697 B/op  516 allocs/op
BenchmarkCommit/chunks=100000/touched=1-8     3116030 ns/op   1102 B/commit  5172 B/op    22 allocs/op
BenchmarkCommit/chunks=100000/touched=20-8    4656026 ns/op  12004 B/commit 58076 B/op    81 allocs/op
BenchmarkCommit/chunks=100000/touched=200-8  22630405 ns/op 113477 B/commit 628038 B/op  520 allocs/op
BenchmarkCommitMemory/touched=1-8              158041 ns/op                  6187 B/op    19 allocs/op
BenchmarkCommitMemory/touched=20-8            1148476 ns/op                101022 B/op    77 allocs/op
BenchmarkCommitMemory/touched=200-8          13672279 ns/op                990137 B/op   496 allocs/op
BenchmarkOpen/chunks=1000-8                   5550278 ns/op                710298 B/op   218 allocs/op
BenchmarkOpen/chunks=10000-8                 19333931 ns/op               6174525 B/op   304 allocs/op
BenchmarkOpen/chunks=100000-8               241685347 ns/op              54875160 B/op  1774 allocs/op
BenchmarkOpenSmall-8 (10^6 records)         235611958 ns/op (quieter)   264890336 B/op 10587 allocs/op
BenchmarkOpenSmall-8 (10^6 records)        2053448930 ns/op (load 120)  264842616 B/op 10588 allocs/op
BenchmarkIndexMemory/chunks=1000-8                       105.2 heap-B/record
BenchmarkIndexMemory/chunks=10000-8                       80.95 heap-B/record
BenchmarkIndexMemory/chunks=100000-8                     128.2 heap-B/record
BenchmarkDiskSize/chunks=1000-8                          532.5 disk-B/chunk   558.4 raw-B/chunk
BenchmarkDiskSize/chunks=10000-8                         527.3 disk-B/chunk   560.6 raw-B/chunk
BenchmarkDiskSize/chunks=100000-8                        541.1 disk-B/chunk   562.3 raw-B/chunk
```

Notes on these numbers:
- **Disk size per chunk** (`BenchmarkDiskSize`) uses the in-package "typical delta": a few props, terrain edits and building damage, ~560 B raw per chunk, dominated by poorly compressible float64 positions. It costs **530–540 B on disk per modified chunk, including all headers, indexes and trailers**. With the evaluation's full profile (2.1 records, 2.2 KB raw per chunk) the store needs ~1010 B per chunk.
- **Allocations** stay flat:
  - `Get` makes 1 allocation per call (the returned copy).
  - `Put` makes 1 (the defensive copy).
  - Opening a 10^5-chunk save makes 1.8k allocations: the index maps hold no pointers and are sized once.
- **Format revision:** the first format draft (fixed 24-B headers, 28-B index entries, and a per-chunk slice index) measured 144 B/chunk and a 2.6 s open at 10^6 small records. It was replaced before merge by the format above: 91 B/chunk and 0.2–0.5 s.

## 8. Limitations and open items

- **The index is in RAM:** 81–128 B per record (measured), so ~100 MB for 10^6 records. Open time is O(records): 55 ms at 2×10^5 records under load, and 0.24 s (quieter) to 0.48 s (load 70–120) at 10^6. A paged on-disk index would be the next step if worlds of 10^7 records become real.
- **Compaction is explicit** (`Compact()`). Space grows by the size of each save until it runs; in the benchmark, +7 MB over 90 saves at 10^5 chunks. The policy: rewrite sealed files when ≥ 25% of them is reclaimable, or when there are more than 8 and merging would at least halve their number. A compaction rewrites all sealed files (their live records), so it costs about the world's size. Files pinned by snapshots cannot be reclaimed.
- **Meta is rewritten in every commit.** Keep it small (config, seed, counters); bulk data belongs in records.
- **Windows:**
  - The code compiles for windows/amd64 and windows/arm64 (VERIFIED (CI) cross-build).
  - The tests have **not run on Windows** (UNVERIFIED): no Windows machine or CI runner was available.
  - There is no directory fsync on Windows (NTFS journals metadata). Files are closed before deletion, and deletion failures are retried at the next GC.
  - Renames never replace an existing file except for snapshot files, where Go's `os.Rename` uses `MoveFileEx(MOVEFILE_REPLACE_EXISTING)`.
- **Bit rot in the newest commit's trailer** makes the previous commit the newest valid state. This is reported as `Recovery().TornTailBytes`; a crash and bit rot at the tail look the same.
- **A corrupt record cannot be carried through compaction or migration.** It is dropped and reported (`CompactStats.DroppedCorrupt`); the chunk then falls back to generated content for that kind.
- **Migrations copy data:** snapshots of a migrated save no longer share files, so each snapshot becomes a full copy.
- **Untested here:** cold-cache (page cache dropped) read and open latency, since that needs root on macOS; and Linux/Windows performance.
- **Synthetic data:** the workload is shaped like the protocol, but real delta encodings may compress differently. The dictionary result (+8%) especially should be re-measured on real saves before it is adopted.
- **Limits:** kinds are 0..63. A record is at most 256 MiB, a meta value at most 1 MiB, an event payload at most 1 MiB, and event times must be non-decreasing.

## 9. Reproduce

```sh
cd core && go test -race ./store/ && go test -run '^$' -bench . -benchmem ./store/
cd core/store && go test -run '^$' -fuzz FuzzOpenDataFile -fuzztime 60s . && go test -run '^$' -fuzz FuzzDecoders -fuzztime 45s .
cd core/store/storebench && go run . -engines custom,bbolt,pebble,pebble-tuned,sqlite \
    -sizes 1000,10000,100000 -small 1000000 -json out.json        # ~6 min, peak ~0.5 GB in $TMPDIR
go run . -compression                                              # zstd study
go test -run '^$' -bench EncoderOptions .                          # zstd encoder settings
# binary sizes: CGO_ENABLED=0 go build -trimpath -ldflags='-s -w' ./probes/<engine>
```
