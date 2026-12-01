package wiring

import (
	"context"

	"ultrareal/core/env"
	"ultrareal/core/pop"
	"ultrareal/core/sim"
	"ultrareal/core/veg"
	"ultrareal/core/world"
)

// Components fills in the world components this build provides when
// the caller (tests) did not supply its own: vegetation (core/veg; the
// settlement's vegetation factor is passed by the engine when a settlement
// is configured), the environment model (core/env) and the population
// (core/pop, on the settlement plan).
func Components(o sim.Options) sim.Options {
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
	if o.Population == nil {
		o.Population = pop.Factory
	}
	return o
}
