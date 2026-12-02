package settlement

import (
	"cmp"
	"fmt"
	"math"
	"slices"

	"ultrareal/core/proto"
	"ultrareal/core/sim"
	"ultrareal/core/stream"
	"ultrareal/core/structure"
	"ultrareal/core/world"
)

// ApplyEvent implements sim.Settlement. Godot/Jolt outcomes are
// authoritative: poses are stored as reported, never re-simulated.
//
//   - ObjectMoved: the prop's pose is stored in the chunk that now contains
//     it, which owns it from then on; a generated prop is no longer
//     generated at its origin (tombstone there). Flags |= moved_from_origin.
//   - ObjectSpawned: a player-placed prop (flags player_placed) with a
//     runtime id (the engine allocates one when the client sent 0).
//   - ObjectRemoved: generated props get a tombstone at their origin,
//     moved and spawned ones lose their entry.
//   - ComponentDamaged (damage 0..1 added) / ComponentDestroyed (removed,
//     state 3, also from detached: the client shattered a piece of debris;
//     its resting pose is dropped) / DebrisSettled (detached, resting pose
//     stored): the building state is updated, core/structure solves it to
//     a fixed point and a StructuralUpdate lists every component whose
//     state changed (2 = detached, 1 = damaged, 3 = removed, 0 never).
//     A foundation (structure.Ground) is never detached by damage: at
//     damage 1 it stays in place, damaged, and still carries its load.
//   - DebrisMoving (detached, in flight: pose, velocity, flags stored,
//     replacing a settled pose; DebrisSettled replaces it in turn): the
//     client's report of a piece still moving, at a save or when a settled
//     piece is woken up.
//
// Every event that changes something re-issues the sections it changed of
// the chunks it changed (BUILDINGS + DEBRIS, or PROPS). Reports that change
// nothing - duplicates, damage to a piece that is already gone, a debris
// pose equal to the stored one, a pose for a component that was destroyed
// meanwhile (fragments are not persistent) - are accepted and return the
// zero Effect.
func (l *Layer) ApplyEvent(ev *proto.Event) (sim.Effect, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	switch ev.Kind {
	case proto.EvObjectMoved:
		return l.moveProp(world.EntityID(ev.ID), pose{ev.Pos, ev.Rot})
	case proto.EvObjectSpawned:
		return l.spawnProp(world.EntityID(ev.ID), ev.ObjKind, pose{ev.Pos, ev.Rot})
	case proto.EvObjectRemoved:
		return l.removeProp(world.EntityID(ev.ID))
	case proto.EvComponentDamaged, proto.EvComponentDestroyed, proto.EvDebrisSettled, proto.EvDebrisMoving:
		return l.buildingEvent(ev)
	case proto.EvDoorState:
		return l.doorEvent(ev)
	}
	return sim.Effect{}, fmt.Errorf("settlement: event kind %v not handled here", ev.Kind)
}

func (l *Layer) checkPose(p pose) (world.ChunkCoord, error) {
	if !finitePose(p) {
		return world.ChunkCoord{}, fmt.Errorf("settlement: invalid pose %v %v", p.Pos, p.Rot)
	}
	c := world.ChunkOf(p.Pos[0], p.Pos[2])
	if !c.InBounds(l.cfg.SizeM) {
		return c, fmt.Errorf("settlement: position %v is outside the world", p.Pos)
	}
	return c, nil
}

// touch marks chunks changed (stored delta stale) and returns them.
func (l *Layer) touch(cs ...world.ChunkCoord) []world.ChunkCoord {
	out := make([]world.ChunkCoord, 0, len(cs))
	for _, c := range cs {
		if !slices.Contains(out, c) {
			out = append(out, c)
			l.dirty[c] = struct{}{}
		}
	}
	return out
}

