package com.example.piliplus.tv.legacy;

import java.util.Arrays;
import java.util.List;
import org.junit.Test;
import static org.junit.Assert.*;

public class PlaybackStatsTest {
    private Comments.Row row(int start) { return new Comments.Row(start,0,1,"x"); }
    @Test public void binsAndBoundaries() {
        List<Comments.Row> rows = Arrays.asList(row(-1),row(0),row(500),row(999),row(1000));
        assertArrayEquals(new int[]{50,100},PlaybackStats.histogram(rows,1000,2));
        assertArrayEquals(new int[]{0,0},PlaybackStats.histogram(rows,0,2));
        assertArrayEquals(new int[]{0,100},PlaybackStats.histogram(
                Arrays.asList(row(1999999999)),2000000000,2));
    }
    @Test public void selectNearestTime() {
        List<Comments.Row> rows = Arrays.asList(row(200),row(400),row(700));
        assertEquals(0,PlaybackStats.nearest(rows,0));
        assertEquals(1,PlaybackStats.nearest(rows,350));
        assertEquals(1,PlaybackStats.nearest(rows,400));
        assertEquals(2,PlaybackStats.nearest(rows,900));
    }
}
