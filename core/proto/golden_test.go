package proto

import (
	"bytes"
	"encoding/json"
	"errors"
	"flag"
	"math"
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

var update = flag.Bool("update", false, "rewrite golden files in testdata/")

// goldenCase is one message with fixed values. All float values are exactly
// representable so that the JSON description is lossless in any language.
type goldenCase struct {
	name string
	req  uint32
	msg  Message
}

// goldenFile is the JSON description written next to each .bin file.
type goldenFile struct {
	Name     string          `json:"name"`
	Type     uint16          `json:"type"`
	TypeName string          `json:"type_name"`
	Flags    uint16          `json:"flags"`
	Req      uint32          `json:"req"`
	Size     int             `json:"size"`
	Message  json.RawMessage `json:"message"`
}

func terrainSample(n int, water F32) *Terrain {
	t := &Terrain{N: uint16(n), WaterLevel: water}
	for i := 0; i < n*n; i++ {
		t.Heights = append(t.Heights, float32(i)*0.5-1)
		t.Normals = append(t.Normals, int8(i%3-1), 127, int8(-i%5))
		t.Splat = append(t.Splat, uint8(255-i), uint8(i), 0, 0)
		t.Aux = append(t.Aux, uint8(i%8))
	}
	return t
}

func goldenCases() []goldenCase {
	return []goldenCase{
		{"hello", 1, &Hello{ProtoVersion: 2}},
		{"open_world", 2, &OpenWorld{Mode: OpenCreateOrLoad, SaveDir: "saves/w1", ConfigJSON: `{"seed":"42","preset":"suburb"}`}},
		{"set_viewer", 0, &SetViewer{Pos: [3]float64{1e7 + 0.5, 120.25, -3.75}, LoadRadiusM: 512, DetailRadius: 96}},
		{"report_events", 3, &ReportEvents{Events: []Event{
			{Kind: EvObjectMoved, ID: 1<<62 + 5, Pos: [3]float64{1.5, 2, -3}, Rot: [4]float32{0, 0.5, 0, 0.75}, Sleeping: 1},
			{Kind: EvComponentDestroyed, Building: 77, Component: 12, Value: 350.5},
			{Kind: EvComponentDamaged, Building: 77, Component: 3, Value: 0.25},
			{Kind: EvTerrainEdit, Pos: [3]float64{10, 5, -20}, Radius: 3, Delta: -1.5},
			{Kind: EvObjectSpawned, ObjKind: 4, Pos: [3]float64{0.5, 1, 2}, Rot: [4]float32{0, 0, 0, 1}},
			{Kind: EvObjectRemoved, ID: 9},
			{Kind: EvVegetationDestroyed, Chunk: [2]int32{-3, 7}, Index: 41},
			{Kind: EvDebrisSettled, Building: 77, Component: 12, Pos: [3]float64{11, 0.25, -4}, Rot: [4]float32{0.5, 0.5, 0.5, 0.5}},
		}}},
		{"save", 4, &Save{Kind: SaveManual, Name: "before-demolition"}},
		{"get_stats", 5, &GetStats{}},
		{"env_control", 0, &EnvControl{JSON: `{"time_scale":60,"paused":false}`}},
		{"reset", 6, &Reset{Scope: ResetChunks, Chunks: [][2]int32{{0, 0}, {-1, 2}}}},
		{"shutdown", 7, &Shutdown{}},
		{"tick", 0, &Tick{DT: 0.0166015625}},
		{"snapshot_op", 8, &SnapshotOp{Op: SnapshotList}},
		{"hello_ack", 1, &HelloAck{ProtoVersion: 2, GenVersion: 1, CoreVersion: "ultrareal-core test"}},
		{"world_info", 2, &WorldInfo{OK: true, ConfigJSON: `{"seed":"42"}`, InfoJSON: `{"sim_time_s":0,"spawn":[1.5,20,-2]}`}},
		{"world_info_error", 2, &WorldInfo{OK: false, Error: "save not found"}},
		{"structural_update", 0, &StructuralUpdate{Building: 77, Changes: []ComponentChange{{4, 2}, {5, 1}}}},
		{"save_result", 4, &SaveResult{OK: true, BytesWritten: 123456, Ms: 12.5}},
		{"stats", 5, &Stats{JSON: `{"chunks_generated":3}`}},
		{"env_state", 0, &EnvState{SimTimeS: 3600.5, TimeOfDayH: 13.5, DayOfYear: 172, SunDir: [3]float32{0, 0.75, -0.5},
			Wind: [3]float32{2, 0, -1.5}, TemperatureC: 21.5, Humidity: 0.5, CloudCover: 0.25, Rain: 0, Snow: 0, Fog: 0.125,
			Wetness: 0.0625, SnowDepthM: 0, Lightning: 0}},
		{"reset_result", 6, &ResetResult{OK: true}},
		{"bye", 7, &Bye{}},
		{"snapshot_result", 8, &SnapshotResult{OK: true, JSON: `{"snapshots":[]}`}},
		{"npc_batch", 0, &NpcBatch{Npcs: []Npc{
			{ID: 1001, Pos: [3]float64{5, 0.5, -7}, Heading: 1.5, Speed: 1.25, Activity: 2, Flags: 1},
			{ID: 1002, Pos: [3]float64{-64, 3, 64}, Heading: -0.5, Speed: 0, Activity: 0, Flags: 0},
		}}},
		{"npc_identity", 0, &NpcIdentity{People: []NpcPerson{
			{ID: 1001, Household: 77001, Home: 77, AppearanceSeed: 0x0123456789abcdef, Sex: 1, Age: 42, Occupation: 2, Build: 140,
				Skin: 96, HairColor: 1, HairStyle: 0, Flags: 0, HeightM: 1.75, Top: [3]uint8{40, 60, 120}, Bottom: [3]uint8{30, 30, 40}, Name: "Ada Brook"},
			{ID: 1002, Household: 77001, Home: 77, AppearanceSeed: 5, Sex: 0, Age: 7, Occupation: 1, Build: 100,
				Skin: 90, HairColor: 4, HairStyle: 2, Flags: 0, HeightM: 1.25, Top: [3]uint8{200, 40, 40}, Bottom: [3]uint8{20, 40, 90}, Name: ""},
		}}},
		{"npc_place", 0, &NpcPlace{Places: []NpcPlaceEntry{
			{ID: 1001, Building: 0, Purpose: 2, Storey: 0, Room: 255},
			{ID: 1002, Building: 77, Purpose: 0, Storey: 1, Room: 4},
		}}},
		{"vehicle_batch", 0, &VehicleBatch{Calendar: 10368000.5, Vehicles: []Vehicle{
			{ID: 77001, Driver: 1001, Building: 77, Pos: [3]float64{50003.25, 12.75, -567890.125}, Heading: -0.4, Speed: -1.5, Kind: 5, Phase: 1, Purpose: 10},
			{ID: 77002, Pos: [3]float64{50004, 12, -567894}, Kind: 7},
		}}},
		{"chunk_data", 0, &ChunkData{CX: -2, CZ: 3, LOD: 3, Detail: 1, Version: 5,
			Terrain: terrainSample(3, 1.5),
			Meshes: []Mesh{
				{Material: 7, Flags: MeshCollidable, Pos: []float32{0, 0, 0, 1, 0, 0, 0, 0, 1}, Nrm: []float32{0, 1, 0, 0, 1, 0, 0, 1, 0}, Idx: []uint32{0, 2, 1}},
				{Material: 2, Flags: MeshHasUV | MeshHasColor, Pos: []float32{0, 1, 0, 1, 1, 0, 0, 1, 1}, Nrm: []float32{0, 1, 0, 0, 1, 0, 0, 1, 0},
					UV: []float32{0, 0, 1, 0, 0, 1}, Col: U8s{255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 128}, Idx: []uint32{0, 1, 2}},
			},
			Buildings: &Buildings{Buildings: []Building{{
				ID: 77, Origin: [3]float64{-100.5, 12.25, 200}, Yaw: 0.5, Style: 3, Floors: 2, Flags: 0,
				Components: []Component{
					{Kind: 0, Material: 1, State: 0, Flags: 1, Pos: [3]float32{0, -0.25, 0}, Yaw: 0, Size: [3]float32{10, 0.5, 8}, Health: 1, MassKg: 96000},
					{Kind: 1, Material: 4, State: 1, Flags: 1, Pos: [3]float32{0, 1.5, 4}, Yaw: 0, Size: [3]float32{10, 3, 0.25}, Health: 0.75, MassKg: 13500},
					{Kind: 13, Material: 3, State: 0, Flags: 2, Pos: [3]float32{1, 0.5, 1}, Yaw: 1.5, Size: [3]float32{0.5, 1, 0.5}, Health: 1, MassKg: 6.5},
				},
				Links: [][2]uint32{{0, 1}},
			}}},
			Vegetation: &Vegetation{Plants: []Plant{{Species: 2, State: 0, Pos: [3]float32{10.5, 3.25, 60}, Yaw: 2, Scale: 1.25}}},
			Props:      &Props{Props: []Prop{{ID: 1<<63 | 17, Kind: 3, Flags: 3, Pos: [3]float64{-120, 13, 201.5}, Rot: [4]float32{0, 0, 0, 1}}}},
			Points:     &Points{Points: []Point{{Kind: 0, Pos: [3]float32{2, 3, 4}, Yaw: 0.25}}},
		}},
		{"chunk_data_terrain_dry", 0, &ChunkData{CX: 0, CZ: 0, LOD: 3, Detail: 0, Version: 0, Terrain: terrainSample(2, NoWater())}},
		{"chunk_data_empty_sections", 0, &ChunkData{CX: 1, CZ: -1, LOD: 0, Detail: 1, Version: 9,
			Buildings: &Buildings{Buildings: []Building{}}, Vegetation: &Vegetation{Plants: []Plant{}}, Props: &Props{Props: []Prop{}}, Points: &Points{Points: []Point{}}}},
		{"chunk_data_debris", 0, &ChunkData{CX: 4, CZ: -5, LOD: 0, Detail: 1, Version: 12,
			Debris: &Debris{Pieces: []DebrisPiece{
				{Building: 77, Component: 12, Pos: [3]float64{260.5, 3.25, -310}, Rot: [4]float32{0.5, 0.5, 0.5, 0.5}},
				{Building: 77, Component: 40, Pos: [3]float64{262, 0.125, -305.75}, Rot: [4]float32{0, 0, 0, 1}},
			}}}},
		{"chunk_data_water", 0, &ChunkData{CX: 5, CZ: -6, LOD: 3, Detail: 0, Version: 2,
			Terrain: terrainSample(2, 0),
			Water:   &Water{N: 2, Levels: F32s{0, float32(math.NaN()), 12.5, 3.25}, Kinds: U8s{WaterSea, WaterNone, WaterLake, WaterRiver}}}},
		{"chunk_data_water_none", 0, &ChunkData{CX: 0, CZ: 1, LOD: 3, Detail: 0, Version: 0,
			Terrain: terrainSample(2, NoWater()), Water: &Water{N: 0, Levels: F32s{}, Kinds: U8s{}}}},
		{"chunk_drop", 0, &ChunkDrop{CX: -2, CZ: 3}},
		{"report_events_door", 9, &ReportEvents{Events: []Event{
			{Kind: EvDoorState, Building: 77, Component: 5, Open: 1},
			{Kind: EvDoorState, Building: 77, Component: 6, Open: 0},
		}}},
		{"chunk_data_partial", 0, &ChunkData{CX: 4, CZ: -5, LOD: 0, Detail: 1, Version: 13,
			Buildings: &Buildings{Buildings: []Building{{
				ID: 77, Origin: [3]float64{260, 3, -300}, Yaw: 0, Style: 1, Floors: 1, Flags: 0,
				Components: []Component{
					{Kind: 7, Material: 3, State: 0, Flags: CompOpen, Pos: [3]float32{0, 1, 4}, Yaw: 0, Size: [3]float32{0.875, 2, 0.0625}, Health: 1, MassKg: 30},
					{Kind: 6, Material: 5, State: 3, Flags: CompOpeningParent, Pos: [3]float32{2, 1.5, 4}, Yaw: 0, Size: [3]float32{1, 1, 0.0078125}, Health: 0, MassKg: 20},
				},
				Links: [][2]uint32{},
			}}},
			Props: &Props{Props: []Prop{}}}},
		{"get_overview", 10, &GetOverview{X0: -512, Z0: -512, SizeM: 1024, N: 3}},
		{"overview", 10, &Overview{OK: true, X0: -512, Z0: -512, CellM: 512, N: 3,
			Heights: []float32{1, 2.5, 3, -0.5, 0, 4.25, 10, 11, 12},
			Flags:   U8s{0, 1, 2, 4, 0, 3, 0, 0, 1},
			Roads: []OverviewRoad{
				{Class: 0, WidthM: 7, BulbR: 0, Pts: []float32{0, 512, 512, 512, 1024, 520}},
				{Class: 1, WidthM: 6, BulbR: 11.5, Pts: []float32{512, 512, 512, 700}},
			},
			Buildings: []OverviewBuilding{{ID: 77, Pos: [2]float32{530, 600.5}, Yaw: 1.5, Half: [2]float32{6, 4.5}, Floors: 2}},
		}},
		// A reduced terrain raster keeps the geography extension vector small.
		{"overview_geography", 14, &Overview{OK: true, X0: -1024, Z0: -1024, CellM: 1024, N: 3,
			Heights: []float32{0, 3, 0, 0, 4, 0, 0, 5, 0},
			Flags:   U8s{4, 0, 4, 4, 0, 4, 4, 0, 4},
			Roads:   []OverviewRoad{}, Buildings: []OverviewBuilding{},
			GeographyJSON: `{"n":8,"size_m":2048,"cells":"AAEBAQEBAQAAAQEBAQEBAAABAQEBAQEAAAEBAQEBAQAAAQEBAQEBAAABAQEBAQEAAAEBAQEBAQAAAQEBAQEBAA==","countries":[{"id":"9223372036854775807","name":"Linden","capital":"Dell","works":"Granite","delay_s":90}],"provinces":[{"id":"42","name":"Dale","country":1}],"places":[{"id":"99","name":"Dell","kind":"capital","cell":28,"province":1}]}`,
		}},
		{"overview_error", 11, &Overview{OK: false, Error: "no world open", Heights: []float32{}, Flags: U8s{}, Roads: []OverviewRoad{}, Buildings: []OverviewBuilding{}}},
		{"obstacles", 0, &Obstacles{Obstacles: []Obstacle{
			{Kind: ObstaclePlayer, Pos: [3]float64{12.5, 3.25, -40}, RadiusM: 0.375, HeightM: 1.75},
			{Kind: ObstacleBody, Pos: [3]float64{-100.5, 2, 64}, RadiusM: 1.5, HeightM: 1.25},
		}}},
		{"obstacles_clear", 0, &Obstacles{Obstacles: []Obstacle{}}},
		{"get_route", 12, &GetRoute{From: [2]float64{-120.5, 30}, To: [2]float64{200, -64.25}, Mode: RouteWalk}},
		{"route", 12, &Route{OK: true, LengthM: 13.5, Points: []RoutePoint{
			{Pos: [3]float64{-120.5, 3, 30}, Kind: RouteStart},
			{Pos: [3]float64{-119, 3.25, 28}, Kind: RouteOffNet},
			{Pos: [3]float64{-115, 3.5, 28}, Kind: RouteSidewalk},
			{Pos: [3]float64{-115, 3.5, 20}, Kind: RouteCrossing},
		}}},
		{"report_events_moving", 14, &ReportEvents{Events: []Event{
			{Kind: EvDebrisMoving, Building: 77, Component: 12, Pos: [3]float64{260.5, 7.25, -310}, Rot: [4]float32{0, 0.5, 0, 0.75},
				LinVel: [3]float32{1.5, -9.75, 0.25}, AngVel: [3]float32{0.5, 0, -2}, Flags: 0},
			{Kind: EvDebrisMoving, Building: 77, Component: 40, Pos: [3]float64{262, 4, -305.75}, Rot: [4]float32{0, 0, 0, 1},
				Flags: MovingQuiet},
		}}},
		{"chunk_data_moving", 0, &ChunkData{CX: 4, CZ: -5, LOD: 0, Detail: 1, Version: 14,
			Debris: &Debris{Pieces: []DebrisPiece{{Building: 77, Component: 12, Pos: [3]float64{260.5, 3.25, -310}, Rot: [4]float32{0.5, 0.5, 0.5, 0.5}}}},
			Moving: &Moving{Pieces: []MovingPiece{
				{Building: 77, Component: 40, Pos: [3]float64{262, 4, -305.75}, Rot: [4]float32{0, 0.5, 0, 0.75},
					LinVel: [3]float32{1.5, -9.75, 0.25}, AngVel: [3]float32{0.5, 0, -2}, Flags: 0},
				{Building: 77, Component: 41, Pos: [3]float64{263.5, 6.5, -304}, Rot: [4]float32{0, 0, 0, 1}, Flags: MovingQuiet},
			}}}},
		{"save_request", 0, &SaveRequest{Kind: SaveAuto}},
		{"route_error", 13, &Route{OK: false, Error: "no walkway within 50 m of the start", Points: []RoutePoint{}}},
	}
}

// goldenFlags are the frame flags of golden vectors that set any.
var goldenFlags = map[string]uint16{"chunk_data_partial": FlagPartial}

func TestGolden(t *testing.T) {
	seen := map[Type]bool{}
	for _, gc := range goldenCases() {
		t.Run(gc.name, func(t *testing.T) {
			seen[gc.msg.MsgType()] = true
			flags := goldenFlags[gc.name]
			frame := AppendMessageFlags(nil, gc.req, flags, gc.msg)
			js, err := json.MarshalIndent(gc.msg, "", " ")
			if err != nil {
				t.Fatal(err)
			}
			desc, err := json.MarshalIndent(goldenFile{
				Name: gc.name, Type: uint16(gc.msg.MsgType()), TypeName: gc.msg.MsgType().String(),
				Flags: flags, Req: gc.req, Size: len(frame), Message: js,
			}, "", " ")
			if err != nil {
				t.Fatal(err)
			}
			desc = append(desc, '\n')
			binPath := filepath.Join("testdata", gc.name+".bin")
			jsonPath := filepath.Join("testdata", gc.name+".json")
			if *update {
				if err := os.WriteFile(binPath, frame, 0o644); err != nil {
					t.Fatal(err)
				}
				if err := os.WriteFile(jsonPath, desc, 0o644); err != nil {
					t.Fatal(err)
				}
			}
			want, err := os.ReadFile(binPath)
			if err != nil {
				t.Fatalf("%v (run go test ./proto -run TestGolden -update)", err)
			}
			if !bytes.Equal(frame, want) {
				t.Fatalf("encoding differs from %s:\n got %x\nwant %x", binPath, frame, want)
			}
			wantDesc, err := os.ReadFile(jsonPath)
			if err != nil {
				t.Fatal(err)
			}
			if !bytes.Equal(desc, wantDesc) {
				t.Fatalf("JSON description differs from %s", jsonPath)
			}

			// Decode the golden bytes and compare with the source values.
			f, n, err := ParseFrame(want)
			if err != nil || n != len(want) {
				t.Fatalf("ParseFrame: n=%d err=%v", n, err)
			}
			if f.Type != gc.msg.MsgType() || f.Req != gc.req || f.Flags != flags {
				t.Fatalf("header mismatch: %+v", f)
			}
			got, err := Decode(f)
			if err != nil {
				t.Fatal(err)
			}
			if !equalMsg(got, gc.msg) {
				t.Fatalf("decoded value differs:\n got %+v\nwant %+v", got, gc.msg)
			}
			// The JSON description decodes to the same message too.
			fromJSON := NewMessage(gc.msg.MsgType())
			var gf goldenFile
			if err := json.Unmarshal(wantDesc, &gf); err != nil {
				t.Fatal(err)
			}
			if err := json.Unmarshal(gf.Message, fromJSON); err != nil {
				t.Fatal(err)
			}
			if !bytes.Equal(AppendMessageFlags(nil, gc.req, gf.Flags, fromJSON), want) {
				t.Fatal("JSON description does not re-encode to the golden bytes")
			}
		})
	}
	for _, ty := range allTypes() {
		if !seen[ty] {
			t.Errorf("no golden vector for %s", ty)
		}
	}
}

func allTypes() []Type {
	return []Type{TypeHello, TypeOpenWorld, TypeSetViewer, TypeReportEvents, TypeSave, TypeGetStats,
		TypeEnvControl, TypeReset, TypeShutdown, TypeTick, TypeSnapshotOp, TypeHelloAck, TypeWorldInfo,
		TypeStructuralUpdate, TypeSaveResult, TypeStats, TypeEnvState, TypeResetResult, TypeBye,
		TypeSnapshotResult, TypeNpcBatch, TypeNpcIdentity, TypeNpcPlace, TypeVehicleBatch, TypeChunkData, TypeChunkDrop,
		TypeGetOverview, TypeOverview, TypeObstacles, TypeGetRoute, TypeRoute}
}

// equalMsg compares messages by their canonical encoding (NaN-safe).
func equalMsg(a, b Message) bool {
	if reflect.TypeOf(a) != reflect.TypeOf(b) {
		return false
	}
	return bytes.Equal(a.AppendPayload(nil), b.AppendPayload(nil))
}

func TestOverviewGeography(t *testing.T) {
	m := goldenByName(t, "overview_geography").(*Overview)
	extended := m.AppendPayload(nil)
	legacy := *m
	legacy.GeographyJSON = ""
	base := legacy.AppendPayload(nil)
	if !bytes.HasPrefix(extended, base) {
		t.Fatal("geography changed the legacy Overview prefix")
	}
	var got Overview
	if err := got.DecodePayload(extended); err != nil || got.GeographyJSON != m.GeographyJSON {
		t.Fatalf("extended decode: %v, geography %q", err, got.GeographyJSON)
	}
	if err := got.DecodePayload(base); err != nil || got.GeographyJSON != "" {
		t.Fatalf("reused decoder retained geography: %v, %q", err, got.GeographyJSON)
	}
	for n := len(base) + 1; n < len(extended); n++ {
		if err := got.DecodePayload(extended[:n]); !errors.Is(err, ErrShort) {
			t.Fatalf("extension cut at %d: %v", n, err)
		}
	}
	for _, bad := range []string{"", "{", "null", "[]", "{\"name\":\"\xff\"}"} {
		if err := got.DecodePayload(appendStr(base, bad)); !errors.Is(err, ErrMalformed) {
			t.Fatalf("malformed trailer %q: %v", bad, err)
		}
	}
	if err := got.DecodePayload(append(extended, 0)); !errors.Is(err, ErrMalformed) {
		t.Fatalf("unexpected bytes after extension: %v", err)
	}
}

func TestFrameHeaderLayout(t *testing.T) {
	b := AppendMessage(nil, 0xdeadbeef, &ChunkDrop{CX: 1, CZ: 2})
	want := []byte{16, 0, 0, 0, 0x91, 0, 0, 0, 0xef, 0xbe, 0xad, 0xde, 1, 0, 0, 0, 2, 0, 0, 0}
	if !bytes.Equal(b, want) {
		t.Fatalf("got %x want %x", b, want)
	}
}

func TestParseFrameErrors(t *testing.T) {
	good := AppendMessage(nil, 1, &Hello{ProtoVersion: 1})
	cases := []struct {
		name string
		in   []byte
		want error
	}{
		{"empty", nil, ErrShort},
		{"partial header", good[:3], ErrShort},
		{"partial body", good[:len(good)-1], ErrShort},
		{"len too small", []byte{7, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0}, ErrFrameSize},
		{"len too big", []byte{0xff, 0xff, 0xff, 0xff}, ErrFrameSize},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			_, _, err := ParseFrame(tc.in)
			if err == nil || !errorsIs(err, tc.want) {
				t.Fatalf("got %v want %v", err, tc.want)
			}
		})
	}
	// Two frames back to back.
	two := append(append([]byte{}, good...), good...)
	_, n, err := ParseFrame(two)
	if err != nil || n != len(good) {
		t.Fatalf("n=%d err=%v", n, err)
	}
}

