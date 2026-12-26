package com.example.piliplus.tv.legacy;

import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.File;
import java.io.RandomAccessFile;

import static org.junit.Assert.*;

public final class PublicCoverCacheTest {
    @Rule public TemporaryFolder files = new TemporaryFolder();
    private static final String URL = "https://i0.hdslb.com/image.jpg";
    private final byte[] jpeg = new byte[]{2, 4, 6};

    @Test public void firstScreenNeverMixesPagesSizesOrReorderedCards() {
        File root = files.getRoot();
        PublicCoverCache target = new PublicCoverCache(root, Shelf.POPULAR, 1);
        target.write(URL, 240, jpeg);
        long now = System.currentTimeMillis();
        assertArrayEquals(jpeg, new PublicCoverCache(root, Shelf.POPULAR, 1).read(URL, 240, now));
        assertNull(new PublicCoverCache(root, Shelf.POPULAR, 0).read(URL, 240, now));
        assertNull(new PublicCoverCache(root, Shelf.RANK, 1).read(URL, 240, now));
        assertNull(target.read(URL, 384, now));
        assertNull(target.read(URL + "2", 240, now));
        assertNull(target.read(URL, 240, now + 86400000));
        assertNull(target.read(URL, 240, 1L));
        target.write(URL + "2", 240, new byte[]{42});
        assertNull(target.read(URL, 240, System.currentTimeMillis()));
        assertArrayEquals(new byte[]{42}, target.read(URL + "2", 240, System.currentTimeMillis()));
        assertEquals(1, root.list().length);
    }

    @Test public void privateScreensAndLargeOrParameterizedImagesNeverGoToDisk() {
        File root = files.getRoot();
        for (int type : new int[]{Shelf.STARS, Shelf.SEARCH, Shelf.HISTORY, Shelf.SETTINGS}) {
            assertFalse(PublicCoverCache.accepts(type, 0));
            assertThrows(IllegalArgumentException.class, () -> new PublicCoverCache(root, type, 0));
        }
        assertFalse(PublicCoverCache.accepts(Shelf.RANK, -1));
        assertFalse(PublicCoverCache.accepts(Shelf.POPULAR, 8));
        PublicCoverCache target = new PublicCoverCache(root, Shelf.RANK, 7);
        target.write(URL + "?token=private", 384, jpeg);
        target.write(URL + "#private", 384, jpeg);
        target.write(URL, 384, new byte[128 * 1024]);
        assertEquals(0, root.list().length);
        for (int type : new int[]{Shelf.POPULAR, Shelf.RANK})
            for (int i = 0; i < 8; i++)
                new PublicCoverCache(root, type, i).write(URL, 384, new byte[128 * 1024 - 512]);
        assertEquals(16, root.list().length);
        for (File file : root.listFiles()) assertTrue(file.length() <= 128 * 1024);
    }

    @Test public void corruptedTruncatedOrMissingCacheIsAnOrdinaryMiss() throws Exception {
        File root = files.getRoot();
        PublicCoverCache target = new PublicCoverCache(root, Shelf.RANK, 0);
        target.write(URL, 384, jpeg);
        try (RandomAccessFile file = new RandomAccessFile(root.listFiles()[0], "rw")) {
            file.seek(file.length() - 1);
            file.write(0);
            assertNull(target.read(URL, 384, System.currentTimeMillis()));
            file.setLength(8);
            assertNull(target.read(URL, 384, System.currentTimeMillis()));
        }
        target = new PublicCoverCache(null, Shelf.POPULAR, 0);
        target.write(URL, 240, jpeg);
        assertNull(target.read(URL, 240, System.currentTimeMillis()));
    }
}
