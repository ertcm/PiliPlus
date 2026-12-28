package com.example.piliplus.tv.legacy;

import java.util.List;
import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;

public class EpisodesTest {
    @Test public void endOfStreamPriorities() {
        for (int order=0;order<4;order++) {
            assertEquals(Episodes.End.STOP,Episodes.ending(true,false,true,false,order));
            assertEquals(Episodes.End.STOP,Episodes.ending(true,true,true,true,order));
            assertEquals(Episodes.End.HOLD,Episodes.ending(false,true,false,false,order));
            assertEquals(Episodes.End.HOLD,Episodes.ending(true,true,false,true,order));
        }
        assertEquals(Episodes.End.HOLD,Episodes.ending(true,true,false,false,0));
        assertEquals(Episodes.End.NEXT,Episodes.ending(true,true,false,false,1));
        assertEquals(Episodes.End.REPEAT,Episodes.ending(true,true,false,false,2));
        assertEquals(Episodes.End.NEXT,Episodes.ending(true,true,false,false,3));
        assertEquals(Episodes.End.WAIT_FOCUS,Episodes.ending(true,false,false,false,1));
    }

    @Test public void order() {
        assertEquals(-1, Episodes.target(-1, 3, 1, true));
        assertEquals(-1, Episodes.target(0, 1, 1, false));
        assertEquals(1, Episodes.target(0, 3, 1, false));
        assertEquals(-1, Episodes.target(2, 3, 1, false));
        assertEquals(0, Episodes.target(2, 3, 1, true));
        assertEquals(2, Episodes.target(0, 3, -1, true));
    }
    @Test public void mixedPartsAndSections() throws Exception {
        JSONObject raw = new JSONObject("{bvid:'BV1234567890',aid:8,cid:3,pages:[{cid:3},{cid:4}]}");
        Video current = Video.parse(raw);
        List<Video> pages = current.parts(raw.getJSONArray("pages"));
        JSONObject season = new JSONObject("{sections:[{episodes:[{bvid:'BV1234567890'}]}," +
                "{episodes:[{bvid:'BV9876543210',aid:9,page:{cid:5}},{bvid:'BV9876543210',aid:9,cid:5}]}]}");
        List<Video> all = Episodes.flatten(current, pages, season);
        assertEquals(3, all.size());
        assertSame(pages.get(1), all.get(1));
        assertEquals("BV9876543210/5", all.get(2).key());
        assertEquals(2,Episodes.index(all,all.get(2)));
        assertTrue(Episodes.previousPartNeeded(all.get(2),all.get(0),-1));
        assertFalse(Episodes.previousPartNeeded(all.get(2),all.get(0),1));
        assertFalse(Episodes.previousPartNeeded(all.get(1),all.get(0),-1));
        assertSame(pages.get(1),Episodes.lastPart(all.get(0),pages));
        assertSame(all.get(2),Episodes.lastPart(all.get(2),pages));
        assertSame(pages, Episodes.flatten(current, pages, null));
    }
}