// takeEntry removes and returns the entry of id from its owning chunk.
func (l *Layer) takeEntry(id world.EntityID) (propEntry, world.ChunkCoord, bool) {
	c, ok := l.owner[id]
	if !ok {
		return propEntry{}, c, false
	}
	ps := l.props[c]
	i, _ := slices.BinarySearchFunc(ps, id, func(p propEntry, id world.EntityID) int { return cmp.Compare(p.ID, id) })
	e := ps[i]
	ps = slices.Delete(slices.Clone(ps), i, i+1) // copy: FillChunk readers may hold the old slice
	if len(ps) == 0 {
		delete(l.props, c)
	} else {
		l.props[c] = ps
	}
	delete(l.owner, id)
	return e, c, true
}

// putEntry stores e in chunk c.
func (l *Layer) putEntry(c world.ChunkCoord, e propEntry) {
	ps := l.props[c]
	i, _ := slices.BinarySearchFunc(ps, e.ID, func(p propEntry, id world.EntityID) int { return cmp.Compare(p.ID, id) })
	l.props[c] = slices.Insert(slices.Clone(ps), i, e)
	l.owner[e.ID] = c
}

// Sections changed by settlement events.
var (
	propSections     = stream.SectionsOf(proto.SecProps)
	buildingSections = stream.SectionsOf(proto.SecBuildings, proto.SecDebris, proto.SecMoving)
)

func (l *Layer) moveProp(id world.EntityID, p pose) (sim.Effect, error) {
	nc, err := l.checkPose(p)
	if err != nil {
		return sim.Effect{}, err
	}
	if oc, ok := l.owner[id]; ok && oc == nc {
		if e := l.entry(oc, id); e.Flags&flagMoved != 0 && e.pose == p {
			return sim.Effect{}, nil // the stored pose (an echo of the last report)
		}
	}
	var changed []world.ChunkCoord
	e, oc, ok := l.takeEntry(id)
	switch {
	case ok:
		changed = append(changed, oc)
	default:
		gi, gen := l.genIdx[id]
		if !gen {
			return sim.Effect{}, fmt.Errorf("settlement: unknown object %#x", uint64(id))
		}
		if _, removed := l.gone[id]; removed {
			return sim.Effect{}, fmt.Errorf("settlement: object %#x was removed", uint64(id))
		}
		l.gone[id] = struct{}{}
		changed = append(changed, l.originOf(gi))
		e = propEntry{ID: id, Kind: l.plan.Props()[gi].Kind}
	}
	e.Flags |= flagMoved
	e.pose = p
	l.putEntry(nc, e)
	return sim.Effect{Chunks: l.touch(append(changed, nc)...), Sections: propSections}, nil
}

// entry returns the entry of id in chunk c (it must be there).
func (l *Layer) entry(c world.ChunkCoord, id world.EntityID) propEntry {
	ps := l.props[c]
	i, _ := slices.BinarySearchFunc(ps, id, func(p propEntry, id world.EntityID) int { return cmp.Compare(p.ID, id) })
	return ps[i]
}

func (l *Layer) spawnProp(id world.EntityID, kind uint16, p pose) (sim.Effect, error) {
	c, err := l.checkPose(p)
	if err != nil {
		return sim.Effect{}, err
	}
	switch {
	case id&world.RuntimeIDBit == 0:
		return sim.Effect{}, fmt.Errorf("settlement: spawned object id %#x is not a runtime id", uint64(id))
	case int(kind) >= len(l.kinds):
		return sim.Effect{}, fmt.Errorf("settlement: unknown prop kind %d", kind)
	}
	if _, exists := l.owner[id]; exists {
		return sim.Effect{}, fmt.Errorf("settlement: object %#x already exists", uint64(id))
	}
	l.putEntry(c, propEntry{ID: id, Kind: kind, Flags: flagPlayerPlaced, pose: p})
	return sim.Effect{Chunks: l.touch(c), Sections: propSections}, nil
}

func (l *Layer) removeProp(id world.EntityID) (sim.Effect, error) {
	var changed []world.ChunkCoord
	_, oc, had := l.takeEntry(id)
	if had {
		changed = append(changed, oc)
	}
	if gi, gen := l.genIdx[id]; gen {
		if _, removed := l.gone[id]; removed && !had {
			return sim.Effect{}, nil // already removed: a duplicate report
		}
		l.gone[id] = struct{}{}
		changed = append(changed, l.originOf(gi))
	} else if !had {
		return sim.Effect{}, fmt.Errorf("settlement: unknown object %#x", uint64(id))
	}
	return sim.Effect{Chunks: l.touch(changed...), Sections: propSections}, nil
}

