// Command storebench evaluates candidate storage engines for core/store on
// a workload model of Ultrareal saves. It is a separate module so that the
// rejected engines never become dependencies of the core module.
//
//	go run . -engines custom,bbolt,pebble,sqlite -sizes 1000,10000,100000 -small 1000000
//	go run . -compression
//
// Working data goes to a temporary directory that is deleted after each run.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"io/fs"
	"log"
	"math/rand/v2"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"
)

const seed = 0x5eed

type commitLat struct {
	Chunks       int     `json:"chunks"`
	P50, P99, Mx float64 // milliseconds
	BytesPerSave float64 `json:"bytes_per_save"` // growth of the on-disk size per save
}

type result struct {
	Engine, Profile string
	Chunks, Records int
	RawMB           float64
	LoadS           float64
	SizeLoadMB      float64
	SizeAfterMB     float64 // after the incremental saves
	Commits         []commitLat
	ReadP50us       float64 // all six kinds of one chunk
	ReadP99us       float64
	ReadMeanus      float64
	SnapshotMs      float64 // time to take one restorable snapshot
	SnapshotMB      float64 // bytes it added on disk (hard links not counted)
	OpenMs          float64 // median of 3 reopenings
	FirstReadMs     float64
	BytesPerChunk   float64 // on disk after load
}

func main() {
	engs := flag.String("engines", "custom,bbolt,pebble,sqlite", "engines to evaluate")
	sizes := flag.String("sizes", "1000,10000,100000", "chunk counts with the full record profile")
	small := flag.Int("small", 1000000, "chunk count with the small one-record profile (0 = skip)")
	reads := flag.Int("reads", 20000, "random chunk reads")
	commits := flag.Int("commits", 30, "incremental saves per batch size")
	base := flag.String("dir", os.TempDir(), "parent of the temporary working directory")
	out := flag.String("json", "", "write results as JSON to this file")
	comp := flag.Bool("compression", false, "run the compression study instead")
	flag.Parse()
	if *comp {
		compressionStudy(os.Stdout)
		return
	}
	work, err := os.MkdirTemp(*base, "storebench-")
	if err != nil {
		log.Fatal(err)
	}
	defer os.RemoveAll(work)
	type job struct {
		n int
		p profile
	}
	var jobs []job
	for _, s := range strings.Split(*sizes, ",") {
		if s == "" {
			continue
		}
		n, err := strconv.Atoi(s)
		if err != nil {
			log.Fatal(err)
		}
		jobs = append(jobs, job{n, fullProfile})
	}
	if *small > 0 {
		jobs = append(jobs, job{*small, smallProfile})
	}
	var results []result
	for _, j := range jobs {
		for _, name := range strings.Split(*engs, ",") {
			mk, ok := engines[name]
			if !ok {
				log.Fatalf("unknown engine %q", name)
			}
			dir := filepath.Join(work, name)
			must(os.MkdirAll(dir, 0o755))
			r, err := run(mk, dir, j.n, j.p, *reads, *commits)
			must(os.RemoveAll(dir))
			if err != nil {
				log.Fatalf("%s n=%d: %v", name, j.n, err)
			}
			r.Engine = name
			results = append(results, r)
			printResult(r)
		}
	}
	if *out != "" {
		b, _ := json.MarshalIndent(results, "", "  ")
		must(os.WriteFile(*out, b, 0o644))
	}
}

func must(err error) {
	if err != nil {
		log.Fatal(err)
	}
}

func dirSize(dir string) int64 {
	var n int64
	filepath.WalkDir(dir, func(_ string, d fs.DirEntry, err error) error {
		if err == nil && !d.IsDir() {
			if info, err := d.Info(); err == nil {
				n += info.Size()
			}
		}
		return nil
	})
	return n
}

// diskBytes sums the sizes of the distinct files (by inode) below dirs, so
// hard links are counted once.
func diskBytes(dirs ...string) int64 {
	seen := map[[2]uint64]bool{}
	var n int64
	for _, dir := range dirs {
		filepath.WalkDir(dir, func(_ string, d fs.DirEntry, err error) error {
			if err == nil && !d.IsDir() {
				if info, err := d.Info(); err == nil {
					id, ok := inode(info)
					if ok && seen[id] {
						return nil
					}
					seen[id] = ok
					n += info.Size()
				}
			}
			return nil
		})
	}
	return n
}

func pct(ds []time.Duration, p float64) float64 {
	s := slices.Clone(ds)
	slices.Sort(s)
	return float64(s[min(len(s)-1, int(float64(len(s))*p))].Microseconds())
}

