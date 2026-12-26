//go:build regiontrial

package settlement

import (
	"context"
	"errors"

	"ultrareal/core/settle"
	"ultrareal/core/sim"
	"ultrareal/core/world"
)

// NewRegionTrial shares chunk production and event handling with the ordinary
// settlement layer. The trial has no on-disk content or migration path.
func NewRegionTrial(ctx context.Context, w sim.WorldContext) (sim.Settlement, error) {
	if w.Config.Persistence != world.PersistDisabled || w.SettlementIndexGen != 0 {
		return nil, errors.New("regiontrial does not support saved worlds")
	}
	plan, err := settle.NewRegionPlan(ctx, w.Terrain)
	if err != nil {
		return nil, err
	}
	l, err := layerWithPlan(w, plan)
	if err != nil {
		return nil, err
	}
	return l, nil
}
