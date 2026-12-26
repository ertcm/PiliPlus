package com.example.piliplus.tv.legacy;

import org.junit.Test;
import static org.junit.Assert.*;

public final class CommentStyleTest {
    @Test public void defaultsAndInvalidSelectionsKeepSafeBudgets() {
        CommentStyle light = new CommentStyle(true, o -> o.initial);
        CommentStyle standard = new CommentStyle(false, o -> o.initial);
        assertEquals(4, light.maxRows);
        assertEquals(8, standard.maxRows);
        assertEquals(29, light.size);
        assertEquals(8500, light.travel);
        assertEquals(255, light.opacity);
        assertEquals(100, light.range);
        assertEquals(125, light.linePercent);
        for (int invalid : new int[]{-1, 100, Integer.MAX_VALUE}) {
            CommentStyle safe = new CommentStyle(true, o -> invalid);
            assertEquals(light.maxRows, safe.maxRows);
            assertEquals(light.size, safe.size);
            assertEquals(light.opacity, safe.opacity);
            assertEquals(light.travel, safe.travel);
        }
    }

    @Test public void largeTextAndSmallRangeUseOnlyWholeRows() {
        CommentStyle style = new CommentStyle(false, o -> o == CommentStyle.Option.RANGE ? 0 :
                o.labels.length - 1);
        assertEquals(42, style.size);
        assertEquals(102, style.opacity);
        assertEquals(25, style.range);
        assertEquals(5000, style.travel);
        assertEquals(8, style.maxRows);
        float step = style.size * style.linePercent / 100f;
        int count = style.slots(720, step);
        assertEquals(2, count);
        assertTrue(style.offset(720, step, count) + step * count <= 180);
        assertEquals(1, style.slots(0, step));
        assertEquals(64, style.slots(8192, 0));
    }

    @Test public void filtersTreatTopAndBottomAsFixedAndKeepRollingModesTogether() {
        for (int n = 0; n < 4; n++) {
            int value = n;
            CommentStyle style = new CommentStyle(true, o -> o == CommentStyle.Option.TYPE ? value : o.initial);
            for (int i = 1; i <= 3; i++) assertEquals(n != 2, style.visible(i));
            assertEquals(n == 0 || n == 2, style.visible(4));
            assertEquals(n != 1, style.visible(5));
            assertFalse(style.visible(6));
        }
    }
}
