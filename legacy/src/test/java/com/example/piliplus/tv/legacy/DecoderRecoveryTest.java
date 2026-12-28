package com.example.piliplus.tv.legacy;

import org.junit.Test;
import static org.junit.Assert.*;

public class DecoderRecoveryTest {
    @Test public void onlyForcedSystemResourceFailure() {
        DecoderRecovery r=new DecoderRecovery();
        r.error(0,-12,false);
        r.error(1,-12,true);
        r.error(1,-38,false);
        r.error(2,-12,false);
        assertFalse(r.accept());
        assertEquals(1,r.mode(1,23));
    }

    @Test public void oneEpisodeOnly() {
        DecoderRecovery r=new DecoderRecovery();
        r.error(1,-12,false);
        assertEquals(1,r.mode(1,23));
        assertTrue(r.accept());
        assertFalse(r.accept());
        r.start();
        assertEquals(2,r.mode(1,23));
        assertEquals(3,r.mode(1,16));
        r.reset();
        assertEquals(1,r.mode(1,16));
        assertFalse(r.accept());
    }
}
