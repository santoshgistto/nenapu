package vectors_test

import (
	"encoding/base64"
	"encoding/binary"
	"math"
	"strings"
	"testing"

	"nenapu/server/internal/vectors"
)

func unit(i int) []float32 {
	v := make([]float32, vectors.Dim)
	v[i] = 1
	return v
}

func length(v []float32) float64 {
	var sum float64
	for _, x := range v {
		sum += float64(x) * float64(x)
	}
	return math.Sqrt(sum)
}

func TestEncodedLength(t *testing.T) {
	if got := len(vectors.Encode(unit(0))); got != vectors.EncodedLen {
		t.Fatalf("encoded length = %d, want %d", got, vectors.EncodedLen)
	}
	if vectors.EncodedLen != 4096 {
		t.Fatalf("EncodedLen = %d, want 4096", vectors.EncodedLen)
	}
}

func TestRoundTrip(t *testing.T) {
	in := make([]float32, vectors.Dim)
	for i := range in {
		in[i] = float32(i%7) - 3
	}
	out, err := vectors.Decode(vectors.Encode(in))
	if err != nil {
		t.Fatal(err)
	}
	if len(out) != vectors.Dim {
		t.Fatalf("len = %d", len(out))
	}
	// Same direction as the input, at length 1.
	if l := length(out); math.Abs(l-1) > 1e-5 {
		t.Fatalf("length = %v, want 1", l)
	}
	scale := float64(in[0]) / float64(out[0])
	for i := range in {
		if math.Abs(float64(out[i])*scale-float64(in[i])) > 1e-4 {
			t.Fatalf("value %d changed direction: in %v out %v", i, in[i], out[i])
		}
	}
}

func TestBytesAreLittleEndianFloat32(t *testing.T) {
	raw := make([]byte, vectors.Dim*4)
	binary.LittleEndian.PutUint32(raw[4:], math.Float32bits(2))
	out, err := vectors.Decode(base64.StdEncoding.EncodeToString(raw))
	if err != nil {
		t.Fatal(err)
	}
	if out[1] != 1 || out[0] != 0 {
		t.Fatalf("out[0], out[1] = %v, %v; want 0, 1", out[0], out[1])
	}
}

func TestDecodeRejects(t *testing.T) {
	nan := unit(0)
	nan[5] = float32(math.NaN())
	inf := unit(0)
	inf[5] = float32(math.Inf(1))
	cases := map[string]string{
		"not base64":   strings.Repeat("!", vectors.EncodedLen),
		"too short":    vectors.Encode(unit(0))[:4092],
		"too long":     vectors.Encode(unit(0)) + "AAAA",
		"empty":        "",
		"zero vector":  vectors.Encode(make([]float32, vectors.Dim)),
		"not a number": vectors.Encode(nan),
		"infinite":     vectors.Encode(inf),
	}
	for name, in := range cases {
		if _, err := vectors.Decode(in); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
}

func TestDot(t *testing.T) {
	if got := vectors.Dot(unit(3), unit(3)); got != 1 {
		t.Fatalf("same = %v", got)
	}
	if got := vectors.Dot(unit(3), unit(4)); got != 0 {
		t.Fatalf("different = %v", got)
	}
}

func TestDecodeDim(t *testing.T) {
	in := make([]float32, 128)
	in[3] = 2
	encoded := vectors.Encode(in)
	if len(encoded) != 684 {
		t.Fatalf("encoded length = %d, want 684", len(encoded))
	}
	v, err := vectors.DecodeDim(encoded, 128)
	if err != nil || v[3] != 1 {
		t.Fatalf("got %v, %v; want length 1", v, err)
	}
	if _, err := vectors.DecodeDim(vectors.Encode(unit(0)), 128); err == nil || !strings.Contains(err.Error(), "128") {
		t.Fatalf("a longer vector gave %v", err)
	}
}
