# Ultrareal

A procedural open-world simulation. A **Go simulation core** generates and owns
the world (terrain, settlements, buildings, structural state, environment,
population, persistence); **Godot 4.5** renders it and runs local Jolt physics.
The two exchange batched binary frames, either in-process (GDExtension) or with
the core as a child process. No server, network or external database is needed.

Status: early development. See `PROGRESS.md` for what actually works today and
`ACCEPTANCE.md` for verified vs. unverified requirements.

## Layout
`core/` Go module · `game/` Godot project · `bridge/` native GDExtension glue ·
`tools/` scripts · `docs/` protocol and reports.

## Build and test
Requirements: Go 1.26+, Godot 4.5.2 (set `GODOT=/path/to/godot` if not in the default location).

    tools/build.sh        # build the simulation core for this machine
    tools/test.sh         # everything CI runs

## Documents
`ARCHITECTURE.md` · `docs/PROTOCOL.md` · `ROADMAP.md` · `TASKS.md` ·
`DECISIONS.md` · `PROGRESS.md` · `BENCHMARKS.md` · `ACCEPTANCE.md` · `AGENTS.md`
