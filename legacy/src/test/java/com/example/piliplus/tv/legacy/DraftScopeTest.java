package com.example.piliplus.tv.legacy;

import java.util.ArrayList;
import org.junit.Test;
import static org.junit.Assert.*;

public class DraftScopeTest {
    private final DraftScope guest=new DraftScope(0), a=new DraftScope(12), b=new DraftScope(123);
    private final String video="BV1xx411c7mD/123";

    @Test public void oldKeysStayWithGuest() {
        assertEquals(video,guest.key(video));
        assertTrue(guest.owns(video));
        assertFalse(a.owns(video));
        assertFalse(guest.owns(a.key(video)));
        assertFalse(a.owns(b.key(video)));
        assertTrue(a.owns(a.key(video)));
        assertNotEquals(a.key(video),a.key(video+"4"));
    }

    @Test public void independentLimits() {
        ArrayList<String> keys=new ArrayList<>();
        for(int i=0;i<99;i++) keys.add(a.key(video+i));
        keys.add(b.key(video));
        keys.add(guest.key(video));
        assertFalse(a.full(keys));
        keys.add(a.key(video+"99"));
        assertTrue(a.full(keys));
        assertFalse(b.full(keys));
        assertFalse(guest.full(keys));
    }

    @Test(expected=IllegalArgumentException.class)
    public void unknownIsNotGuest() { new DraftScope(-1); }
}
