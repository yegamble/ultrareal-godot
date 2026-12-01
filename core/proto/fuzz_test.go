package proto

import (
	"bytes"
	"testing"
)

// FuzzDecode feeds arbitrary bytes to the frame parser and every payload
// decoder. Properties: no panic, no oversized allocation, and for inputs that
// decode, encoding is a fixed point: enc(dec(enc(dec(x)))) == enc(dec(x)).
func FuzzDecode(f *testing.F) {
	for _, gc := range goldenCases() {
		f.Add(AppendMessage(nil, gc.req, gc.msg))
	}
	f.Add([]byte{8, 0, 0, 0, 0x90, 0, 0, 0, 0, 0, 0, 0})
	f.Add([]byte{0xff, 0xff, 0xff, 0x7f})
	f.Fuzz(func(t *testing.T, b []byte) {
		fr, _, err := ParseFrame(b)
		if err != nil {
			// Also run every decoder directly on the raw bytes as a payload.
			for _, ty := range allTypes() {
				_ = NewMessage(ty).DecodePayload(b)
			}
			return
		}
		m, err := Decode(fr)
		if err != nil {
			return
		}
		enc1 := m.AppendPayload(nil)
		m2 := NewMessage(fr.Type)
		if err := m2.DecodePayload(enc1); err != nil {
			t.Fatalf("re-decode of canonical encoding failed: %v", err)
		}
		if enc2 := m2.AppendPayload(nil); !bytes.Equal(enc1, enc2) {
			t.Fatalf("encoding not a fixed point:\n%x\n%x", enc1, enc2)
		}
	})
}