func (l *Layer) buildingEvent(ev *proto.Event) (sim.Effect, error) {
	b, _ := l.building(world.EntityID(ev.Building))
	if b == nil {
		return sim.Effect{}, fmt.Errorf("settlement: unknown building %#x", ev.Building)
	}
	bs, err := l.stateFor(b)
	if err != nil {
		return sim.Effect{}, err
	}
	i := int(ev.Component)
	if i >= bs.model.Len() {
		return sim.Effect{}, fmt.Errorf("settlement: building %#x has no component %d", ev.Building, ev.Component)
	}
	st := bs.st
	l.before = append(l.before[:0], st.Status...)
	oldDamage := st.Damage[i]
	oldPose, hadPose := bs.debris[uint32(i)]
	oldMove, hadMove := bs.moving[uint32(i)]
	switch ev.Kind {
	case proto.EvComponentDamaged:
		d := float64(ev.Value)
		if math.IsNaN(d) || d < 0 {
			return sim.Effect{}, fmt.Errorf("settlement: damage %v", ev.Value)
		}
		bs.model.AddDamage(st, i, math.Min(d, 1)) // no-op for detached or removed pieces; a foundation is wrecked in place
	case proto.EvComponentDestroyed:
		st.Remove(i)
		delete(bs.debris, uint32(i)) // fragments of a destroyed piece are not persistent
		delete(bs.moving, uint32(i))
	case proto.EvDebrisSettled:
		p := pose{ev.Pos, ev.Rot}
		if !finitePose(p) {
			return sim.Effect{}, fmt.Errorf("settlement: invalid debris pose %v %v", p.Pos, p.Rot)
		}
		if st.Status[i] == structure.Removed {
			break // destroyed meanwhile (late report): it leaves no debris
		}
		if st.Status[i].Alive() { // Godot saw it fall: it is detached
			st.Status[i] = structure.Detached
		}
		bs.debris[uint32(i)] = p
		delete(bs.moving, uint32(i))
	case proto.EvDebrisMoving:
		m := moving{pose: pose{ev.Pos, ev.Rot}, lin: ev.LinVel, ang: ev.AngVel, flags: ev.Flags}
		if !validMoving(m) {
			return sim.Effect{}, fmt.Errorf("settlement: invalid moving debris %v %v %v %v flags %d", ev.Pos, ev.Rot, ev.LinVel, ev.AngVel, ev.Flags)
		}
		if st.Status[i] == structure.Removed {
			break // destroyed meanwhile (late report)
		}
		if st.Status[i].Alive() { // Godot simulates it as debris: it is detached
			st.Status[i] = structure.Detached
		}
		bs.moving[uint32(i)] = m
		delete(bs.debris, uint32(i))
	}
	newPose, hasPose := bs.debris[uint32(i)]
	newMove, hasMove := bs.moving[uint32(i)]
	if st.Status[i] == l.before[i] && st.Damage[i] == oldDamage && hasPose == hadPose && newPose == oldPose &&
		hasMove == hadMove && newMove == oldMove {
		return sim.Effect{}, nil // nothing changed: duplicate or late report
	}
	l.sv.Solve(bs.model, st)
	l.ver.Add(1)
	var changes []proto.ComponentChange
	for k, s := range st.Status {
		if s != l.before[k] {
			changes = append(changes, proto.ComponentChange{Component: uint32(k), NewState: uint8(s)})
			if !s.Alive() {
				delete(bs.open, uint32(k)) // a fallen or destroyed door is neither open nor closed
			}
		}
	}
	eff := sim.Effect{Chunks: l.touch(world.ChunkOf(b.Origin[0], b.Origin[2])), Sections: buildingSections}
	if len(changes) > 0 {
		eff.Structural = []proto.StructuralUpdate{{Building: ev.Building, Changes: changes}}
	}
	return eff, nil
}

