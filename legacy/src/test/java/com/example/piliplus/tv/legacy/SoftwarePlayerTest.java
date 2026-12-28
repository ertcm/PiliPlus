package com.example.piliplus.tv.legacy;

import org.junit.Test;

import static org.junit.Assert.*;

public class SoftwarePlayerTest {
    @Test public void scaledClockAndDanmaku() {
        SoftwarePlayer.FrameClock c=new SoftwarePlayer.FrameClock();
        for(int rate=50;rate<=200;rate+=5) {
            c.rate(rate);
            c.start(7200000,10000);
            assertEquals(PlaybackRate.wall(7200000+rate*10,rate)-PlaybackRate.wall(7200000,rate),c.delay(7200000+rate*10,10000));
            assertEquals(rate*10,PlaybackRate.elapsed(1000,rate));
            assertTrue(c.present(7200000+rate*10,11000));
        }
    }

    @Test public void rateBounds() {
        assertEquals("1.05 ×",PlaybackRate.label(105));
        assertEquals("0.5 ×",PlaybackRate.label(50));
        assertEquals("2 ×",PlaybackRate.label(200));
        assertEquals(100,PlaybackRate.valid(-1));
        assertEquals(50,PlaybackRate.adjust(55,-25));
        assertEquals(200,PlaybackRate.adjust(195,25));
    }

    @Test public void sustainedLatenessCannotFreezePictureWithMovingComments() {
        for (int lag : new int[]{111, 125, 180, 260, 480, 749, 750, 751, 1900}) {
            SoftwarePlayer.FrameClock clock = new SoftwarePlayer.FrameClock();
            clock.start(0, 1000);
            int run = 0, missed = 0;
            for (int frame = 1; frame <= 24 * 100; frame++) {
                int pts = frame * 1000 / 24;
                long now = 1000L + pts + lag;
                assertEquals(0, clock.delay(pts, now));
                if (clock.present(pts, now)) run = 0;
                else { ++missed; assertTrue(++run <= 2); }
            }
            assertEquals(lag > 750 ? 0 : 2, missed);
        }
    }

    @Test public void shortBacklogCanCatchUpWithoutSlowingPlayback() {
        SoftwarePlayer.FrameClock c = new SoftwarePlayer.FrameClock();
        c.start(0, 1000);
        assertFalse(c.present(40, 1200));
        assertFalse(c.present(80, 1201));
        assertTrue(c.present(120, 1202));
        assertEquals(35, c.delay(240, 1205));
        assertTrue(c.present(240, 1350));
    }

    @Test public void pauseSeekAndTimestampJumpsResetPresentationDeadlines() {
        SoftwarePlayer.FrameClock c = new SoftwarePlayer.FrameClock();
        assertEquals(0, c.delay(3000, 20000));
        assertFalse(c.present(3040, 20200));
        c.reset();
        assertEquals(0, c.delay(3040, 40500));
        assertEquals(40, c.delay(3080, 40500));
        assertEquals(0, c.delay(770000, 40600));
        assertTrue(c.present(770000, 40600));
        assertEquals(0, c.delay(1000, 40900));
        assertTrue(c.present(1000, 40901));
        assertEquals(39, c.delay(1040, 40901));
    }

    @Test public void canvasFallbackIsSelectedForAffectedCompositors() {
        assertFalse(SoftwarePlayer.useCanvas(0, 14));
        assertTrue(SoftwarePlayer.useCanvas(0, 15));
        assertTrue(SoftwarePlayer.useCanvas(0, 16));
        assertTrue(SoftwarePlayer.useCanvas(0, 17));
        assertTrue(SoftwarePlayer.useCanvas(0, 18));
        assertFalse(SoftwarePlayer.useCanvas(0, 19));
        assertFalse(SoftwarePlayer.useCanvas(0, 23));
    }

    @Test public void explicitlySelectedOutputWinsOverAutomaticDetection() {
        assertEquals(4, SoftwarePlayer.MODES.length);
        assertFalse(SoftwarePlayer.preferSoftware(1));
        assertTrue(SoftwarePlayer.preferSoftware(2));
        assertTrue(SoftwarePlayer.preferSoftware(3));
        for (int sdk = 14; sdk <= 23; sdk++) {
            assertFalse(SoftwarePlayer.useCanvas(1, sdk));
            assertFalse(SoftwarePlayer.useCanvas(2, sdk));
            assertTrue(SoftwarePlayer.useCanvas(3, sdk));
        }
    }
}
