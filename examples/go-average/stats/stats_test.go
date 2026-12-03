package stats

import "testing"

func TestSum(t *testing.T) {
	if got := Sum([]int{1, 2, 3, 4}); got != 10 {
		t.Fatalf("Sum = %d, want 10", got)
	}
}

func TestAverage(t *testing.T) {
	got := Average([]int{1, 2, 3, 4})
	want := 2.5
	if got != want {
		t.Fatalf("Average([1 2 3 4]) = %v, want %v", got, want)
	}
}
