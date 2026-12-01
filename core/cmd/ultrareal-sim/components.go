package main

import (
	"context"

	"ultrareal/core/env"
	"ultrareal/core/sim"
	"ultrareal/core/veg"
	"ultrareal/core/world"
)

// withComponents fills in the world components this build provides when
// the caller (tests) did not supply its own: vegetation (core/veg; the
// settlement's vegetation factor is passed by the engine when a settlement
// is configured) and the environment model (core/env).
func withComponents(o sim.Options) sim.Options {
	if o.Vegetation == nil {
		o.Vegetation = veg.Factory(veg.Options{})
	}
	if o.Environment == nil {
		o.Environment = func(ctx context.Context, cfg world.Config, simTime float64) (sim.Environment, error) {
			m, err := env.Factory(ctx, cfg, simTime)
			if err != nil {
				return nil, err // no typed-nil interface
			}
			return m, nil
		}
	}
	return o
}
