package settle

// Compact one-bedroom plan informed by HABS CA-2341-C and D. A full-width
// living room faces the street. A small lobby keeps the bathroom off the
// kitchen and gives the bedroom a private entrance. Retain the same
// buildable rectangle and wing connections as other single-storey houses.
func (h *house) bungalow(x0, z0, x1, z1 float64) {
	h.compact = true
	// Rear row, from left to right: kitchen, bath/lobby, bedroom.
	left := snap(x0 + 0.47*(x1-x0-2.1-2*partT))
	a := left + partT
	b := a + 2.1
	right := b + partT
	split := snap(z0 + 1.85)
	front := snap(z1 - 3.05)
	room := func(t RoomType, x0, z0, x1, z1 float64) {
		h.b.Rooms = append(h.b.Rooms, Room{Type: t, Floor: floorY(0), X0: x0, Z0: z0, X1: x1, Z1: z1})
	}
	room(RoomHall, a, split+partT, b, front-partT)
	room(RoomLiving, x0, front, x1, z1)
	room(RoomKitchen, x0, z0, left, front-partT)
	room(RoomBedroom, right, z0, x1, front-partT)
	room(RoomBathroom, a, z0, b, split)
	h.hall = []hallInfo{{x0: a, x1: b, room: 0}}
	h.walls = append(h.walls,
		wallLine{axis: 0, c0: front - partT, c1: front, a: x0, b: x1, kind: wallPartition},
		wallLine{axis: 1, c0: left, c1: a, a: z0, b: front - partT, kind: wallPartition},
		wallLine{axis: 1, c0: b, c1: right, a: z0, b: front - partT, kind: wallPartition},
		wallLine{axis: 0, c0: split, c1: split + partT, a: a, b: b, kind: wallPartition})
}

func (h *house) bungalowDoors() {
	r := h.b.Rooms
	x := snap((r[0].X0 + r[0].X1) * 0.5)
	h.addDoor(0, sideFront, x-0.45, x+0.45, 1, DoorInterior, 2.05)
	h.addDoor(0, sideBack, x-0.4, x+0.4, 4, DoorInterior, 2.05)
	h.addDoor(0, sideRight, r[0].Z0+0.45, r[0].Z0+1.3, 3, DoorInterior, 2.05)
	h.addDoor(2, sideFront, r[2].X1-1.45, r[2].X1-0.55, 1, DoorInterior, 2.05)
	h.placeOnExterior(1, sideFront, 0.95, DoorFront, 2.1)
	h.placeOnExterior(2, sideBack, 0.9, DoorBack, 2.1)
}
