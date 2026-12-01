# Native bridge and IPC: binding evaluation, working proof, measurements

Date: 2026-12-01. Branch `feat/native-bridge`. Target: Godot 4.5.2-stable, Go 1.26.

Status tags in this report:
- **VERIFIED**: executed here, with the output shown or summarized.
- **VERIFIED (CI)**: executed on GitHub Actions `ubuntu-latest`.
- **SOURCED**: taken from upstream docs, repos or the GitHub API (URL given). Not executed.
- **UNVERIFIED**: not executed. The reason is given.

## TL;DR

- **Binding**: a hand-written pure-C GDExtension (about 450 lines, no godot-cpp) that statically links the Go core, built as `-buildmode=c-archive`.
  - It builds and loads on Godot 4.5.2 on macOS arm64 and x86_64 (VERIFIED) and on Linux x86_64 (VERIFIED (CI)).
  - The library is 2.4 MB (macOS) / 4.5 MB (Linux, unstripped).
  - It needs no binding generator, and the Go core sees only `[]byte`.
- **Rejected bindings**: graphics.gd and godot-go both track Godot 4.7 and Go 1.27 at HEAD, and neither loads on 4.5.2 as shipped (VERIFIED).
  - graphics.gd: HEAD crashes Godot 4.5.2. A pinned Feb-2026 commit works, but with ~101 startup errors and a 16–20 MB library.
  - godot-go: it works only after regenerating its 0.8 M lines of bindings and hand-shimming two 4.7-only types. The library is 76–107 MB.
- **Both mechanisms work end to end with the real Godot binary**:
  - Hello→HelloAck, echo, and 8 × 300 KB blobs produced on a Go goroutine and drained on the main thread, with all 614 400 floats verified. Then Stats and Shutdown→Bye.
  - No orphan server survives a normal Godot exit or `SIGKILL`; the server is gone about 100 ms after SIGKILL.
- **Measured on M2 / macOS** (native vs IPC):

  | | native | IPC |
  |---|---|---|
  | small-frame round trip p50 / p99 | 2 / 4 µs | 28 / 74 µs |
  | echo throughput | 1.4–1.7 GB/s | 0.7–0.9 GB/s |
  | core→Godot push | 2.6–2.9 GB/s | 1.5–2.4 GB/s |

  Both are far above what streaming needs. Draining frames costs about 2 µs per small frame and 12–25 µs per 64 KB frame. `slice().to_vector3_array()` on 300 KB takes 16 µs, while a GDScript decode loop takes 1.6–4.3 ms, about 100× slower.
- **Go runtime inside Godot**:
  - STW pauses were 0.07–0.5 ms under 1 GiB/s of background allocation.
  - Frame-time p99 rose by the same amount for IPC, where Go runs in another process, so the cost is CPU contention, not in-process coupling.
  - The Go runtime adds 6 OS threads to the Godot process.
- **Recommendation**: use **IPC as the default for development** (the editor survives core crashes and rebuilds, and you get debugger, race detector and pprof). Use **native as the default for shipping** (one process, no port, 10× lower latency). Both carry identical frames, so switching is a configuration flag.

## 1. Evaluation of binding options (Godot 4.5.2)

