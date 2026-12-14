# Astra 02 · Connect the Tern Coast

**Assigned to Astra on R1 dba41b5.** Implement the smallest playable R2 network on the existing 4,096 m survey. Prove it on seed 7 and holdout 42, both with production erosion. [Design](README.md) · [Review gates](review.md). No R3 growth, freight, public preset, config selector, migration or save support.

## Assignment

Own the construction of a single immutable plan in new `core/settle/region*.go` files. Expose `NewRegionPlan(ctx context.Context, g *terrain.Generator) (*Plan,error)` and `(*Plan).Region() *RegionInfo` (nil on legacy plans). Add one private pointer to Plan. RegionInfo has ID world.EntityID and Sites [3]region.Site in role order. Keep existing APIs, grade index, road meshes, physical houses, props and chunk ownership. One accessible occupied frontage per site suffices at this stage. Use stable child keys from site identities. No change to ordinary NewPlan or legacy seeds.

1. Call region.Select once. A supporting search task supplies `region.NewRouter(ctx,g)`, then `(*Router).Connect(ctx, [3]Point) (Network,error)`. Point has X,Z int in world metres. Network has Entry []Point (boundary first, ending at a site) and Links [2][]Point (site pairs). Try site centres then a deterministic alternative entrance on the local alignment per site, all on the 8 m grid. Bound retries to eight combinations per triple and eight triples with one shared 8M expansion counter. Refuse exhaustion and cancellation explicitly.
2. Follow the [corridor cost, reserve and grade rules](README.md#generation-and-ownership). Split shared paths and junctions, pin heights, preserve the perpendicular entry as road 0. Verify the final profile, full dry widths, crossings, lot clearances and junctions. Do not call legacy fallbacks that can break a connection. Attach a short local road with a fitted residential lot and real entrance per site. Reject invalid plans. Keep regional road count ≤96 and buildings ≤180.
3. Add focused tests for success, rejection, cancellation and identity determinism, plus a warm allocation benchmark. Report selected alternatives, measured grades, retry counts, costs and any unresolved defect to the reviewer. Do not approve your own work.

## Integration and independent verification

Supporting tasks own the bounded 8 m router, test-only wiring, graph proof and traversal runner. The reviewer independently checks the published plan against original terrain and streamed chunks, executes both transports and records the [functional, performance and visual gates](review.md). Test-only cores advertise regiontrial before any open. Refuse paths and persistence. Publish version 1, decimal region and site IDs, name, role, centre, radius, homes and exact float64 main sidewalk coordinates via the population hook. No new protocol frames, generation bump or durable data.

Require six directed shortest paths without off-network legs, real floor contacts in both directions, reloads and rebases. Measure cold open median ≤25 s and each ≤45 s, warm chunk p95 ≤12 ms, walk p95 ≤5 ms and the documented wire caps. Capture actual junctions and uninterrupted approaches, and compare rendered timings with controls. A passing solver alone cannot close R2. Record missing or failed gates individually and return specific corrections. Keep the working game and its test suite green.
