# Phase 8.4 · Country map

The map shows **planned settlement sites**. Only the base game's buildings and roads
are physical. Selecting the layer must leave the player, the simulation, save files
and generation 4 content unchanged.

## Scope

This branch starts from `13ceae0`. The separate Phase 8.3 city implementation
(`556529b`) was unavailable in this checkout and on the remote. The geography
package consumes natural terrain and uses no city-specific types. Integration
with the six city profiles and a physical cross-border journey remain open.

## Verification plan

- Check wet centres, coasts, steep land, disconnected islands and zero density.
- Trace each administered cell to its capital. Independently check province
  connectivity, stable identities and a single capital per country.
- Compare seed and worker replays, measure time, allocations and wire size.
- Request the full map on both transports, compare it with a cached reply and
  check that partial requests keep their original format.
- Inspect the actual Godot layer, including zoom, borders, labels, the ordinary
  map and a return to the player's position.
