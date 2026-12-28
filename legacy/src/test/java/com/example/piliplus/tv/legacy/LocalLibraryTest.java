package com.example.piliplus.tv.legacy;

import org.json.JSONObject;
import java.util.Arrays;
import java.util.List;
import org.junit.Test;
import static org.junit.Assert.*;

public class LocalLibraryTest {
    private Video video(long cid, String part) throws Exception {
        return Video.parse(new JSONObject().put("bvid","BV1xx411c7mD").put("title","电视")
                .put("author","Alice").put("cid",cid).put("part",part));
    }

    @Test public void localSearchMatchesMetadataAndParts() throws Exception {
        Video first = video(1,"上集");
        List<Video> source = Arrays.asList(first,video(2,"下集"));
        for (String term : new String[]{"电视"," ALICE ","bv1xx",""})
            assertEquals(2,LocalLibrary.filter(source,term).size());
        assertEquals(Arrays.asList(first),LocalLibrary.filter(source,"上集"));
        assertTrue(LocalLibrary.filter(source,"不存在").isEmpty());
    }

    @Test public void selectOnlyFilteredParts() throws Exception {
        Video a = video(1,"上集"), b = video(2,"下集");
        LocalLibrary batch = new LocalLibrary(LocalLibrary.filter(Arrays.asList(a,b),"下集"),false);
        batch.all();
        assertFalse(batch.checked.contains(a.key()));
        assertTrue(batch.checked.contains(b.key()));
        batch.all();
        assertTrue(batch.checked.isEmpty());
        batch.toggle(0);
        assertTrue(batch.choices()[0].contains("1 / 1"));
        batch.toggle(0);
        assertTrue(batch.checked.isEmpty());
    }

    @Test public void starsUseOneEntryPerBvid() throws Exception {
        Video first = video(1,"上集");
        LocalLibrary batch = new LocalLibrary(Arrays.asList(first),true);
        batch.toggle(0);
        assertTrue(batch.checked.contains(batch.key(video(2,"下集"))));
    }
}
