// Package pop simulates the population of a settlement: procedurally
// generated residents with identities, homes and households, their daily
// routines, and pedestrian movement on a walkway graph built from the
// settlement plan.
//
// Everything is a pure function of the world seed, the settlement plan,
// the calendar/weather (Sky) and a short list of persisted deviations
// (households displaced from a destroyed home):
//
//   - Census: one household of 1-5 people per occupied dwelling, generated from
//     (seed, building id); identities (appearance, name) are regenerated on
//     demand and never stored.
//   - Graph: sidewalks of every street (both sides), crossings at junctions
//     and across junction mouths, turning-circle rings, paths from front
//     doors to the sidewalk, park paths, and a portal where the entry road
//     leaves the settlement (people going "off the map" walk there).
//   - Buildings: indoor spots (beds, seats, desks) and door-to-door routes
//     through rooms and stairs, so nobody walks through a wall.
//   - Plans: a day plan per person and day (sleep, home, commute, work or
//     school locally or off the map, shopping, appointments, leisure walks, visits), weather- and
//     daylight-aware. A person's activity and position at any sim time is
//     evaluated in closed form from the plan (the "far" tier: nothing is
//     stepped).
//   - Near tier: people inside the viewer's detail radius (nearest first, up
//     to a cap) are advanced every Tick on the same legs with simple local
//     avoidance; entering the near tier places a person exactly where the
//     plan says.
//
// The Population type implements sim.Population (NpcIdentity, NpcPlace and
// NpcBatch pushes; see docs/PROTOCOL.md).
package pop
