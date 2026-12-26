//go:build !regiontrial

package wiring

import (
	"encoding/json"
	"strings"
	"testing"

	"ultrareal/core/proto"
	"ultrareal/core/sim/simtest"
	"ultrareal/core/store"
)

// A survey-sized world is still an ordinary single settlement in a normal
// build. Use the fast terrain fixture here, independent of the site survey.
func TestRegionLegacyWiring(t *testing.T) {
	c := client(t, newEngine(t, store.Options{}))
	c.Send(&proto.Hello{ProtoVersion: proto.Version})
	if h := simtest.Await[*proto.HelloAck](c); strings.Contains(h.CoreVersion, "regiontrial") {
		t.Fatalf("trial marker in release: %s", h.CoreVersion)
	}
	wi := c.MustOpen(proto.OpenCreate, "", `{"preset":"region","seed":"7","size_m":4096,"terrain_elevation":0.25,"water_coverage":0.12,"persistence":0}`)
	var info map[string]json.RawMessage
	if err := json.Unmarshal([]byte(wi.InfoJSON), &info); err != nil {
		t.Fatal(err)
	}
	if _, exists := info["region"]; exists || parseInfo(t, wi).Settlement == nil {
		t.Fatal("expected only the legacy settlement")
	}
}
