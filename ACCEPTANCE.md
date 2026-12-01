# Acceptance

PASS = executed and passed (with evidence). FAIL = executed and failed.
BLOCKED = cannot run (reason given). UNVERIFIED = not executed yet.

## Automated tests
| Test | Status | Evidence |
|---|---|---|
| Seed reproducibility | UNVERIFIED | |
| Generation-order independence | UNVERIFIED | |
| Chunk boundary consistency | UNVERIFIED | |
| Chunk unloading and reloading | UNVERIFIED | |
| Stable generated identifiers | UNVERIFIED | |
| Persistent damage restoration | UNVERIFIED | |
| Terrain modification restoration | UNVERIFIED | |
| Building reconstruction | UNVERIFIED | |
| Save corruption detection | UNVERIFIED | |
| Interrupted save recovery | UNVERIFIED | |
| Save migration | UNVERIFIED | |
| Physics stability | UNVERIFIED | |
| Memory leaks | UNVERIFIED | |
| Resource cleanup | UNVERIFIED | |
| Long-running simulation | UNVERIFIED | |
| NPC navigation | UNVERIFIED | |
| Coordinate precision | UNVERIFIED | |
| World streaming | UNVERIFIED | |
| Cross-platform compatibility | UNVERIFIED | only cross-compilation of the Go core is checked in CI so far |

## Benchmark scenes
| Scene | Status |
|---|---|
| Forest | UNVERIFIED |
| Residential neighbourhood | UNVERIFIED |
| Dense urban | UNVERIFIED |
| Destructible building | UNVERIFIED |
| Large NPC population | UNVERIFIED |
| Extensive terrain | UNVERIFIED |
| Planetary streaming | UNVERIFIED |

## First milestone (Go-first integration)
| Item | Status |
|---|---|
| Deterministic generation from a seed | UNVERIFIED |
| Parallel chunk generation | UNVERIFIED |
| Background streaming | UNVERIFIED |
| Stable frame times | UNVERIFIED |
| Real-time Godot physics | UNVERIFIED |
| Persistent object displacement | UNVERIFIED |
| Persistent environmental damage | UNVERIFIED |
| Save and reload | UNVERIFIED |
| Independent Go unit tests | UNVERIFIED |
| End-to-end Godot integration tests | UNVERIFIED |

## Known gaps against the specification
- Photorealistic human characters need high-quality skeletal assets; none are available on this machine (no Blender, little disk). First version will be procedural and is not expected to meet the realism bar.
- "Reference desktop" 60 FPS target cannot be verified on the available hardware (laptop SoC).
- Windows and Linux runtime behaviour can only be verified through CI, not interactively.
