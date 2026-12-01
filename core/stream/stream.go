package stream

import (
	"cmp"
	"container/heap"
	"context"
	"math"
	"runtime"
	"slices"
	"sync"
	"time"

	"ultrareal/core/world"
)

// Key identifies one generation job: a chunk at a LOD and detail level.
type Key struct {
	Coord  world.ChunkCoord
	LOD    uint8
	Detail bool
}

// Sections is a set of ChunkData section tags (bit 1<<tag). Full means a
// complete chunk.
type Sections uint32

// Full requests a complete chunk.
const Full Sections = 1<<32 - 1

// SectionsOf returns the set of the given section tags.
func SectionsOf(tags ...uint16) Sections {
	var s Sections
	for _, t := range tags {
		s |= 1 << t
	}
	return s
}

// Has reports whether s contains tag.
func (s Sections) Has(tag uint16) bool { return s&(1<<tag) != 0 }

// GenerateFunc produces the ChunkData frame for key, appending to buf (a
// pooled buffer that may be returned grown). secs is Full for a complete
// chunk; otherwise the chunk was already sent with this key and only the
// listed sections changed: the function may send just those (a partial
// update) and returns buf unchanged when there is nothing to send. It must
// honour ctx.
type GenerateFunc func(ctx context.Context, key Key, secs Sections, buf []byte) ([]byte, error)

// DropFunc appends the complete ChunkDrop frame for c to buf.
type DropFunc func(c world.ChunkCoord, buf []byte) []byte

// Config tunes a Streamer. Zero values select defaults.
type Config struct {
	// Workers is the number of generation goroutines
	// (default GOMAXPROCS-1, minimum 1).
	Workers int
	// LODDistances are the outer distances (m, viewer to nearest point of the
	// chunk) of LOD 0, 1 and 2; farther chunks use LOD 3.
	// Default {192, 384, 768}.
	LODDistances [3]float64
	// Hysteresis (m) delays unloading and LOD/detail changes so a viewer
	// moving back and forth across a boundary does not cause churn.
	// Default 32.
	Hysteresis float64
	// MaxRadius clamps the requested load radius (default 4096 m).
	MaxRadius float64
	// WorldSize limits streaming to the playable square (0 = unbounded).
	WorldSize float64
}

func (c *Config) defaults() {
	if c.Workers <= 0 {
		c.Workers = max(1, runtime.GOMAXPROCS(0)-1)
	}
	if c.LODDistances == ([3]float64{}) {
		c.LODDistances = [3]float64{192, 384, 768}
	}
	if c.Hysteresis <= 0 {
		c.Hysteresis = 32
	}
	if c.MaxRadius <= 0 {
		c.MaxRadius = 4096
	}
}

type chunkState struct {
	coord   world.ChunkCoord
	dist    float64
	sent    bool
	sentKey Key
	dirty   bool // content changed since sent
	failed  *Key // key whose generation failed; not retried until it changes
	job     *job
	seen    uint64 // refresh epoch that last found it wanted
	// changed accumulates the sections changed (Invalidate) since the
	// last job for this chunk started; a job for the sent key regenerates
	// only those.
	changed Sections
}

type job struct {
	key    Key
	secs   Sections // set when the job starts running
	st     *chunkState
	prio   float64
	index  int // heap index, -1 when running
	ctx    context.Context
	cancel context.CancelFunc
}

// Stats is a snapshot of scheduler counters.
type Stats struct {
	Generated  int64   `json:"chunks_generated"`
	Updates    int64   `json:"chunk_updates"`       // of Generated: partial updates (changed sections only)
	NoopUpdate int64   `json:"chunk_updates_empty"` // updates that had nothing to send (no frame)
	Cancelled  int64   `json:"jobs_cancelled"`
	Failed     int64   `json:"jobs_failed"`
	Dropped    int64   `json:"chunks_dropped"`
	QueueDepth int     `json:"queue_depth"`
	Running    int     `json:"jobs_running"`
	Loaded     int     `json:"chunks_loaded"`
	Tracked    int     `json:"chunks_tracked"`
	Workers    int     `json:"workers"`
	GenP50Ms   float64 `json:"gen_latency_p50_ms"`
	GenP95Ms   float64 `json:"gen_latency_p95_ms"`
	GenMaxMs   float64 `json:"gen_latency_max_ms"`
	// IdleWakeups counts workers woken that found no job to take.
	IdleWakeups int64 `json:"worker_idle_wakeups"`
}

