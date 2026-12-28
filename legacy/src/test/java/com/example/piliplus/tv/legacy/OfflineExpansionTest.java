package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class OfflineExpansionTest {
    private Video video(int bv,int page) {
        return new Video("BV123456789"+bv,10+bv,100*bv+page,"视频"+bv,"作者","",0,90,page,"分集"+page,0);
    }

    private OfflineBatch batch() {
        Video here=video(2,1);
        List<Video> all=Arrays.asList(video(1,1),here,video(2,2),video(3,1));
        OfflineBatch batch=new OfflineBatch(all,null);
        batch.source=new Catalog.Detail(here,all.subList(1,3),all,"",4);
        batch.source.albumId=7;
        return batch;
    }

    @Test public void expandCheckedInPlaceAndRetainPartChoices() throws Exception {
        OfflineBatch original=batch();
        original.selection.toggle(0);
        original.selection.toggle(2);
        Set<String> all=new HashSet<>();
        for(Video row:original.selection.rows) all.add(row.bvid);
        OfflineBatch next=original.expand(all,v->{
            assertNotEquals(video(2,1).bvid,v.bvid);
            return Arrays.asList(v,video(v.aid==11?1:3,2));
        });
        assertEquals(0,next.failures);
        assertEquals(6,next.selection.rows.size());
        assertEquals(3,next.chosen().size());
        assertEquals(video(1,2).key(),next.chosen().get(1).key());
        assertEquals(video(2,2).key(),next.chosen().get(2).key());
        assertEquals(2,original.chosen().size());
        next.selection.toggle(0);
        OfflineBatch again=next.expand(all,v->{ throw new AssertionError("reloaded"); });
        assertEquals(2,again.chosen().size());
        assertEquals(video(1,2).key(),again.chosen().get(0).key());
    }

    @Test public void oneFailureCanBeRetriedWithoutReloadingSiblings() throws Exception {
        OfflineBatch original=batch();
        original.selection.all();
        Set<String> both=new HashSet<>(Arrays.asList(video(1,1).bvid,video(3,1).bvid));
        OfflineBatch partial=original.expand(both,v->{
            if(v.aid==11) throw new IOException();
            return Arrays.asList(v,video(3,2));
        });
        assertEquals(1,partial.failures);
        assertEquals(5,partial.chosen().size());
        assertTrue(partial.pending(video(1,1)));
        assertFalse(partial.pending(video(3,1)));
        OfflineBatch done=partial.expand(both,v->{
            assertEquals(11,v.aid);
            return Arrays.asList(v,video(1,2));
        });
        assertEquals(6,done.chosen().size());
        assertEquals(0,done.failures);
    }

    @Test public void badDetailsDoNotReplaceOriginal() throws Exception {
        OfflineBatch original=batch();
        original.selection.toggle(0);
        Video picked=video(1,1);
        for(List<Video> rows:Arrays.asList(Arrays.asList(picked,picked),
                Arrays.asList(picked,video(2,2)),Collections.singletonList(video(1,2)),Collections.<Video>emptyList())) {
            OfflineBatch next=original.expand(Collections.singleton(picked.bvid),v->rows);
            assertEquals(1,next.failures);
            assertEquals(1,next.chosen().size());
            assertEquals(picked.key(),next.chosen().get(0).key());
            assertTrue(next.pending(picked));
        }
    }

    @Test public void cancelAfterOneRequestKeepsOriginalSelection() {
        OfflineBatch original=batch();
        original.selection.all();
        Set<String> both=new HashSet<>(Arrays.asList(video(1,1).bvid,video(3,1).bvid));
        assertThrows(InterruptedException.class,()->original.expand(both,v->{
            if(v.aid==13) throw new InterruptedException();
            return Arrays.asList(v,video(1,2));
        }));
        assertTrue(original.pending(video(1,1)));
        assertEquals(4,original.chosen().size());
    }
}
