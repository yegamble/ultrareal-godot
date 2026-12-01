package wiring

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"math"
	"slices"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/settle"
	"ultrareal/core/sim"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
	"ultrareal/core/terrain"
	"ultrareal/core/world"
)

// testTerrain shrinks erosion work so the integration tests stay fast under
// -race (full erosion is covered by the terrain tests and the binary e2e).
var testTerrain = terrain.Options{ErosionIterations: 1, RegionCellM: 64}

// suburbCfg is a 1 km suburb; persistence as given.
func suburbCfg(persist world.PersistenceMode) string {
	return `{"seed":"42","preset":"suburb","persistence":` + string(rune('0'+persist)) + `}`
}

func newEngine(t testing.TB, so store.Options) *sim.Engine {
	t.Helper()
	opts := Options(sim.Options{TerrainOptions: testTerrain, Workers: 3, CoreVersion: "wiring-test"}, so)
	e := sim.New(opts)
	t.Cleanup(func() { e.Close() })
	return e
}

func client(t testing.TB, e *sim.Engine) *simtest.Client { return simtest.NewEngine(t, e) }

// info decodes WorldInfo.info_json.
type worldInfo struct {
	Spawn       [3]float64       `json:"spawn"`
	Settlement  *settle.Summary  `json:"settlement"`
	Materials   []map[string]any `json:"materials"`
	PropKinds   []map[string]any `json:"prop_kinds"`
	Persistence string           `json:"persistence"`
	Viewer      *struct {
		Pos [3]float64 `json:"pos"`
	} `json:"viewer"`
	Corrupt []struct {
		CX, CZ int32
		Layer  string `json:"layer"`
	} `json:"corrupt"`
	SimTimeS float64 `json:"sim_time_s"`
}

func parseInfo(t testing.TB, wi *proto.WorldInfo) worldInfo {
	t.Helper()
	var i worldInfo
	if err := json.Unmarshal([]byte(wi.InfoJSON), &i); err != nil {
		t.Fatalf("info_json: %v", err)
	}
	return i
}

// frameNoVersion returns a chunk frame with its version field zeroed (the
// version keeps increasing across resets within a session).
func frameNoVersion(f []byte) []byte {
	g := bytes.Clone(f)
	// frame header 12 + cx 4 + cz 4 + lod 1 + detail 1 -> version at 22
	binary.LittleEndian.PutUint32(g[22:], 0)
	return g
}

// firstBuilding returns the first detail-1 chunk (in sorted order) holding
// a building, and that building.
func firstBuilding(c *simtest.Client) (world.ChunkCoord, proto.Building, bool) {
	keys := sortedKeys(c.Data)
	for _, k := range keys {
		if d := c.Data[k]; d.Detail == 1 && d.Buildings != nil && len(d.Buildings.Buildings) > 0 {
			return k, d.Buildings.Buildings[0], true
		}
	}
	return world.ChunkCoord{}, proto.Building{}, false
}

func sortedKeys[V any](m map[world.ChunkCoord]V) []world.ChunkCoord {
	ks := make([]world.ChunkCoord, 0, len(m))
	for k := range m {
		ks = append(ks, k)
	}
	slices.SortFunc(ks, func(a, b world.ChunkCoord) int {
		if a.X != b.X {
			return int(a.X - b.X)
		}
		return int(a.Z - b.Z)
	})
	return ks
}

// firstProp returns a generated prop seen at detail 1, with its chunk.
func firstProp(c *simtest.Client) (world.ChunkCoord, proto.Prop, bool) {
	for _, k := range sortedKeys(c.Data) {
		if d := c.Data[k]; d.Props != nil {
			for _, p := range d.Props.Props {
				if p.ID&uint64(world.RuntimeIDBit) == 0 {
					return k, p, true
				}
			}
		}
	}
	return world.ChunkCoord{}, proto.Prop{}, false
}

func near(a, b [3]float64, d float64) bool {
	return math.Abs(a[0]-b[0]) <= d && math.Abs(a[2]-b[2]) <= d
}
