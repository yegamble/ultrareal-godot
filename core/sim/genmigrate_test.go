package sim

import (
	"errors"
	"strings"
	"testing"
)

// TestPlanMigration covers the policy table: compatible chains migrate in
// order, an incompatible or missing step pins a save with deltas and
// regenerates one without, a newer save is refused.
func TestPlanMigration(t *testing.T) {
	ok := func(from uint32) GenStep { return GenStep{From: from, Changed: "x"} }
	bad := func(from uint32) GenStep { return GenStep{From: from, Changed: "x", Incompatible: "plan changed"} }
	deltas := func(v bool) func() (bool, error) { return func() (bool, error) { return v, nil } }
	cases := []struct {
		name        string
		from, to    uint32
		steps       []GenStep
		deltas      bool
		wantSteps   int
		regenerate  bool
		wantStatus  string // LegacyGenerationError status, "" = success
		wantErrText string
	}{
		{"current", 3, 3, nil, true, 0, false, "", ""},
		{"compatible chain", 1, 3, []GenStep{ok(2), ok(1)}, true, 2, false, "", ""},
		{"incompatible with deltas", 1, 3, []GenStep{ok(1), bad(2)}, true, 0, false, legacyPinned, "2 -> 3: plan changed"},
		{"incompatible without deltas", 1, 3, []GenStep{ok(1), bad(2)}, false, 2, true, "", ""},
		{"missing step", 1, 3, []GenStep{ok(1)}, true, 0, false, legacyPinned, "no migration step from gen_version 2 to 3"},
		{"newer than core", 4, 3, nil, false, 0, false, legacyNewer, "newer than this core"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			chain, regen, err := planMigration("w", tc.from, tc.to, tc.steps, deltas(tc.deltas))
			if tc.wantStatus != "" {
				var le *LegacyGenerationError
				if !errors.As(err, &le) || le.Status != tc.wantStatus || !strings.Contains(err.Error(), tc.wantErrText) {
					t.Fatalf("err %v, want %s containing %q", err, tc.wantStatus, tc.wantErrText)
				}
				return
			}
			if err != nil || len(chain) != tc.wantSteps || regen != tc.regenerate {
				t.Fatalf("chain %d regen %v err %v", len(chain), regen, err)
			}
			for i, s := range chain {
				if s.From != tc.from+uint32(i) {
					t.Fatalf("step %d from %d", i, s.From)
				}
			}
		})
	}
}

// TestDefaultGenStepsCoverHistory: every generation version below the
// current one has a registered step (1 -> 2 is declared incompatible).
func TestDefaultGenStepsCoverHistory(t *testing.T) {
	steps := DefaultGenSteps()
	if len(steps) == 0 || steps[0].From != 1 || steps[0].Incompatible == "" {
		t.Fatalf("1 -> 2 must be registered as incompatible: %+v", steps)
	}
	for i, s := range steps {
		if s.From != uint32(i+1) || s.Changed == "" {
			t.Fatalf("step %d: %+v", i, s)
		}
	}
}
