package com.example.piliplus.tv.legacy;

import org.junit.Test;
import java.util.Arrays;
import static org.junit.Assert.*;
import static com.example.piliplus.tv.legacy.Shelf.*;

public class NavigationTest {
    @Test public void holdSpeedIsIndependentOfFastRepeatRate() {
        for(int interval:new int[]{10,25,50,100}) {
            PlaybackActivity.SeekRepeat repeat=new PlaybackActivity.SeekRepeat();
            int steps=0;
            for(int t=0;t<=2750;t+=interval)
                if(repeat.accept(100,100+t,true,t==0)) steps++;
            assertEquals(13,steps);
        }
    }

    @Test public void tapsReversalsAndDelayedEventsRemainResponsive() {
        PlaybackActivity.SeekRepeat repeat=new PlaybackActivity.SeekRepeat();
        assertTrue(repeat.accept(0,0,true,true));
        assertTrue(repeat.accept(50,50,true,true));
        assertFalse(repeat.accept(50,350,true,false));
        assertTrue(repeat.accept(50,351,false,false));
        assertTrue(repeat.accept(50,8050,false,false));
        assertFalse(repeat.accept(50,8060,false,false));
    }

    @Test public void corruptedSettingsRecover() {
        Navigation nav = new Navigation("2,2,-1,999,x", -1, 99);
        assertEquals(Arrays.asList(SEARCH,SETTINGS),nav.tabs());
        assertEquals(SEARCH,nav.start);
        assertFalse(nav.toggle(SEARCH));
        assertFalse(nav.toggle(SETTINGS));
        assertEquals(SETTINGS,nav.order.size());
    }

    @Test public void olderTabOrderAppendsOfflineWithoutRequestingAFeed() {
        Navigation nav=new Navigation("5,0,4,7,3,1,6,2,9,8",1<<RANK,HISTORY);
        assertEquals(HISTORY,nav.start);
        assertFalse(nav.visible(RANK));
        assertEquals(OFFLINE,nav.neighbor(PGC,1,false));
        assertEquals(SETTINGS,nav.neighbor(OFFLINE,1,false));
        assertFalse(new Shelf(OFFLINE).needData());
        nav.setStart(OFFLINE);
        assertEquals(OFFLINE,nav.start);
        nav.toggle(OFFLINE);
        assertEquals(SEARCH,nav.start);
    }

    @Test public void hiddenStartAndMovement() {
        Navigation nav = new Navigation("",0,POPULAR);
        nav.move(RANK,-1);
        assertEquals(RANK,nav.neighbor(RECOMMEND,1,false));
        nav.toggle(POPULAR);
        assertEquals(RECOMMEND,nav.start);
        assertEquals(WEEKLY,nav.neighbor(RANK,1,false));
        nav.setStart(POPULAR);
        assertTrue(nav.visible(POPULAR));
        assertEquals(POPULAR,nav.start);
        assertEquals(SETTINGS,nav.neighbor(RECOMMEND,-1,true));
        assertEquals(RECOMMEND,nav.neighbor(SETTINGS,1,true));
        assertEquals(SETTINGS,nav.neighbor(SETTINGS,1,false));
    }

    @Test public void customSeekRemainsBounded() {
        assertEquals(5000,PlaybackActivity.seekStep(0,9000000,5,true));
        assertEquals(30000,PlaybackActivity.seekStep(4000,9000000,30,false));
        assertEquals(300000,PlaybackActivity.seekStep(5000,9000000,60,true));
        assertEquals(180000,PlaybackActivity.seekStep(5000,9000000,10,true));
    }
}
