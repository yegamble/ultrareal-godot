//go:build regiontrial

// Package wiring assembles the in-memory regional test core for both transports.
package wiring

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"strconv"
	"strings"

	"ultrareal/core/pop"
	"ultrareal/core/proto"
	"ultrareal/core/settlement"
	"ultrareal/core/sim"
	"ultrareal/core/store"
	"ultrareal/core/world"
)

// Options deliberately replaces the normal disk-backed wiring. Neither a
// store probe nor an opener is available, even when supplied by the host.
func Options(base sim.Options, _ store.Options) sim.Options {
	if base.CoreVersion == "" {
		base.CoreVersion = "ultrareal-core dev"
	}
	base.CoreVersion += " regiontrial"
	base.OpenStore, base.StoreExists = nil, nil
	base.ValidateOpen = validateTrial
	base.Settlement = settlement.NewRegionTrial
	base.Population = pop.RegionTrialFactory
	return Components(base)
}

// Only the seed varies. Require the survey overrides and explicit persistence
// opt-out, even though the engine would disable persistence for an empty path.
func validateTrial(m *proto.OpenWorld) error {
	if m.Mode != proto.OpenCreate || m.SaveDir != "" {
		return errors.New("regiontrial requires create mode and an empty save_dir")
	}
	// encoding/json normally permits duplicate keys and case-insensitive
	// matches. Reject aliases before either decoder can apply overrides.
	dec := json.NewDecoder(strings.NewReader(m.ConfigJSON))
	if token, err := dec.Token(); err != nil || token != json.Delim('{') {
		return errors.New("regiontrial requires a config object")
	}
	seen := make(map[string]bool)
	for dec.More() {
		key, err := dec.Token()
		name, ok := key.(string)
		if err != nil || !ok || seen[name] || strings.Trim(name, "abcdefghijklmnopqrstuvwxyz_") != "" {
			return fmt.Errorf("regiontrial invalid or duplicate field %q", name)
		}
		seen[name] = true
		v, err := dec.Token()
		_, nested := v.(json.Delim)
		if err != nil || v == nil || nested {
			return fmt.Errorf("regiontrial invalid value for %q", name)
		}
		if name == "seed" {
			// The json ",string" decoder also accepts the string "null".
			seed, _ := v.(string)
			if _, err := strconv.ParseUint(seed, 10, 64); err != nil {
				return fmt.Errorf("regiontrial seed: %w", err)
			}
		}
	}
	if !seen["seed"] || !seen["preset"] {
		return errors.New("regiontrial requires preset and seed")
	}
	cfg := world.DefaultConfig("region", 0)
	dec = json.NewDecoder(strings.NewReader(m.ConfigJSON))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&cfg); err != nil {
		return fmt.Errorf("regiontrial config: %w", err)
	}
	if err := dec.Decode(new(any)); err != io.EOF {
		return errors.New("regiontrial trailing config data")
	}
	want := world.DefaultConfig("region", cfg.Seed)
	want.SizeM, want.TerrainElevation, want.WaterCoverage, want.Persistence = 4096, 0.25, 0.12, world.PersistDisabled
	if cfg != want {
		return errors.New("regiontrial requires the 4096 m region survey fixture with persistence 0")
	}
	return nil
}
