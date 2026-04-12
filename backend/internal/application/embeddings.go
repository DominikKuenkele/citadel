package application

import (
	"fmt"
	"math"
	"strconv"
	"strings"
)

// Float32sFromBytes decodes little-endian float32 bytes returned by the embedder service.
func Float32sFromBytes(b []byte) []float32 {
	n := len(b) / 4
	out := make([]float32, n)
	for i := range out {
		bits := uint32(b[i*4]) | uint32(b[i*4+1])<<8 | uint32(b[i*4+2])<<16 | uint32(b[i*4+3])<<24
		out[i] = math.Float32frombits(bits)
	}
	return out
}

// VectorLiteral encodes a float32 vector in pgvector text format: [1,2,3].
func VectorLiteral(v []float32) string {
	if len(v) == 0 {
		return "[]"
	}
	parts := make([]string, len(v))
	for i, value := range v {
		parts[i] = strconv.FormatFloat(float64(value), 'f', -1, 32)
	}
	return "[" + strings.Join(parts, ",") + "]"
}

// ZeroVectorLiteral returns a pgvector text literal for a zero vector of the given dimension.
func ZeroVectorLiteral(dim int) string {
	if dim <= 0 {
		return "[]"
	}
	parts := make([]string, dim)
	for i := range parts {
		parts[i] = "0"
	}
	return "[" + strings.Join(parts, ",") + "]"
}

// Float32sFromVectorText parses pgvector text format into a float32 slice.
func Float32sFromVectorText(text string) ([]float32, error) {
	trimmed := strings.TrimSpace(text)
	if trimmed == "" {
		return nil, nil
	}
	if trimmed == "[]" {
		return []float32{}, nil
	}
	if !strings.HasPrefix(trimmed, "[") || !strings.HasSuffix(trimmed, "]") {
		return nil, fmt.Errorf("invalid vector text: %q", text)
	}
	body := strings.TrimSuffix(strings.TrimPrefix(trimmed, "["), "]")
	if strings.TrimSpace(body) == "" {
		return []float32{}, nil
	}
	rawParts := strings.Split(body, ",")
	out := make([]float32, len(rawParts))
	for i, part := range rawParts {
		value, err := strconv.ParseFloat(strings.TrimSpace(part), 32)
		if err != nil {
			return nil, fmt.Errorf("parse vector component %q: %w", part, err)
		}
		out[i] = float32(value)
	}
	return out, nil
}