// Streamer owns the set of chunks streamed to one viewer. All methods are
// safe for concurrent use. The streamer starts its workers in New and stops
// them in Close.
type Streamer struct {
	cfg  Config
	gen  GenerateFunc
	drop DropFunc
	out  *Outbox

	ctx    context.Context
	cancel context.CancelFunc
	wg     sync.WaitGroup

	mu        sync.Mutex
	cond      *sync.Cond
	closed    bool
	viewerSet bool
	vx, vz    float64
	loadR     float64
	detailR   float64
	chunks    map[world.ChunkCoord]*chunkState
	queue     jobHeap
	running   int

	generated, cancelled, failed, dropped int64
	updates, noopUpdates                  int64
	idleWakeups                           int64
	waiting                               int // workers parked in cond.Wait
	waking                                int // of waiting: signalled, not yet resumed
	epoch                                 uint64
	gone                                  []world.ChunkCoord // refresh scratch
	lat                                   latencyRing
}

// New starts a streamer. gen produces chunk frames, drop builds ChunkDrop
// frames, out receives both.
func New(cfg Config, gen GenerateFunc, drop DropFunc, out *Outbox) *Streamer {
	cfg.defaults()
	ctx, cancel := context.WithCancel(context.Background())
	s := &Streamer{cfg: cfg, gen: gen, drop: drop, out: out, ctx: ctx, cancel: cancel,
		chunks: make(map[world.ChunkCoord]*chunkState)}
	s.cond = sync.NewCond(&s.mu)
	for i := 0; i < cfg.Workers; i++ {
		s.wg.Add(1)
		go s.worker()
	}
	return s
}

// Close cancels all jobs and waits for the workers to exit. Queued frames
// stay in the outbox.
func (s *Streamer) Close() {
	s.mu.Lock()
	if s.closed {
		s.mu.Unlock()
		return
	}
	s.closed = true
	s.cancel()
	s.cond.Broadcast()
	s.mu.Unlock()
	s.wg.Wait()
}

// chunkDist is the horizontal distance from (x, z) to chunk c's square.
func chunkDist(c world.ChunkCoord, x, z float64) float64 {
	x0, z0 := c.Origin()
	dx := math.Max(0, math.Max(x0-x, x-(x0+world.ChunkSizeM)))
	dz := math.Max(0, math.Max(z0-z, z-(z0+world.ChunkSizeM)))
	return math.Hypot(dx, dz)
}

// lodFor picks the LOD for distance d, keeping the current LOD while d is
// within the hysteresis band of its ring.
func (s *Streamer) lodFor(d float64, st *chunkState) uint8 {
	r := s.cfg.LODDistances
	lod := uint8(3)
	for i, lim := range r {
		if d <= lim {
			lod = uint8(i)
			break
		}
	}
	if st != nil && st.sent && st.sentKey.LOD != lod {
		cur := st.sentKey.LOD
		lo, hi := math.Inf(-1), math.Inf(1)
		if cur > 0 {
			lo = r[cur-1] - s.cfg.Hysteresis
		}
		if cur < 3 {
			hi = r[cur] + s.cfg.Hysteresis
		}
		if d >= lo && d <= hi {
			return cur
		}
	}
	return lod
}

func (s *Streamer) detailFor(d float64, st *chunkState) bool {
	if st != nil && st.sent && st.sentKey.Detail {
		return d <= s.detailR+s.cfg.Hysteresis
	}
	return d <= s.detailR
}