| Criterion | Hand-written C GDExtension + Go c-archive (built here) | graphics.gd (`quaadgras/graphics.gd`) | godot-go (`godot-go/godot-go`) |
|---|---|---|---|
| Builds + loads on 4.5.2 today | **Yes**. Class registers, all methods work. VERIFIED (macOS arm64, macOS x86_64 under Rosetta), VERIFIED (CI) (Linux x86_64) | **HEAD: no**. It needs Go 1.27 and targets 4.7.2. Godot 4.5.2 logs `non-existent interface function 'mem_alloc2' / 'classdb_register_extension_class6'` and 3 641 "method changed" errors, then crashes with signal 11. VERIFIED. **Pinned pre-4.6 commit e5424cc (2026-02-24): loads**, class and methods work, with ~101 startup errors for missing 4.6 methods. VERIFIED | **Stock: no**. It targets 4.7 (`compatibility_minimum = 4.7`) and is refused. Lowering the minimum aborts (`missing method binds`). VERIFIED. **After regenerating the bindings from the 4.5.2 dumps plus a local shim for two 4.7-only C type names: yes**, and its suite passes (1 444 assertions). VERIFIED |
| Maintenance | Ours. About 450 lines of C, built on the stable, versioned `gdextension_interface.h` (functions used exist since 4.4) | Very active (last commit 2026-11-30). No releases or tags, only pseudo-versions. SOURCED (GitHub API, https://github.com/quaadgras/graphics.gd) | Active (tag v0.3.75, 2026-10-31, auto-tagged per PR). API marked experimental. SOURCED (https://github.com/godot-go/godot-go) |
| License | Ours. Godot header MIT, Go runtime BSD-3-Clause | MIT (the `gd` CLI reuses some Apache-2.0 code). SOURCED (README) | MIT. SOURCED |
| Godot API surface dragged in | None beyond 20 interface functions, `PackedByteArray` and `Object.notification` | Whole engine API: 172–242 non-std packages, ~171 k lines of Go, 100+ `classdb/*` packages even for one class. VERIFIED | Whole engine API: 26–27 generated files, 0.81–0.86 M lines (33 MB of source). VERIFIED |
| Library size (darwin/arm64) | **2.46 MB** dylib (`__TEXT` 1.75 MB), exports one symbol, links only libSystem. VERIFIED. Linux x86_64 `.so`: 4.5 MB unstripped. VERIFIED (CI) | 16.2 MB (HEAD) / 19.7 MB (pinned). VERIFIED | 101 MB, 76 MB with `-s -w`. VERIFIED |
| Build time | ~7 s with a warm Go cache. VERIFIED | 2.5–2.7 min cold. VERIFIED | 275 s cold plus 40 s of generation; 12–19 s incremental. VERIFIED |
| Toolchain: macOS amd64/arm64 | Go + Xcode clang + cmake. Both arches from one Mac (`ARCH=x86_64 tools/build_native.sh`). VERIFIED | Go 1.27 (HEAD) + clang. SOURCED | Go 1.27 + clang; CI covers macOS arm64 and amd64. SOURCED |
| Toolchain: Linux amd64/arm64 | Go + gcc + cmake. amd64 VERIFIED (CI). arm64 UNVERIFIED (needs an arm64 host or cross gcc, not tried) | Go + gcc. SOURCED | Go + gcc; CI on Linux amd64. SOURCED |
| Toolchain: Windows amd64/arm64 | Go + MinGW-w64 (gcc or llvm-mingw) + cmake. MSVC cannot link Go c-archives. **UNVERIFIED**: no Windows host here, and the 5 GB disk budget rules out a cross MinGW toolchain | Go + MinGW (cgo). SOURCED | Go + MinGW; CI on Windows amd64. SOURCED |
| One Go runtime per process | Yes. A second Go-based extension in the same process would conflict | Yes ("all Go extensions must be built into one library"). SOURCED (`startup.AsExtension` doc) | Yes (inherent to c-shared). SOURCED |
| Signals | Go installs handlers with `SA_ONSTACK` and forwards foreign signals to the previous handler. SOURCED (https://pkg.go.dev/os/signal#hdr-Non_Go_programs_that_call_Go_code). No conflicts seen with Godot's crash handler in all runs (VERIFIED, absence only) | Same. Crash backtraces go through `runtime.sigfwd`. VERIFIED | Same. SOURCED |
| GC / threads | Go GC only stops goroutines. Calls into Go can pay a short wait or mark-assist during GC (measured in §3.6). +6 OS threads idle (21 vs 15), +~1.3 MB RSS. VERIFIED | Same runtime. Its bindings add cgo pinning and handles per call. SOURCED | Same; `runtime.Pinner` per call, `cgo.Handle` userdata. SOURCED |
| Editor hot reload | Not possible: a Go runtime cannot be unloaded (golang/go#11100). `reloadable = false`; the editor must restart after rebuilding the core. **UNVERIFIED in the editor** (only headless runs here) | Native: same limit. Offers `-tags reloads` (wasm guest via wazero) as a workaround. SOURCED | Unload unsupported (their issue #172; DLL pinned on Windows). SOURCED |
| Go core free of Godot types | **Yes**. `core/cabi` and `core/cabi/transport` see only `[]byte`; the Godot side lives in C | Yes, if glue is confined to one package embedding `RefCounted.Extension[T]`. The glue then depends on the whole binding. VERIFIED | Yes, if glue is confined; glue types embed generated engine types. VERIFIED |

**Conclusion**: only frames cross the boundary, so a full Go binding of the Godot API brings no benefit. It costs a library 7–40× larger, a Go/Godot version lockstep (both bindings already require Godot 4.7 + Go 1.27), and a large generated surface to maintain. The hand-written C bridge is the smallest thing that works, and it depends only on the stable C interface.

Facts about graphics.gd and godot-go come from trial builds in a throwaway directory. That directory was deleted afterwards, and nothing from it is in the repo.

## 2. What was built

```
core/cabi/                       package main: //export ur_init, ur_send, ur_poll, ur_pending, ur_shutdown (exports.go)
core/cabi/host.go                the one process-wide transport instance; newEngine() is the single plug-in line for core/sim
core/cabi/transport/             frame envelope checks, bounded Outbox (backpressure), Engine interface, ServeIPC (IPC process contract)
core/cabi/proofengine/           echo/generator/GC-stress engine (Hello/HelloAck, GetStats/Stats, Shutdown/Bye + proof-only 0xF0..0xF5)
core/cabi/cmd/ur-proof-sim/      IPC server: --listen 127.0.0.1:0 --parent-pid <pid>
bridge/include/ultrareal_core.h  the stable C ABI header (matches docs/PROTOCOL.md; the cgo-generated header is not used)
bridge/src/ultrareal_native.c    pure-C GDExtension, class UltrarealNative (RefCounted)
bridge/gdextension/gdextension_interface.h   dumped from Godot 4.5.2 (--dump-gdextension-interface)
bridge/CMakeLists.txt, tools/build_native.sh host build (c-archive -> shared library), output in bridge/proof/bin/
bridge/proof/                    self-contained Godot project + headless tests (run_tests.sh, tests/*.gd)
```

### Engine seam

`core/sim.Engine` plugs in by implementing:

```go
type Engine interface {
    Handle(frame []byte) // owns frame; calls serialized; must not block on the outbox
    Close()              // stops all engine goroutines; idempotent
}
type NewEngineFunc func(out *transport.Outbox) Engine
```

It replies with `out.PushReply` (never blocks) and pushes background output with `out.Push(ctx, f)`. `Push` blocks while more than the limit (32 MiB) is queued, so generation pauses when Godot falls behind. Then change `newEngine` in `core/cabi/host.go` and `NewEngine` in the IPC main.

### GDScript API (`UltrarealNative`)

| method | behaviour |
|---|---|
| `init() -> int` | `ur_init`. Returns 0 on success, 1 if the engine is already running. |
| `send(frame: PackedByteArray)` | `ur_send`. Takes one whole frame including the u32 length prefix. The bytes are copied. |
| `poll(max_bytes: int) -> PackedByteArray` | Returns whole frames, concatenated. Frames of 256 KiB or more come alone, in an exactly sized array (one copy). Smaller frames are batched up to `min(max_bytes, 256 KiB)` through a per-thread scratch buffer (two copies). Returns empty when nothing is pending. Call until empty to drain everything. |
| `pending() -> int` | `ur_pending` |
| `shutdown()` | `ur_shutdown`. Also called automatically when the extension deinitializes. |

The extension registers both ptrcall and Variant-call paths. The `.gdextension` file lists macos/linux/windows × arm64/x86_64, sets `compatibility_minimum = "4.4"` and `reloadable = false`.

## 3. Measurements

**Setup**:
- Apple M2 (8 cores), macOS 26, Godot 4.5.2-stable official build, `--headless`, Go 1.26.2, Release C build.
- The machine was shared with other build jobs (load average 4–20 during runs), so treat tail values as upper bounds. Medians were stable across repeated runs.
- Reproduce with `bridge/proof/run_tests.sh --bench`, or a single section with `... --mode=bench --only=rtt|echo|push|drain|conv|gc`.
- GDScript calls go through the dynamic (Variant) path because the test scripts load the class via `ClassDB.instantiate`. Statically typed calls would use ptrcall and be slightly faster.

### 3.1 Round-trip latency, small frame (44 B echo, 2 000 sequential round trips after 100 warm-up)

| | p50 | p99 | max |
|---|---|---|---|
| native | **2 µs** | 4 µs | 6 µs |
| IPC (loopback TCP, `TCP_NODELAY`) | **28 µs** | 74 µs | 131 µs |

The native echo is handled synchronously inside `ur_send`. With a real engine that answers from a goroutine, add one goroutine wake-up (a few µs).

**Bug found by this measurement**: the first native build resized the result `PackedByteArray` to `max_bytes` (4 MiB) on every poll, which gave **41 µs** p50. Batching through a scratch buffer brought it to 2 µs; this is commit `perf(bridge)`.

### 3.2 Throughput, 64 KB–1 MB frames

Echo is sequential round trips: payload MB/s one way, with each byte crossing the boundary twice. Push is a Go goroutine generating frames while the main thread drains them in a busy loop, with frames split into arrays.

| frame payload | native echo | IPC echo | native push | IPC push |
|---|---|---|---|---|
| 64 KiB | 1 427 MB/s (46 µs RT) | 702 MB/s (93 µs RT) | 2 612 MB/s | 1 933 MB/s |
| 256 KiB | 1 622 MB/s (162 µs RT) | 905 MB/s (290 µs RT) | 2 657 MB/s | 2 070 MB/s |
| 1 MiB | 1 487 MB/s (705 µs RT) | 729 MB/s (1 438 µs RT) | 2 702 MB/s | 1 465 MB/s |

Push includes Go-side generation, which encodes floats one by one, so it is a lower bound on transport throughput.

### 3.3 Main-thread cost of draining N queued frames

This is the time spent inside `poll_frames` (bytes out of the core plus splitting into one `PackedByteArray` per frame), median of 7. Frames were queued 60 ms before draining. For IPC, frames that do not fit in the socket buffers are counted only while bytes are available.

| N × payload | native total (per frame) | IPC total (per frame) |
|---|---|---|
| 1 × 4 KiB | 32 µs (cold; see below) | 56 µs |
| 10 × 4 KiB | 93 µs (9.3) | 70 µs (7.0) |
| 100 × 4 KiB | 212 µs (**2.1**) | 194 µs (**1.9**) |
| 10 × 64 KiB | 273–847 µs (27–85) | 190 µs (19) |
| 100 × 64 KiB | 1 239 µs (**12.4**) | 2 547 µs (**25.5**) |

The first call after an idle period costs 20–90 µs on both transports: CPU and cache wake-up after the 60 ms sleep. The steady-state per-frame cost is what matters for a per-frame budget.

**Takeaway**: at about 2 µs per small frame and 12–25 µs per 64 KB frame, a 2 ms drain budget handles about 100–150 chunk-sized frames per frame. Frame transport is not the bottleneck; mesh building is.

### 3.4 Converting a received slice into mesh arrays (GDScript, 300 KB = 25 600 vertices)

| operation | median |
|---|---|
| `blob.slice(a, b)` | 7 µs |
| `blob.slice(a, b).to_float32_array()` | 13–14 µs |
| `blob.slice(a, b).to_vector3_array()` | **16 µs** |
| GDScript loop `Vector3(decode_float(...), ...)` into `PackedVector3Array` | 1 564–4 296 µs |

Rule for the game client: never decode vertex data per element in GDScript. Slice the section and use `to_float32_array` / `to_vector3_array` (and `to_int32_array` for indices), then hand the packed arrays straight to `ArrayMesh` / `RenderingServer`.

### 3.5 Godot frame time with heavy Go allocation in the background

**Method**:
- Each frame does a 44 B echo round trip (so the main thread calls into the core every frame) plus 2 ms of emulated work.
- Three phases of 3 s each: baseline; stress, where a goroutine allocates 1 GiB/s of pointer-rich nodes and keeps ~256 MiB live; after.
- Headless frame pacing gives a ~6.9 ms frame p50 in every phase. Two runs per transport are summarized below.

| | phase | frame p99 | frame max | echo p99 | echo max | Go GCs | STW pause total / max |
|---|---|---|---|---|---|---|---|
| native | baseline | 7.9–11.7 ms | 9.7–29.7 ms | 0.07–0.66 ms | 0.19–6.0 ms | 0 | – |
| native | stress | 13.2–16.3 ms | 17.6–41.9 ms | 0.3–4.0 ms | 1.9–16.4 ms | 16–18 | 0.7–1.2 ms total, max 0.17–0.51 ms |
| native | after | 8.2–13.8 ms | 11.6–19.2 ms | 0.09–0.7 ms | 0.36–5.2 ms | 0–1 | – |
| IPC | baseline | 7.9–9.4 ms | 13.0–19.5 ms | 0.8–1.1 ms | 1.0–15.1 ms | 0 | – |
| IPC | stress | 9.7–15.6 ms | 15.3–59.9 ms | 1.5–6.5 ms | 7.1–10.8 ms | 17–18 | 0.8–2.6 ms total, max 0.07–1.57 ms |
| IPC | after | 7.9–9.7 ms | 11.1–14.3 ms | 0.7–1.3 ms | 1.4–11.1 ms | 0–1 | – |

**Observations**:
- **Go STW pauses inside Godot's process are short**: at most 0.17–0.51 ms, about 1 ms total over 3 s at 1 GiB/s of allocation. They do not stop Godot's threads; only threads currently executing Go code wait.
- **Frame-time p99 rises during the stress phase for both transports.** For IPC the Go GC runs in another process, so the rise is CPU contention: the GC uses 25 % of `GOMAXPROCS = 8` plus mark assists, competing with Godot's threads. In-process hosting is not the cause.
- **Calls into Go during an active GC cycle can occasionally take milliseconds**: native echo max 16 ms in one run, likely mark assist on the allocating call path (`ur_send` copies, and the echo allocates a reply) or scheduling under load.
- **Outlier**: one full native bench run recorded a single 67 ms STW pause while the machine was under heavy external load (load average ~12–20). It did not reproduce in three further runs. Treat it as UNVERIFIED as to cause; the likely cause is OS descheduling of a Go thread during stop-the-world.
- **Mitigations for the real engine**:
  - keep the `ur_send`/`ur_poll` paths allocation-free (pooled frame buffers);
  - cap `GOMAXPROCS` below the core count so Godot keeps its render and physics threads;
  - set `GOMEMLIMIT` / `GOGC` so a big live heap does not trigger GC constantly;
  - never call into the core on the render thread.

## 4. Recommendation

| | Default | Why |
|---|---|---|
| **Development** | **IPC** (`ur-proof-sim` → `ultrareal-sim`) | A Go runtime cannot be unloaded, so every core rebuild in the native mode means restarting the Godot editor. With IPC you restart only the child. A Go panic or deadlock kills the child, not the editor. You can use delve, `-race`, pprof and logs on the core directly. The performance is ample (28 µs RTT, ≥1.4 GB/s push). |
| **Shipping** | **Native** (C GDExtension + c-archive) | One process: no child lifecycle, no orphan risk, no loopback port (firewall and antivirus prompts on Windows), no port collisions. 10× lower small-frame latency and about 2× echo throughput. 2.5–4.5 MB library. |

Both transports carry identical frames, and the IPC test and the native test are the same GDScript code against a two-method transport interface. Keep IPC available in shipping builds as a diagnostic fallback (for example a `--sim-ipc` command-line switch).

### CI

The workflow job `native bridge (linux build + headless Godot proof)` runs on `ubuntu-latest`:
1. Downloads `Godot_v4.5.2-stable_linux.x86_64.zip` (70 MB), verifies it against the release `SHA512-SUMS.txt`, and caches it.
2. Runs `tools/build_native.sh` (c-archive, cmake `.so`, IPC server).
3. Runs `bridge/proof/run_tests.sh`: both transports plus the orphan checks.

It took 35 s on the first run (VERIFIED (CI)). The job is part of `ci-ok`'s `needs` and is checked there.

What CI does not cover yet:
- **macOS runners**: the repo is private and macOS minutes cost 10×. Add a `macos-latest` job when releases need signed dylibs.
- **Windows**: needs `msys2/setup-msys2` with the UCRT64 gcc and cmake packages. It should run the same scripts from the MSYS2 shell; UNVERIFIED.
- **Linux arm64**: `ubuntu-24.04-arm` runners can run the same job unchanged; UNVERIFIED.

## 5. Build instructions

Prerequisites everywhere: Go ≥ 1.26 with cgo enabled, a C compiler, cmake ≥ 3.20, bash.

| Platform | Steps | Status |
|---|---|---|
| macOS arm64 | `xcode-select --install`; `brew install cmake`; `tools/build_native.sh`. Produces `bridge/proof/bin/libultrareal_native.macos.arm64.dylib` and `ur-proof-sim` | VERIFIED |
| macOS x86_64 (from any Mac) | `ARCH=x86_64 tools/build_native.sh` (uses `clang -arch x86_64` and `CMAKE_OSX_ARCHITECTURES`) | VERIFIED: loaded and passed under Rosetta (`arch -x86_64 Godot ...`) |
| macOS universal | Build both arches, then `lipo -create` the two dylibs and point both `.gdextension` entries at the result | UNVERIFIED (not needed for the proof) |
| Linux x86_64 | `apt install build-essential cmake`; `tools/build_native.sh` | VERIFIED (CI), ubuntu-latest, gcc |
| Linux arm64 | Same, on an arm64 host | UNVERIFIED |
| Windows x86_64 | Install MSYS2, then `pacman -S mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-cmake` and Go for Windows. In the UCRT64 shell, run `tools/build_native.sh`; it detects MINGW and emits `libultrareal_native.windows.x86_64.dll` and `ur-proof-sim.exe`. MSVC is not supported, because Go c-archives need a GNU-compatible linker | UNVERIFIED |
| Windows arm64 | Same with llvm-mingw (aarch64) as `CC` | UNVERIFIED |

Then run the proof:

```
bridge/proof/run_tests.sh            # both transports + orphan checks; exits non-zero on failure
bridge/proof/run_tests.sh --bench    # + measurements (RESULT {json} lines)
GODOT=/path/to/godot bridge/proof/run_tests.sh
```

Headless Godot loads only the extensions listed in `.godot/extension_list.cfg`, which the editor writes on import. `run_tests.sh` writes this file itself, so no import step is needed. The game project must do the same, or run `--headless --import` once.

## 6. Ownership and threading rules at the boundary

1. **Memory never changes owner.**
   - `ur_send` copies the caller's bytes into a Go slice before returning (`C.GoBytes`).
   - `ur_poll` writes into the caller's buffer only during the call.
   - The core never stores a C pointer, and C never receives a Go pointer (cgo pointer rules hold trivially).
   - In the bridge, `send` reads the `PackedByteArray` in place (no Godot-side copy). `poll` either fills an exactly sized `PackedByteArray` directly (frames ≥ 256 KiB) or copies once from a per-thread scratch buffer.
2. **Whole frames only.** `ur_send` takes exactly one frame including the u32 length prefix. Malformed frames are dropped and counted. `ur_poll` returns only whole frames, concatenated. If the next frame does not fit, it returns 0 and `ur_pending` gives the size needed. The bridge's `poll` always delivers at least one frame.
3. **Nothing blocks the caller.**
   - Replies are queued with `PushReply`, which never blocks. This matters because the thread that sends is usually the thread that polls (the Godot main thread).
   - Background producers block on backpressure inside Go only.
   - `ur_shutdown` closes the outbox first (releasing blocked producers), then waits for engine goroutines.
4. **Thread safety.** All five functions are thread-safe. `ur_send`, `ur_init` and `ur_shutdown` are serialized by one mutex; `ur_poll` and `ur_pending` are lock-free with respect to it. Godot code should still poll from one thread, the main thread or a dedicated WorkerThreadPool task. Go goroutines never call into Godot.
5. **One engine per process.** `UltrarealNative` instances share the process-wide core. `init` returns 1 if the core is already running. `shutdown` stops it, and `init` may start it again. The Go runtime itself stays loaded until the process exits.
6. **IPC lifetime.** The server prints exactly one `ULTRAREAL_SIM_LISTEN 127.0.0.1:<port>` line and accepts one connection. It exits when the connection closes, after answering `Shutdown`, or when `--parent-pid` disappears: polled every second with `kill(pid, 0)` on Unix, waited on via the process handle on Windows.

## 7. Limitations and open items

- **Proof engine only.** `core/sim.Engine` is not in this tree. It plugs in through `transport.Engine` (one line in `core/cabi/host.go`, one in the IPC main). The proof-only messages 0xF0–0xF5 are not part of `docs/PROTOCOL.md`; real peers ignore them as unknown types. Suggestion (not done): reserve 0xF0–0xFF in the protocol for diagnostics.
- **Windows is UNVERIFIED** for both mechanisms: build, `.dll` load, `OS.execute_with_pipe`, and parent watching via a process handle. **Linux arm64 is UNVERIFIED.**
- **Editor behaviour is UNVERIFIED**: `reloadable = false`, rebuilding the dylib while the editor runs, and the editor importing the project. Only headless runs were done. Expect the editor to need a restart after every native core rebuild; this is the main reason IPC is the development default.
- **Signals**: no conflict was observed, but Godot's crash handler running together with Go's signal forwarding was not exercised with an actual crash. A Go panic inside the native core aborts the Godot process; with IPC it kills only the child.
- **Allocation on the native path**: `ur_send` allocates (the copy), and the proof engine allocates one slice per reply and per blob. The real engine should pool frame buffers (see §3.5).
- **PID reuse**: `--parent-pid` polling can be fooled if the OS reuses Godot's PID within one second of its death. The TCP connection closing covers that case in practice: the SIGKILL test showed the server gone after about 100 ms.
- **Measurements**: taken on a shared, loaded dev machine in headless mode with no rendering. Frame-time numbers show relative effects, not absolute game performance. Linux numbers were not benchmarked; CI runs the correctness proof only.
- **Docs not updated**: top-level `BENCHMARKS.md`, `DECISIONS.md`, `ACCEPTANCE.md` and `PROGRESS.md` were left untouched as instructed. Their owner should pull the numbers and the decision from this report.