func run(mk func() engine, dir string, n int, p profile, reads, commits int) (result, error) {
	r := result{Profile: p.name, Chunks: n}
	e := mk()
	if err := e.open(dir); err != nil {
		return r, err
	}
	// Bulk load: the world as modified so far, committed in batches of 5000 chunks.
	var raw int64
	start := time.Now()
	for i := range n {
		c := chunkAt(i, n)
		for _, rc := range p.gen(chunkRNG(seed, c, 0), c) {
			if err := e.put(c, rc.kind, rc.data); err != nil {
				return r, err
			}
			r.Records++
			raw += int64(len(rc.data))
		}
		if (i+1)%5000 == 0 || i == n-1 {
			if err := e.commit(); err != nil {
				return r, err
			}
		}
	}
	r.LoadS = time.Since(start).Seconds()
	r.RawMB = float64(raw) / 1e6
	r.SizeLoadMB = float64(dirSize(dir)) / 1e6
	r.BytesPerChunk = float64(dirSize(dir)) / float64(n)

	// Incremental saves: k chunks touched per save, 80% re-modified, 20% new.
	rng := rand.New(rand.NewPCG(seed, 2))
	gen := map[int]int{}
	next := n
	for _, k := range []int{1, 20, 200} {
		var lats []time.Duration
		before := dirSize(dir)
		for range commits {
			for range k {
				i := rng.IntN(n)
				if rng.IntN(5) == 0 {
					i = next
					next++
				}
				gen[i]++
				c := chunkAt(i, n)
				for _, rc := range p.gen(chunkRNG(seed, c, gen[i]), c) {
					if err := e.put(c, rc.kind, rc.data); err != nil {
						return r, err
					}
				}
			}
			t := time.Now()
			if err := e.commit(); err != nil {
				return r, err
			}
			lats = append(lats, time.Since(t))
		}
		mx := slices.Max(lats)
		r.Commits = append(r.Commits, commitLat{Chunks: k, P50: pct(lats, 0.5) / 1000, P99: pct(lats, 0.99) / 1000,
			Mx: float64(mx.Microseconds()) / 1000, BytesPerSave: float64(dirSize(dir)-before) / float64(commits)})
	}
	r.SizeAfterMB = float64(dirSize(dir)) / 1e6

	// Random reads while streaming: all six kinds of a random chunk.
	if err := checkSample(e, n, p, gen); err != nil {
		return r, err
	}
	lats := make([]time.Duration, 0, reads)
	var total time.Duration
	for range reads {
		c := chunkAt(rng.IntN(n), n)
		t := time.Now()
		for k := uint8(1); k <= 6; k++ {
			if _, _, err := e.get(c, k); err != nil {
				return r, err
			}
		}
		d := time.Since(t)
		lats = append(lats, d)
		total += d
	}
	r.ReadP50us, r.ReadP99us = pct(lats, 0.5), pct(lats, 0.99)
	r.ReadMeanus = float64(total.Microseconds()) / float64(reads)

	// One historical snapshot of the committed state.
	snapDir := dir + "-snap"
	must(os.MkdirAll(snapDir, 0o755))
	before := diskBytes(dir, snapDir)
	t0 := time.Now()
	if err := e.snapshot(snapDir); err != nil {
		return r, err
	}
	r.SnapshotMs = float64(time.Since(t0).Microseconds()) / 1000
	r.SnapshotMB = float64(diskBytes(dir, snapDir)-before) / 1e6
	defer os.RemoveAll(snapDir)

	// Reopen ("cold" open; the OS page cache stays warm, see report).
	var opens, firsts []time.Duration
	for range 3 {
		if err := e.close(); err != nil {
			return r, err
		}
		e = mk()
		t := time.Now()
		if err := e.open(dir); err != nil {
			return r, err
		}
		opens = append(opens, time.Since(t))
		t = time.Now()
		if _, _, err := e.get(chunkAt(rng.IntN(n), n), kTerrain); err != nil {
			return r, err
		}
		firsts = append(firsts, time.Since(t))
	}
	r.OpenMs = pct(opens, 0.5) / 1000
	r.FirstReadMs = pct(firsts, 0.5) / 1000
	return r, e.close()
}

// checkSample verifies that unmodified chunks read back exactly.
func checkSample(e engine, n int, p profile, gen map[int]int) error {
	for i := 0; i < n; i += max(1, n/200) {
		if gen[i] != 0 {
			continue
		}
		c := chunkAt(i, n)
		for _, rc := range p.gen(chunkRNG(seed, c, 0), c) {
			v, ok, err := e.get(c, rc.kind)
			if err != nil || !ok || string(v) != string(rc.data) {
				return fmt.Errorf("read-back mismatch at %v kind %d: ok=%v err=%v", c, rc.kind, ok, err)
			}
		}
	}
	return nil
}

func printResult(r result) {
	fmt.Printf("snapshot=%.1fms +%.2fMB ", r.SnapshotMs, r.SnapshotMB)
	fmt.Printf("%-7s %-5s n=%-8d recs=%-8d raw=%7.1fMB load=%6.2fs size=%7.1fMB (%.0f B/chunk) after=%7.1fMB read p50=%4.0fus p99=%5.0fus open=%7.1fms first=%5.2fms",
		r.Engine, r.Profile, r.Chunks, r.Records, r.RawMB, r.LoadS, r.SizeLoadMB, r.BytesPerChunk, r.SizeAfterMB,
		r.ReadP50us, r.ReadP99us, r.OpenMs, r.FirstReadMs)
	for _, c := range r.Commits {
		fmt.Printf(" | k=%d p50=%.1fms p99=%.1fms +%.0fB/save", c.Chunks, c.P50, c.P99, c.BytesPerSave)
	}
	fmt.Println()
}
