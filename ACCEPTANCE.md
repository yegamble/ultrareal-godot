# Acceptance

PASS = executed and passed (with evidence). FAIL = executed and failed.
BLOCKED = cannot run (reason given). UNVERIFIED = not executed yet.

## Automated tests
| Test | Status | Evidence |
|---|---|---|
| Seed reproducibility | PASS | `terrain.TestSameConfigByteIdentical`, `TestFullErosionDeterministic`, `sim.TestSameSeedByteIdenticalChunks` (byte-identical ChunkData, 1 vs 4 workers); see docs/reports/core-engine.md |
| Generation-order independence | PASS | `terrain.TestGenerationOrderIndependence` (shuffled orders, 8 goroutines, forced cache eviction), `seed.TestDeriveIsPureAndOrderIndependent` |
| Chunk boundary consistency | PASS | `terrain.TestChunkEdgesBitExact` (heights, normals, splat, aux bit-equal, LOD 0-3, with edits), `TestRegionBorderContinuity`, `cmd TestEndToEndFlyOver` |
| Chunk unloading and reloading | PASS | `sim.TestUnloadReloadIdentical` (byte-identical after drop and reload) |
| Stable generated identifiers | PASS (seed level) | `seed.TestIDTopBitClearNonZero`, `TestDeriveGolden` (frozen values); per-entity ids of buildings/props come with settlement integration |
| Persistent damage restoration | UNVERIFIED | |
| Terrain modification restoration | PASS (engine level) | `sim.TestTerrainEditReissueAndPersist`: edit re-issues all 4 affected chunks (version+1), survives unload/reload and Save -> new engine -> Load byte-identically, using a commit-semantics test store; real disk store integration pending (`core/store`) |
| Building reconstruction | UNVERIFIED | |
| Save corruption detection | UNVERIFIED | |
| Interrupted save recovery | UNVERIFIED | |
| Save migration | UNVERIFIED | |
| Physics stability | UNVERIFIED | |
| Memory leaks | UNVERIFIED | |
| Resource cleanup | PASS (goroutines) | `stream.TestNoGoroutineLeak`, `sim.TestShutdownAndNoLeaks`, `cmd TestDisconnectEndsServer`, `TestExecParentDeath`; memory over long runs not yet measured |
| Long-running simulation | UNVERIFIED | |
| NPC navigation | UNVERIFIED | |
| Vegetation determinism and seams | PASS | `veg.TestDeterministicAndSeedSensitive`, `TestOrderAndGoroutineIndependence`, `TestSpacingHoldsAcrossChunkBorders`, `TestEachPlantInExactlyOneChunk`, `TestLODSubsetsKeepIndices`; docs/reports/core-veg-env.md |
| Vegetation exclusion (roads, buildings, driveways, water) | PASS | `veg.TestSettlementExclusion` (real settle.Plan), `TestNothingUnderWaterAndRiparianStructure`, `cmd TestSettlementVegetationFactorReachesVegetation` |
| Environment determinism / tick-size independence | PASS | `env.TestTickSizeIndependence`, `TestDeterministicPerSeed`, `TestYearFastForward` (a year at 10^4x), `TestSmoothnessBounds` |
| Solar position | PASS | `env.TestSunPositionKnownCases`, `TestDeclinationKnownValues`, `TestPolarDayAndNight` |
| Environment save and resume | PASS (engine level, test store) | `env.TestPersistenceRoundTrip`, `cmd TestComponentsWiredEndToEnd` (Save -> new engine -> Load resumes weather/snow and vegetation deltas) |
| Coordinate precision | PASS | `coords.TestFloatingOriginPrecisionFarAway` (< 0.5 mm round trip at 10,000 km and 1.3e11 m from the origin) |
| World streaming | PASS (core) | `cmd TestEndToEndFlyOver` (real TCP server, 1 km² world, all 256 chunks delivered), `TestExecBinary`, `stream.*` (priority, cancellation, backpressure, hysteresis); Godot-side rendering not yet |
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
| Deterministic generation from a seed | PASS (terrain) |
| Parallel chunk generation | PASS |
| Background streaming | PASS (core side) |
| Stable frame times | UNVERIFIED |
| Real-time Godot physics | UNVERIFIED |
| Persistent object displacement | UNVERIFIED |
| Persistent environmental damage | UNVERIFIED |
| Save and reload | UNVERIFIED |
| Independent Go unit tests | PASS |
| End-to-end Godot integration tests | UNVERIFIED |

## Known gaps against the specification
- Photorealistic human characters need high-quality skeletal assets; none are available on this machine (no Blender, little disk). First version will be procedural and is not expected to meet the realism bar.
- "Reference desktop" 60 FPS target cannot be verified on the available hardware (laptop SoC).
- Windows and Linux runtime behaviour can only be verified through CI, not interactively.
