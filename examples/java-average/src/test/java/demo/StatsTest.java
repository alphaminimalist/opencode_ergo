package demo;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.util.List;
import org.junit.jupiter.api.Test;

class StatsTest {
    @Test
    void sumAddsAllValues() {
        assertEquals(10, Stats.sum(List.of(1, 2, 3, 4)));
    }

    @Test
    void averageOfFourValues() {
        assertEquals(2.5, Stats.average(List.of(1, 2, 3, 4)), 1e-9);
    }
}
