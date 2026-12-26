package com.example.piliplus.tv.legacy;

import org.junit.Test;

import static org.junit.Assert.*;

import org.json.JSONObject;
import org.junit.Rule;
import org.junit.rules.TemporaryFolder;
import java.io.File;
import java.io.FileOutputStream;
import java.util.Collections;
import java.util.List;

public final class PublicFeedCacheTest {
    @Rule public TemporaryFolder files = new TemporaryFolder();

    private Video video() throws Exception {
        return Video.parse(new JSONObject().put("bvid", "BV123456789a").put("title", "天气预报")
                .put("pic", "https://i0.hdslb.com/x.jpeg?session=private#part").put("position", 9000));
    }

    @Test public void previewIsBoundedAndDoesNotPersistProgressOrUrlParameters() throws Exception {
        File dir = files.newFolder();
        PublicFeedCache cache = new PublicFeedCache(dir, Shelf.POPULAR);
        cache.write(Collections.nCopies(40, video()));
        List<Video> shown = cache.read(System.currentTimeMillis());
        assertEquals(24, shown.size());
        assertEquals(0, shown.get(0).position);
        assertEquals("https://i0.hdslb.com/x.jpeg", shown.get(0).image);
        assertEquals("天气预报", shown.get(0).title);
        assertTrue(new PublicFeedCache(dir, Shelf.RANK).read(System.currentTimeMillis()).isEmpty());
        assertTrue(cache.read(System.currentTimeMillis() + 86400001).isEmpty());
    }

    @Test public void truncatedOrFutureEntriesAreIgnored() throws Exception {
        File dir = files.newFolder();
        PublicFeedCache cache = new PublicFeedCache(dir, Shelf.RANK);
        cache.write(Collections.singletonList(video()));
        assertTrue(cache.read(1L).isEmpty());
        cache.write(Collections.singletonList(video()));
        try (FileOutputStream output = new FileOutputStream(dir.listFiles()[0])) { output.write('['); }
        assertTrue(cache.read(System.currentTimeMillis()).isEmpty());
    }

    @Test public void cacheCannotStorePersonalPages() {
        for (int type : new int[]{Shelf.SEARCH, Shelf.HISTORY, Shelf.STARS, Shelf.SETTINGS})
            assertThrows(IllegalArgumentException.class, () -> new PublicFeedCache(files.getRoot(), type));
    }

    @Test public void previewIsOnlyAppliedBeforeFirstPage() throws Exception {
        Shelf popular = new Shelf(Shelf.POPULAR);
        List<Video> one = Collections.singletonList(video());
        popular.preview(one);
        assertTrue(popular.cached);
        assertFalse(popular.needData());
        popular.loaded(1, one);
        popular.preview(one);
        assertFalse(popular.cached);
        Shelf search = new Shelf(Shelf.SEARCH);
        search.preview(one);
        assertTrue(search.items.isEmpty());
        search.query = one.get(0).bvid;
        search.loaded(1, one);
        assertTrue(search.end);
    }
}
