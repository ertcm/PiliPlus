package com.example.piliplus.tv.legacy;

import org.junit.Test;
import static org.junit.Assert.*;

public class CommentClockTest {
    @Test public void stalledDecoderFreezesInsteadOfLoopingOrDroppingRows() {
        CommentClock c=new CommentClock();
        c.seek(7000,0);
        c.sync(7000,true,0);
        assertEquals(7200,c.frame(200));
        assertFalse(c.sync(7000,true,200));
        assertEquals(7350,c.frame(400));
        assertFalse(c.advancing(400));
        for(int n=400;n<=5000;n+=200) {
            assertFalse(c.sync(7000,true,n));
            assertEquals(7350,c.frame(n));
        }
        c.sync(7200,true,5200);
        assertTrue(c.advancing(5200));
        assertEquals(7350,c.frame(5200));
        assertEquals(7400,c.frame(5400));
    }
    @Test public void pauseThenBackwardSeekDoesNotRetainOldFloor() {
        CommentClock c=new CommentClock();
        c.seek(9000,0);
        c.sync(9000,true,0);
        assertEquals(9120,c.frame(120));
        c.sync(9000,false,140);
        assertEquals(9120,c.frame(9000));
        c.seek(8600,9200);
        assertEquals(8600,c.frame(9400));
        c.sync(8600,true,9700);
        assertEquals(8800,c.frame(9900));
    }
    @Test public void doubleSpeedAndLateTickAreNotSeeks() {
        CommentClock c=new CommentClock();
        c.rate(200,0,0);
        c.sync(0,true,0);
        assertEquals(400,c.frame(200));
        assertFalse(c.sync(3200,true,1600));
        assertEquals(3200,c.frame(1600));
        assertTrue(c.sync(19000,true,1800));
        assertTrue(c.sync(1000,true,1900));
        assertEquals(1100,c.frame(1950));
    }
    private static Comments.Row row(int start,int travel,int width,int mode) {
        Comments.Row row=new Comments.Row(start,0,mode,"test");
        row.travel=travel;
        row.width=width;
        return row;
    }

    @Test public void admitOnlyWhenSeparatedAtBothEndsOfTravel() {
        Comments.Row lead=row(1000,8000,160,1);
        assertTrue(Comments.canFollow(lead,row(3000,8000,160,1),1280,18));
        assertFalse(Comments.canFollow(lead,row(1300,8000,60,1),1280,18));
        assertFalse(Comments.canFollow(lead,row(3000,5000,160,1),1280,18));
        assertFalse(Comments.canFollow(lead,row(3000,8000,1500,1),1280,18));
        assertFalse(Comments.canFollow(lead,row(7000,8000,160,4),1280,18));
        assertFalse(Comments.canFollow(lead,row(7000,8000,160,5),1280,18));
    }

    @Test public void noOverflowAtEndOfLongVideo() {
        CommentClock c=new CommentClock();
        c.seek(Integer.MAX_VALUE-50,0);
        c.sync(Integer.MAX_VALUE-50,true,0);
        assertEquals(Integer.MAX_VALUE,c.frame(300));
    }
}
