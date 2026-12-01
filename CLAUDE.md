# Ultrareal

Procedural world simulation: Go core (authoritative simulation) + Godot 4.5 (rendering, local Jolt physics).

- Contract: `ARCHITECTURE.md`, `docs/PROTOCOL.md`. Rules: `AGENTS.md` (branch + PR + green CI, commit often).
- State of the work: `PROGRESS.md`, `TASKS.md`, `ACCEPTANCE.md`, `BENCHMARKS.md`, `DECISIONS.md`, `ROADMAP.md`.
- Run all checks: `tools/test.sh`. Godot binary: `/Applications/Godot.app/Contents/MacOS/Godot` (4.5.2), override with `GODOT=`.
- Go lives in `core/` (module `ultrareal/core`); run `go` commands from there.
- Dev machine: Apple M2, 24 GB RAM, very little free disk. Keep artifacts small.
