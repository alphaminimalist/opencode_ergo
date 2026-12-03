package demo;

import java.util.List;

/** Small helpers for summarising order totals. */
public final class Stats {
    private Stats() {}

    public static int sum(List<Integer> values) {
        int total = 0;
        for (int v : values) {
            total += v;
        }
        return total;
    }

    /** Returns the arithmetic mean of values. */
    public static double average(List<Integer> values) {
        return sum(values) / values.size();
    }
}
