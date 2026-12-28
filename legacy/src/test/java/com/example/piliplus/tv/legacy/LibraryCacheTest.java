package com.example.piliplus.tv.legacy;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import static org.junit.Assert.*;

public class LibraryCacheTest {
    @Rule public TemporaryFolder folder = new TemporaryFolder();

    @Test public void trimOldCoversBeforeFeeds() throws Exception {
        File feed=folder.newFile("public-1.json");
        File old=folder.newFile("public-cover-0-1");
        File recent=folder.newFile("public-cover-2-2");
        File unknown=folder.newFile("update.part");
        long stamp=System.currentTimeMillis()-50000;
        for(File f:new File[]{feed,old,recent,unknown}) {
            try(FileOutputStream out=new FileOutputStream(f)) { out.write(new byte[110000]); }
            assertTrue(f.setLastModified(stamp));
            stamp+=5000;
        }
        assertEquals(0,LibraryCache.trim(folder.getRoot(),0));
        assertTrue(old.exists());
        assertEquals(0,LibraryCache.trim(folder.getRoot(),1));
        assertFalse(old.exists());
        assertTrue(feed.exists() && recent.exists() && unknown.exists());
    }

    @Test public void reportContainsOnlyCategoriesAndLastForty() {
        String[] entries=new String[44];
        java.util.Arrays.fill(entries,LocalLog.category(new IOException("private code")));
        entries[40]="discarded";
        String result=LocalLog.report("2.4.2",14,entries);
        assertTrue(result.contains("Android API 14"));
        assertFalse(result.contains("private") || result.contains("discarded"));
        assertTrue(LocalLog.report("2.4.2",14,new String[0]).contains("暂无错误记录"));
    }

    @Test public void onlyKnownCacheSlotsAreRemoved() throws Exception {
        File root = folder.getRoot();
        File cover = folder.newFile("public-cover-0-7");
        try (FileOutputStream out = new FileOutputStream(cover)) { out.write(new byte[128]); }
        File feed = folder.newFile("public-1.json");
        File download = folder.newFile("update.part");
        File other = folder.newFile("public-custom.json");
        File nested = folder.newFolder("public-3.json");
        assertEquals(128,LibraryCache.inspect(root,false).covers);
        assertEquals(0,LibraryCache.inspect(root,true).failed);
        assertFalse(feed.exists());
        assertFalse(cover.exists());
        assertTrue(download.exists() && other.exists() && nested.isDirectory());
    }

    @Test public void lateWritesDoNotRepopulateClearedFiles() throws Exception {
        File root = folder.getRoot();
        PublicCoverCache old = new PublicCoverCache(root,Shelf.RANK,0);
        LibraryCache.inspect(root,true);
        old.write("cover",240,new byte[]{1,2});
        assertEquals(0,LibraryCache.inspect(root,false).covers);
        new PublicCoverCache(root,Shelf.RANK,0).write("cover",240,new byte[]{1,2});
        assertTrue(LibraryCache.inspect(root,false).covers > 0);
    }

    @Test public void noRawExceptionTextAndBoundedLog() {
        String secret = "token=secret&keyword=test";
        assertEquals("HTTP 412",LocalLog.category(new Transport.Failure("HTTP 412 "+secret)));
        assertFalse(LocalLog.category(new IOException(secret)).contains("secret"));
        assertFalse(LocalLog.category(new RuntimeException(secret)).contains("keyword"));
        String[] rows = {};
        for (int i = 0; i < 100; i++) rows = LocalLog.prepend(""+i,rows).split("\n");
        assertEquals(40,rows.length);
        assertEquals("99",rows[0]);
        assertEquals("60",rows[39]);
    }
}