// SetViewer moves the streaming focus. It never blocks on generation: it
// updates the wanted set, re-prioritises pending jobs (nearest first),
// cancels obsolete jobs and queues ChunkDrop for chunks that left the load
// radius (plus hysteresis).
func (s *Streamer) SetViewer(x, z, loadRadius, detailRadius float64) {
	if math.IsNaN(x) || math.IsNaN(z) || math.IsInf(x, 0) || math.IsInf(z, 0) {
		return
	}
	loadRadius = clampF(loadRadius, 0, s.cfg.MaxRadius)
	detailRadius = clampF(detailRadius, 0, loadRadius)
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return
	}
	s.viewerSet = true
	s.vx, s.vz, s.loadR, s.detailR = x, z, loadRadius, detailRadius
	s.refreshLocked()
}

// Invalidate marks chunks whose content changed (edits, resets): loaded or
// wanted ones are regenerated with priority by distance; running jobs for
// them are restarted so they pick up the new content.
func (s *Streamer) Invalidate(coords []world.ChunkCoord) {
	s.InvalidateSections(coords, Full)
}

// Change names the sections of one chunk whose content changed.
type Change struct {
	Coord    world.ChunkCoord
	Sections Sections
}

// InvalidateSections is Invalidate for changes limited to secs: a chunk
// already sent at its wanted key is re-issued as a partial update with
// only the changed sections (changes accumulate until the regeneration
// starts, so a burst becomes one update).
func (s *Streamer) InvalidateSections(coords []world.ChunkCoord, secs Sections) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, c := range coords {
		s.invalidateLocked(c, secs)
	}
	s.afterInvalidateLocked()
}

// InvalidateChanges applies several per-chunk changes at once.
func (s *Streamer) InvalidateChanges(cs []Change) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, c := range cs {
		s.invalidateLocked(c.Coord, c.Sections)
	}
	s.afterInvalidateLocked()
}

func (s *Streamer) invalidateLocked(c world.ChunkCoord, secs Sections) {
	if s.closed || secs == 0 {
		return
	}
	st, ok := s.chunks[c]
	if !ok {
		return
	}
	st.dirty = true
	st.changed |= secs
	if st.job != nil && st.job.index < 0 { // running: restart
		s.cancelJobLocked(st)
	}
}

func (s *Streamer) afterInvalidateLocked() {
	if !s.closed && s.viewerSet {
		s.refreshLocked()
	}
}

// Forget drops all state without sending ChunkDrop (the client discards
// every chunk on a world switch). Running jobs are cancelled.
func (s *Streamer) Forget() {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, st := range s.chunks {
		if st.job != nil {
			s.cancelJobLocked(st)
		}
	}
	clear(s.chunks)
	s.viewerSet = false
}

func (s *Streamer) refreshLocked() {
	R, H := s.loadR, s.cfg.Hysteresis
	x, z := s.vx, s.vz
	s.epoch++
	c0 := world.ChunkOf(x-R-H, z-R-H)
	c1 := world.ChunkOf(x+R+H, z+R+H)
	for cz := c0.Z; cz <= c1.Z; cz++ {
		for cx := c0.X; cx <= c1.X; cx++ {
			c := world.ChunkCoord{X: cx, Z: cz}
			if !c.InBounds(s.cfg.WorldSize) {
				continue
			}
			d := chunkDist(c, x, z)
			st, have := s.chunks[c]
			if d > R && !(have && st.sent && d <= R+H) {
				continue
			}
			if !have {
				st = &chunkState{coord: c}
				s.chunks[c] = st
			}
			st.seen = s.epoch
			st.dist = d
			want := Key{Coord: c, LOD: s.lodFor(d, st), Detail: s.detailFor(d, st)}
			upToDate := st.sent && st.sentKey == want && !st.dirty
			switch {
			case upToDate:
				// A job for another key is obsolete (the viewer came back);
				// a running job for this key regenerates changed content
				// (Invalidate) and must finish.
				if st.job != nil && st.job.key != want {
					s.cancelJobLocked(st)
				}
			case st.failed != nil && *st.failed == want && !st.dirty:
				// generation of this exact content failed; wait for a change
			case st.job == nil:
				s.enqueueLocked(st, want)
			case st.job.key != want:
				if st.job.index >= 0 { // pending: retarget in place
					st.job.key = want
				} else { // running: restart with the new key
					s.cancelJobLocked(st)
					s.enqueueLocked(st, want)
				}
			}
			if st.job != nil {
				st.job.prio = d
			}
		}
	}
	// Unload everything not seen, in deterministic order.
	gone := s.gone[:0]
	for c, st := range s.chunks {
		if st.seen != s.epoch {
			gone = append(gone, c)
		}
	}
	s.gone = gone[:0]
	slices.SortFunc(gone, func(a, b world.ChunkCoord) int {
		return cmp.Or(cmp.Compare(a.Z, b.Z), cmp.Compare(a.X, b.X))
	})
	for _, c := range gone {
		st := s.chunks[c]
		if st.job != nil {
			s.cancelJobLocked(st)
		}
		if st.sent {
			s.out.PushDropFor(s.drop(c, s.out.GetBuf()), c)
			s.dropped++
		}
		delete(s.chunks, c)
	}
	heap.Init(&s.queue)
	s.wakeLocked()
}

