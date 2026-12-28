package com.example.piliplus.tv.legacy;

import java.util.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class UploadQueueTest {
    private Video v(String id,long cid) {
        return new Video("BV000000000"+id,123,cid,"title","up","https://example.org/cover",0,45,1,"",0);
    }
    @Test public void retainOnlyActivePageAndExpandCurrentParts() {
        Video first=v("1",0),second=v("2",0),p1=v("2",21),p2=v("2",22),last=v("3",0);
        UploadQueue q=new UploadQueue(42,"click",3,Arrays.asList(first,second,second,last),p1,true);
        UploadQueue restored=UploadQueue.decode(q.at(p2).encode());
        assertEquals(3,restored.items.size());
        assertEquals("",restored.items.get(0).image);
        assertEquals(3,restored.page);
        assertEquals("click",restored.order);
        assertTrue(restored.more);
        List<Video> parts=restored.expand(Arrays.asList(p1,p2));
        assertEquals(2,Episodes.index(parts,restored.current));
        assertEquals(last.bvid,parts.get(3).bvid);
        assertEquals(first.bvid,parts.get(0).bvid);
    }
    @Test public void rejectBrokenAndUnrelatedState() {
        assertNull(UploadQueue.decode(null));
        assertNull(UploadQueue.decode("{}"));
        UploadQueue q=new UploadQueue(1,"pubdate",1,Arrays.asList(v("1",0)),v("1",4),false);
        assertThrows(IllegalArgumentException.class,()->q.at(v("3",3)));
        assertThrows(IllegalArgumentException.class,()->q.at(v("1",0)));
        assertNull(UploadQueue.decode(q.encode().replace("pubdate","bad")));
    }
}
