// Package vectors is the one place that knows how a photo's vector
// travels and is compared: base64 of 768 little-endian float32 on the
// wire, a []float32 of length 1 in memory.
package vectors

import (
	"encoding/base64"
	"encoding/binary"
	"errors"
	"math"
)

const (
	// Dim is the number of values the SigLIP 2 base model produces.
	Dim = 768
	// EncodedLen is the exact length of an encoded vector.
	EncodedLen = Dim * 4 / 3 * 4 // base64 of Dim*4 bytes; divides evenly
)

var (
	ErrLength = errors.New("a vector must be base64 of exactly 768 float32 values")
	ErrValue  = errors.New("a vector may not contain NaN or infinite values")
	ErrZero   = errors.New("a vector may not be all zeros")
)

// Encode returns v in its wire form. It does not change v.
func Encode(v []float32) string {
	raw := make([]byte, len(v)*4)
	for i, x := range v {
		binary.LittleEndian.PutUint32(raw[i*4:], math.Float32bits(x))
	}
	return base64.StdEncoding.EncodeToString(raw)
}

// Decode reads a vector from its wire form and returns it scaled to
// length 1, so that Dot of two decoded vectors is their cosine.
func Decode(s string) ([]float32, error) {
	if len(s) != EncodedLen {
		return nil, ErrLength
	}
	raw, err := base64.StdEncoding.DecodeString(s)
	if err != nil || len(raw) != Dim*4 {
		return nil, ErrLength
	}
	v := make([]float32, Dim)
	var sum float64
	for i := range v {
		x := math.Float32frombits(binary.LittleEndian.Uint32(raw[i*4:]))
		if math.IsNaN(float64(x)) || math.IsInf(float64(x), 0) {
			return nil, ErrValue
		}
		v[i] = x
		sum += float64(x) * float64(x)
	}
	if sum == 0 || math.IsInf(sum, 0) {
		return nil, ErrZero
	}
	scale := float32(1 / math.Sqrt(sum))
	for i := range v {
		v[i] *= scale
	}
	return v, nil
}

// Dot is the dot product of two vectors of the same length. For
// vectors from Decode it is their cosine similarity.
func Dot(a, b []float32) float32 {
	var sum float32
	for i := range a {
		sum += a[i] * b[i]
	}
	return sum
}