// wakeLocked wakes one parked worker when jobs are queued and no wakeup is
// already in flight. Each worker that takes a job calls it again while jobs
// remain, so a burst fans out to the pool one worker at a time (a few
// microseconds per hop, against milliseconds per chunk), and a worker that
// finishes a job takes the next one without parking. Waking the whole pool
// on every viewer update (60 Hz) made a mostly idle 7-worker pool cost
// ~31 % of the core's CPU in scheduler wake/park overhead. sync.Cond has no
// spurious wakeups, so each Signal resumes exactly one counted waiter.
func (s *Streamer) wakeLocked() {
	if len(s.queue) > 0 && s.waking == 0 && s.waiting > 0 {
		s.waking = 1
		s.cond.Signal()
	}
}

func (s *Streamer) enqueueLocked(st *chunkState, k Key) {
	ctx, cancel := context.WithCancel(s.ctx)
	j := &job{key: k, st: st, prio: st.dist, ctx: ctx, cancel: cancel}
	st.job = j
	heap.Push(&s.queue, j)
}

// cancelJobLocked cancels st's job: pending jobs leave the queue, running
// jobs see their context cancelled and discard their result.
func (s *Streamer) cancelJobLocked(st *chunkState) {
	j := st.job
	st.job = nil
	j.cancel()
	if j.index >= 0 {
		heap.Remove(&s.queue, j.index)
	} else {
		st.changed |= j.secs // a restarted update must still cover what this one would have sent
	}
	s.cancelled++
}

func (s *Streamer) worker() {
	defer s.wg.Done()
	for {
		s.mu.Lock()
		for len(s.queue) == 0 && !s.closed {
			s.waiting++
			s.cond.Wait()
			s.waiting--
			if s.waking > 0 {
				s.waking--
			}
			if len(s.queue) == 0 && !s.closed {
				s.idleWakeups++
			}
		}
		if s.closed {
			s.mu.Unlock()
			return
		}
		j := heap.Pop(&s.queue).(*job)
		s.wakeLocked() // fan out: the next parked worker takes the next job
		// The job reads the chunk's content from now on: earlier changes
		// are included, later ones restart it (Invalidate). Clearing dirty
		// at enqueue instead made a still-pending regeneration look up to
		// date, and the next refresh cancelled it.
		j.st.dirty = false
		j.secs = Full
		if j.st.sent && j.st.sentKey == j.key && j.st.changed != 0 {
			j.secs = j.st.changed // the client has this key: send only what changed
		}
		j.st.changed = 0
		s.running++
		s.mu.Unlock()

		start := time.Now()
		frame, err := s.gen(j.ctx, j.key, j.secs, s.out.GetBuf())
		el := time.Since(start)
		if err == nil && len(frame) == 0 { // an update with nothing to send
			s.out.Recycle(frame)
			s.mu.Lock()
			if j.st.job == j {
				j.st.job = nil
				s.noopUpdates++
			}
			s.running--
			s.mu.Unlock()
			j.cancel()
			continue
		}
		if err == nil {
			err = s.out.Reserve(j.ctx) // backpressure: stall until the client catches up
			if err == nil {
				s.mu.Lock()
				if j.st.job == j && j.ctx.Err() == nil {
					s.out.PushReservedFor(frame, j.key.Coord)
					j.st.sent, j.st.sentKey, j.st.job, j.st.failed = true, j.key, nil, nil
					s.generated++
					if j.secs != Full {
						s.updates++
					}
					s.lat.add(el)
					frame = nil
				} else {
					s.out.Unreserve()
				}
				s.running--
				s.mu.Unlock()
				if frame != nil {
					s.out.Recycle(frame)
				}
				j.cancel()
				continue
			}
		}
		if frame != nil {
			s.out.Recycle(frame)
		}
		s.mu.Lock()
		s.running--
		if j.st.job == j { // failed (not cancelled): give up on this key until the next change
			j.st.job = nil
			j.st.changed |= j.secs
			if j.ctx.Err() == nil {
				k := j.key
				j.st.failed = &k
				s.failed++
			}
		}
		s.mu.Unlock()
		j.cancel()
	}
}