// doorEvent applies DoorState: a door (kind 7) that is still in place is
// left open (1) or closed (0). It changes no structure; the BUILDINGS
// record carries the state as component flag proto.CompOpen.
func (l *Layer) doorEvent(ev *proto.Event) (sim.Effect, error) {
	b, bi := l.building(world.EntityID(ev.Building))
	if b == nil {
		return sim.Effect{}, fmt.Errorf("settlement: unknown building %#x", ev.Building)
	}
	if !l.isDoor(bi, ev.Component) {
		return sim.Effect{}, fmt.Errorf("settlement: component %d of building %#x is not a door", ev.Component, ev.Building)
	}
	if ev.Open > 1 {
		return sim.Effect{}, fmt.Errorf("settlement: door state %d", ev.Open)
	}
	bs, err := l.stateFor(b)
	if err != nil {
		return sim.Effect{}, err
	}
	k := ev.Component
	if open := ev.Open == 1; !bs.st.Status[k].Alive() || bs.open[k] == open {
		return sim.Effect{}, nil // unchanged, or the door is gone
	} else if open {
		bs.open[k] = true
	} else {
		delete(bs.open, k)
	}
	return sim.Effect{Chunks: l.touch(world.ChunkOf(b.Origin[0], b.Origin[2])), Sections: buildingSections}, nil
}

// ResetChunks implements sim.Settlement. Resetting chunk c restores the
// generated content of c: its buildings lose all damage and debris, its
// generated props return to their origin (their entries elsewhere are
// dropped), props that came from other chunks return home and
// player-placed props in c are deleted. cs == nil resets the whole world.
// It returns every chunk whose content changed (c and the chunks props
// were taken from or returned to).
func (l *Layer) ResetChunks(cs []world.ChunkCoord) ([]world.ChunkCoord, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if cs == nil {
		return l.resetAllLocked()
	}
	var changed []world.ChunkCoord
	for _, c := range cs {
		l.dirty[c] = struct{}{} // also deletes a record that failed to load
		had := false
		if l.plan != nil {
			for _, b := range l.plan.BuildingsIn(c) {
				if bs := l.blds[b.ID]; bs != nil {
					had = had || !bs.trivial()
					delete(l.blds, b.ID)
				}
			}
			for _, p := range l.plan.PropsIn(c) {
				if _, gone := l.gone[p.ID]; !gone {
					continue
				}
				had = true
				delete(l.gone, p.ID)
				if _, oc, ok := l.takeEntry(p.ID); ok && oc != c {
					changed = append(changed, l.touch(oc)...)
				}
			}
		}
		for _, e := range slices.Clone(l.props[c]) {
			had = true
			l.takeEntry(e.ID)
			if gi, gen := l.genIdx[e.ID]; gen {
				delete(l.gone, e.ID)
				if o := l.originOf(gi); o != c {
					changed = append(changed, l.touch(o)...)
				}
			}
		}
		if had {
			changed = append(changed, c)
		}
	}
	l.ver.Add(1)
	slices.SortFunc(changed, cmpChunk)
	return slices.Compact(changed), nil
}

func (l *Layer) resetAllLocked() ([]world.ChunkCoord, error) {
	var changed []world.ChunkCoord
	for id, bs := range l.blds {
		if !bs.trivial() {
			changed = append(changed, world.ChunkOf(bs.b.Origin[0], bs.b.Origin[2]))
		}
		delete(l.blds, id)
	}
	for id := range l.gone {
		changed = append(changed, l.originOf(l.genIdx[id]))
	}
	for c := range l.props {
		changed = append(changed, c)
	}
	clear(l.gone)
	clear(l.props)
	clear(l.owner)
	for _, c := range changed {
		l.dirty[c] = struct{}{}
	}
	if l.store != nil { // every stored record goes, including unreadable ones
		stored, err := l.store.Chunks()
		if err != nil {
			return changed, fmt.Errorf("list settlement deltas: %w", err)
		}
		for _, c := range stored {
			l.dirty[c] = struct{}{}
		}
	}
	l.ver.Add(1)
	slices.SortFunc(changed, cmpChunk)
	return slices.Compact(changed), nil
}
