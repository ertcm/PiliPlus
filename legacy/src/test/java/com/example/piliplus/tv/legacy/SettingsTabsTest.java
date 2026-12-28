package com.example.piliplus.tv.legacy;

import org.junit.Test;
import static org.junit.Assert.*;

public class SettingsTabsTest {
    @Test public void allSettingsReachableExactlyOnce() {
        boolean[] seen=new boolean[28];
        SettingsTabs state=new SettingsTabs();
        assertEquals(SettingsTabs.TITLES.length,SettingsTabs.ROWS.length);
        for(int[] tab:SettingsTabs.ROWS) {
            assertTrue(tab.length>0 && tab.length<=6);
            for(int id:tab) {
                assertFalse(seen[id]);
                seen[id]=true;
                state.restore(id);
                assertEquals(id,state.active());
            }
        }
        for(boolean found:seen) assertTrue(found);
    }

    @Test public void heldArrowsAndReturn() {
        SettingsTabs state=new SettingsTabs();
        state.restore(23);
        for(int i=0;i<100;i++) state.select(state.row+1);
        assertEquals(6,state.active());
        state.move(1);
        assertEquals(-1,state.active());
        state.move(-1);
        state.select(state.remembered[state.tab]);
        assertEquals(6,state.active());
        state.restore(-1);
        assertEquals(-1,state.active());
        for(int i=0;i<100;i++) state.move(-1);
        assertEquals(0,state.tab);
    }
}
