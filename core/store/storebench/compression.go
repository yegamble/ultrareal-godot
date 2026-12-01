package main

import (
	"fmt"
	"io"
	"time"

	"github.com/klauspost/compress/dict"
	"github.com/klauspost/compress/zstd"
)

// compressionStudy measures how Zstandard behaves on the modelled records:
// per kind and per size class, per-record at several levels, with a trained
// dictionary, and batched per chunk.
func compressionStudy(w io.Writer) {
	const nChunks = 4000
	var chunks [][]rec
	for i := range nChunks {
		c := chunkAt(i, nChunks)
		chunks = append(chunks, fullProfile.gen(chunkRNG(seed, c, 0), c))
	}
	train, test := chunks[:nChunks/2], chunks[nChunks/2:]
	var samples [][]byte
	for _, ch := range train {
		for _, r := range ch {
			samples = append(samples, r.data)
		}
	}
	d, err := dict.BuildZstdDict(samples, dict.Options{MaxDictSize: 32 << 10, HashBytes: 6, ZstdDictID: 1, ZstdLevel: zstd.SpeedDefault})
	if err != nil {
		fmt.Fprintln(w, "dictionary:", err)
	}

	type codec struct {
		name string
		enc  *zstd.Encoder
		dec  *zstd.Decoder
	}
	mk := func(name string, lvl zstd.EncoderLevel, dct []byte) codec {
		eo := []zstd.EOption{zstd.WithEncoderLevel(lvl), zstd.WithEncoderCRC(false), zstd.WithEncoderConcurrency(1)}
		do := []zstd.DOption{zstd.WithDecoderConcurrency(1)}
		if dct != nil {
			eo = append(eo, zstd.WithEncoderDict(dct))
			do = append(do, zstd.WithDecoderDicts(dct))
		}
		e, err := zstd.NewWriter(nil, eo...)
		must(err)
		dd, err := zstd.NewReader(nil, do...)
		must(err)
		return codec{name, e, dd}
	}
	codecs := []codec{mk("fastest", zstd.SpeedFastest, nil), mk("default", zstd.SpeedDefault, nil), mk("better", zstd.SpeedBetterCompression, nil)}
	if d != nil {
		codecs = append(codecs, mk("default+dict", zstd.SpeedDefault, d))
	}

	type acc struct {
		n          int
		raw, out   int64
		enc, dec   time.Duration
		storedPol  int64 // with the store's policy (>=64 B and >=1/16 saving, else raw)
		smallerCnt int
	}
	classes := []struct {
		name   string
		lo, hi int
	}{{"<64 B", 0, 64}, {"64-255 B", 64, 256}, {"256 B-1 KiB", 256, 1024}, {"1-8 KiB", 1024, 8192}, {">=8 KiB", 8192, 1 << 30}}
	byClass := map[string]map[string]*acc{}
	byKind := map[string]map[string]*acc{}
	get := func(m map[string]map[string]*acc, k, c string) *acc {
		if m[k] == nil {
			m[k] = map[string]*acc{}
		}
		if m[k][c] == nil {
			m[k][c] = &acc{}
		}
		return m[k][c]
	}
	for _, cd := range codecs { // warm up
		for _, ch := range train[:200] {
			for _, r := range ch {
				_, _ = cd.dec.DecodeAll(cd.enc.EncodeAll(r.data, nil), nil)
			}
		}
	}
	for _, cd := range codecs {
		for _, ch := range test {
			for _, r := range ch {
				t := time.Now()
				z := cd.enc.EncodeAll(r.data, nil)
				te := time.Since(t)
				t = time.Now()
				back, err := cd.dec.DecodeAll(z, nil)
				td := time.Since(t)
				must(err)
				if string(back) != string(r.data) {
					panic("round trip")
				}
				pol := int64(len(r.data))
				if len(r.data) >= 64 && len(z) <= len(r.data)-len(r.data)/16 {
					pol = int64(len(z))
				}
				cls := ""
				for _, c := range classes {
					if len(r.data) >= c.lo && len(r.data) < c.hi {
						cls = c.name
					}
				}
				for _, a := range []*acc{get(byClass, cls, cd.name), get(byKind, kindNames[r.kind], cd.name), get(byKind, "all", cd.name)} {
					a.n++
					a.raw += int64(len(r.data))
					a.out += int64(len(z))
					a.enc += te
					a.dec += td
					a.storedPol += pol
					if len(z) < len(r.data) {
						a.smallerCnt++
					}
				}
			}
		}
	}
	// Batched: one frame per chunk with all its records (default level).
	var bRaw, bOut int64
	var bEnc, bDec time.Duration
	for _, ch := range test {
		var all []byte
		for _, r := range ch {
			all = append(all, r.data...)
		}
		t := time.Now()
		z := codecs[1].enc.EncodeAll(all, nil)
		bEnc += time.Since(t)
		t = time.Now()
		_, _ = codecs[1].dec.DecodeAll(z, nil)
		bDec += time.Since(t)
		bRaw += int64(len(all))
		bOut += int64(len(z))
	}

	names := []string{}
	for _, cd := range codecs {
		names = append(names, cd.name)
	}
	fmt.Fprintf(w, "dictionary size: %d bytes (trained on %d records of %d other chunks)\n\n", len(d), len(samples), len(train))
	table := func(title string, m map[string]map[string]*acc, rows []string) {
		fmt.Fprintf(w, "### %s\n\n| %s | records | raw KiB |", title, title)
		for _, n := range names {
			fmt.Fprintf(w, " %s ratio / enc ns / dec ns |", n)
		}
		fmt.Fprintf(w, " zstd smaller (default) | store policy ratio |\n|---|---:|---:|")
		for range names {
			fmt.Fprint(w, "---:|")
		}
		fmt.Fprintln(w, "---:|---:|")
		for _, row := range rows {
			if m[row] == nil {
				continue
			}
			def := m[row]["default"]
			fmt.Fprintf(w, "| %s | %d | %.0f |", row, def.n, float64(def.raw)/1024)
			for _, n := range names {
				a := m[row][n]
				fmt.Fprintf(w, " %.2f / %d / %d |", float64(a.raw)/float64(a.out), a.enc.Nanoseconds()/int64(a.n), a.dec.Nanoseconds()/int64(a.n))
			}
			fmt.Fprintf(w, " %d%% | %.2f |\n", 100*def.smallerCnt/def.n, float64(def.raw)/float64(def.storedPol))
		}
		fmt.Fprintln(w)
	}
	var clsNames []string
	for _, c := range classes {
		clsNames = append(clsNames, c.name)
	}
	table("size class", byClass, clsNames)
	kinds := []string{"terrain", "buildings", "props", "vegetation", "debris", "misc", "all"}
	table("kind", byKind, kinds)
	fmt.Fprintf(w, "batched per chunk (default level): %d chunks, raw %.0f KiB, ratio %.2f, enc %d ns/chunk, dec %d ns/chunk\n",
		len(test), float64(bRaw)/1024, float64(bRaw)/float64(bOut), bEnc.Nanoseconds()/int64(len(test)), bDec.Nanoseconds()/int64(len(test)))
}