func TestReaderStream(t *testing.T) {
	var stream []byte
	msgs := []Message{&Hello{ProtoVersion: 1}, &Tick{DT: 0.5}, &ChunkData{CX: 4, Terrain: terrainSample(9, 2)}, &Bye{}}
	for i, m := range msgs {
		stream = AppendMessage(stream, uint32(i), m)
	}
	r := NewReader(bytes.NewReader(stream))
	for i, m := range msgs {
		f, err := r.Next()
		if err != nil {
			t.Fatal(err)
		}
		if f.Type != m.MsgType() || f.Req != uint32(i) {
			t.Fatalf("frame %d header %+v", i, f)
		}
		got, err := Decode(f)
		if err != nil || !equalMsg(got, m) {
			t.Fatalf("frame %d: %v", i, err)
		}
		if !bytes.Equal(r.Raw(), AppendMessage(nil, uint32(i), m)) {
			t.Fatal("Raw mismatch")
		}
	}
	if _, err := r.Next(); err == nil {
		t.Fatal("expected EOF")
	}
}

func TestUnknownTypeAndSection(t *testing.T) {
	b, start := BeginFrame(nil, 0x7777, 0)
	b = EndFrame(append(b, 1, 2, 3), start)
	f, _, err := ParseFrame(b)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := Decode(f); !errorsIs(err, ErrUnknownType) {
		t.Fatalf("got %v", err)
	}
	// ChunkData with an unknown section between known ones.
	cd := &ChunkData{CX: 1, Points: &Points{Points: []Point{{Kind: 1}}}}
	p := cd.AppendPayload(nil)
	// bump nsections and append an unknown section (tag 99, 3 bytes).
	le.PutUint16(p[14:], 2)
	p = append(p, 99, 0, 3, 0, 0, 0, 'x', 'y', 'z')
	var got ChunkData
	if err := got.DecodePayload(p); err != nil {
		t.Fatal(err)
	}
	if got.Points == nil || len(got.Points.Points) != 1 {
		t.Fatal("known section lost")
	}
}

