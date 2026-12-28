package com.example.piliplus.tv.legacy;

import java.util.List;

final class PlaybackStats {
    static int[] histogram(List<Comments.Row> rows, int duration, int buckets) {
        int[] counts = new int[buckets];
        if (duration <= 0) return counts;
        for (Comments.Row row : rows) {
            if (row.start >= 0 && row.start < duration)
                counts[(int)((long)row.start * buckets / duration)]++;
        }
        int peak = 1;
        for (int n : counts) peak = Math.max(peak,n);
        for (int i = 0; i < counts.length; i++) counts[i] = 100 * counts[i] / peak;
        return counts;
    }

    static int nearest(List<Comments.Row> rows, int position) {
        int low = 0, high = rows.size();
        while (low < high) {
            int center = (low+high) >>> 1;
            if (rows.get(center).start < position) low = center+1;
            else high = center;
        }
        if (low == 0) return 0;
        if (low == rows.size() || position - rows.get(low-1).start <= rows.get(low).start-position)
            return low-1;
        return low;
    }
}
