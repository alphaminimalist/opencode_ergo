// Package stats has small helpers for summarising order totals.
package stats

// Sum returns the total of all values.
func Sum(values []int) int {
	total := 0
	for _, v := range values {
		total += v
	}
	return total
}

// Average returns the arithmetic mean of values.
func Average(values []int) float64 {
	return float64(Sum(values) / len(values))
}
