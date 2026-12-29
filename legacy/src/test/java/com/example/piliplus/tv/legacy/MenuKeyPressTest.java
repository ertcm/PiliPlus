package com.example.piliplus.tv.legacy;

import org.junit.Test;
import static org.junit.Assert.*;

public class MenuKeyPressTest {
    private Runnable timer;
    private long delay;
    private int taps, searches;
    private final MenuKeyPress key = new MenuKeyPress(500, (task, ms) -> {
        timer = task;
        delay = ms;
    }, () -> taps++, () -> searches++);

    @Test public void shortTapWaitsForReleaseAndCannotTriggerSearchLater() {
        key.key(true, false, false, 0);
        assertEquals(0, taps);
        key.key(true, true, false, 200);
        key.key(false, false, false, 499);
        timer.run();
        assertEquals(1, taps);
        assertEquals(0, searches);
    }

    @Test public void heldWithoutRepeatsSearchesBeforeReleaseExactlyOnce() {
        key.key(true, false, false, 0);
        assertEquals(500, delay);
        timer.run();
        assertEquals(1, searches);
        key.key(true, true, true, 560);
        key.key(false, false, false, 700);
        assertEquals(0, taps);
        assertEquals(1, searches);
    }

    @Test public void explicitLongPressFlagWinsEvenWhenTimestampsMatch() {
        key.key(true, false, false, 0);
        key.key(true, true, true, 0);
        assertEquals(1, searches);
        key.key(false, false, false, 0);
        timer.run();
        assertEquals(0, taps);
        assertEquals(1, searches);
    }

    @Test public void releaseUsesElapsedTimeIfTimerHasNotRun() {
        key.key(true, false, false, 0);
        key.key(false, false, false, 500);
        timer.run();
        assertEquals(0, taps);
        assertEquals(1, searches);
    }

    @Test public void canceledPressCannotAffectTheNextOne() {
        key.key(true, false, false, 0);
        Runnable stale = timer;
        key.cancel();
        key.key(true, true, true, 500);
        key.key(false, false, false, 700);
        key.key(true, false, false, 0);
        stale.run();
        key.key(false, false, false, 50);
        assertEquals(1, taps);
        assertEquals(0, searches);
    }

    @Test public void cloudListHasNoShortActionAndIgnoresAnOrphanRepeat() {
        MenuKeyPress cloud = new MenuKeyPress(500, (task, ms) -> timer = task, null, () -> searches++);
        cloud.key(true, true, true, 600);
        cloud.key(false, false, false, 800);
        cloud.key(true, false, false, 0);
        cloud.key(false, false, false, 40);
        timer.run();
        assertEquals(0, searches);
        cloud.key(true, false, false, 0);
        timer.run();
        assertEquals(1, searches);
    }
}