func TestReportEventsUnknownKindStops(t *testing.T) {
	ev := &ReportEvents{Events: []Event{{Kind: EvObjectRemoved, ID: 3}}}
	p := ev.AppendPayload(nil)
	le.PutUint32(p, 3)
	p = append(p, 200)
	p = append(p, make([]byte, 24)...)
	var got ReportEvents
	err := got.DecodePayload(p)
	if !errorsIs(err, ErrUnknownEvent) {
		t.Fatalf("got %v", err)
	}
	if len(got.Events) != 1 || got.Events[0].ID != 3 {
		t.Fatalf("events before the unknown one must be kept: %+v", got.Events)
	}
}

func TestChunkDataValidate(t *testing.T) {
	ok := goldenByName(t, "chunk_data").(*ChunkData)
	if err := ok.Validate(); err != nil {
		t.Fatal(err)
	}
	bad := *ok
	bad.Terrain = &Terrain{N: 3, Heights: make([]float32, 4)}
	if bad.Validate() == nil {
		t.Fatal("short terrain arrays not detected")
	}
	bad = *ok
	bad.Meshes = []Mesh{{Pos: []float32{0, 0, 0}, Nrm: []float32{0, 1, 0}, Idx: []uint32{1}}}
	if bad.Validate() == nil {
		t.Fatal("index out of range not detected")
	}
	// Encoding stays well-formed even with short arrays.
	var back ChunkData
	if err := back.DecodePayload((&ChunkData{Terrain: &Terrain{N: 3}}).AppendPayload(nil)); err != nil {
		t.Fatal(err)
	}
	if len(back.Terrain.Heights) != 9 {
		t.Fatal("padding failed")
	}
}