// Stats returns a snapshot of the scheduler counters.
func (s *Streamer) Stats() Stats {
	s.mu.Lock()
	defer s.mu.Unlock()
	st := Stats{Generated: s.generated, Updates: s.updates, NoopUpdate: s.noopUpdates, Cancelled: s.cancelled, Failed: s.failed, Dropped: s.dropped,
		QueueDepth: len(s.queue), Running: s.running, Tracked: len(s.chunks), Workers: s.cfg.Workers,
		IdleWakeups: s.idleWakeups}
	for _, c := range s.chunks {
		if c.sent {
			st.Loaded++
		}
	}
	st.GenP50Ms, st.GenP95Ms, st.GenMaxMs = s.lat.percentiles()
	return st
}

// Loaded returns the keys of all chunks whose current content has been
// queued for the client, sorted by coordinate.
func (s *Streamer) Loaded() []Key {
	s.mu.Lock()
	defer s.mu.Unlock()
	var ks []Key
	for _, c := range s.chunks {
		if c.sent {
			ks = append(ks, c.sentKey)
		}
	}
	slices.SortFunc(ks, func(a, b Key) int {
		return cmp.Or(cmp.Compare(a.Coord.Z, b.Coord.Z), cmp.Compare(a.Coord.X, b.Coord.X))
	})
	return ks
}

// Idle reports whether no job is pending or running.
func (s *Streamer) Idle() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.queue) == 0 && s.running == 0
}

func clampF(v, lo, hi float64) float64 {
	if math.IsNaN(v) || v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

// jobHeap orders pending jobs by distance (nearest first), ties by
// coordinate for a deterministic schedule.
type jobHeap []*job

func (h jobHeap) Len() int { return len(h) }
func (h jobHeap) Less(i, j int) bool {
	if h[i].prio != h[j].prio {
		return h[i].prio < h[j].prio
	}
	a, b := h[i].key.Coord, h[j].key.Coord
	if a.Z != b.Z {
		return a.Z < b.Z
	}
	return a.X < b.X
}
func (h jobHeap) Swap(i, j int) {
	h[i], h[j] = h[j], h[i]
	h[i].index = i
	h[j].index = j
}
func (h *jobHeap) Push(x any) {
	j := x.(*job)
	j.index = len(*h)
	*h = append(*h, j)
}
func (h *jobHeap) Pop() any {
	old := *h
	n := len(old)
	j := old[n-1]
	old[n-1] = nil
	j.index = -1
	*h = old[:n-1]
	return j
}

// latencyRing keeps the last 1024 generation latencies.
type latencyRing struct {
	v   [1024]time.Duration
	n   int
	max time.Duration
}

func (r *latencyRing) add(d time.Duration) {
	r.v[r.n%len(r.v)] = d
	r.n++
	r.max = max(r.max, d)
}

func (r *latencyRing) percentiles() (p50, p95, mx float64) {
	n := min(r.n, len(r.v))
	if n == 0 {
		return 0, 0, 0
	}
	s := make([]time.Duration, n)
	copy(s, r.v[:n])
	slices.Sort(s)
	ms := func(d time.Duration) float64 { return float64(d) / 1e6 }
	return ms(s[n*50/100]), ms(s[min(n-1, n*95/100)]), ms(r.max)
}
