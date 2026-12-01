// Package wiring assembles the production engine: it plugs the concrete
// components (core/store persistence, the settlement layer, and later
// vegetation and environment) into sim.Options. Both transports
// (cmd/ultrareal-sim over TCP, cabi over the C ABI) build their engine
// through Options, so they serve the same engine.
package wiring

import (
	"ultrareal/core/settlement"
	"ultrareal/core/sim"
	"ultrareal/core/store"
)

// Options returns base with every component that base leaves unset wired
// in: the disk store (with so) and the settlement layer.
func Options(base sim.Options, so store.Options) sim.Options {
	if base.OpenStore == nil {
		base.OpenStore = OpenStore(so)
		base.StoreExists = StoreExists
	}
	if base.Settlement == nil {
		base.Settlement = settlement.New
	}
	return base
}