func TestStrTruncation(t *testing.T) {
	long := string(bytes.Repeat([]byte("é"), 40000)) // 80000 bytes
	if FitsStr(long) {
		t.Fatal("FitsStr")
	}
	var got Stats
	if err := got.DecodePayload((&Stats{JSON: long}).AppendPayload(nil)); err != nil {
		t.Fatal(err)
	}
	if len(got.JSON) > MaxStr || len(got.JSON)%2 != 0 {
		t.Fatalf("bad truncation length %d", len(got.JSON))
	}
}

func TestF32JSON(t *testing.T) {
	for _, v := range []float32{float32(math.NaN()), float32(math.Inf(1)), float32(math.Inf(-1)), 1.5, -0.25} {
		b, err := json.Marshal(F32(v))
		if err != nil {
			t.Fatal(err)
		}
		var back F32
		if err := json.Unmarshal(b, &back); err != nil {
			t.Fatal(err)
		}
		if math.Float32bits(float32(back)) != math.Float32bits(v) && !(math.IsNaN(float64(v)) && math.IsNaN(float64(back))) {
			t.Fatalf("%v -> %s -> %v", v, b, back)
		}
	}
}

func errorsIs(err, target error) bool { return errors.Is(err, target) }

func goldenByName(t *testing.T, name string) Message {
	t.Helper()
	for _, gc := range goldenCases() {
		if gc.name == name {
			return gc.msg
		}
	}
	t.Fatalf("no golden case %q", name)
	return nil
}
