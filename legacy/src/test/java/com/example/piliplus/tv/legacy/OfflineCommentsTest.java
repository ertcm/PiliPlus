package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.*;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import static org.junit.Assert.*;

public class OfflineCommentsTest {
    @Rule public TemporaryFolder folder=new TemporaryFolder();
    private List<Comments.Row> rows(String text) {
        return Arrays.asList(new Comments.Row(1234,0xffcc1111,1,text),
                new Comments.Row(7654,0xffffffff,5,"顶部"));
    }
    @Test public void localRowsPreserveTimingTextColorAndMode() throws Exception {
        File dir=folder.newFolder();
        assertTrue(OfflineComments.read(dir,13).isEmpty());
        OfflineComments.store(dir,13,rows("第一条🌟"),new Transport());
        List<Comments.Row> list=OfflineComments.read(dir,13);
        assertEquals(1234,list.get(0).start);
        assertEquals("第一条🌟",list.get(0).body);
        assertEquals(0xffcc1111,list.get(0).color);
        assertEquals(5,list.get(1).mode);
        assertThrows(IOException.class,()->OfflineComments.read(dir,14));
        OfflineComments.store(dir,13,rows("已更新"),new Transport());
        assertEquals("已更新",OfflineComments.read(dir,13).get(0).body);
        assertTrue(new File(dir,"comments.bin").renameTo(new File(dir,"comments.bin.bak")));
        assertEquals("已更新",OfflineComments.read(dir,13).get(0).body);
        assertTrue(Offline.remove(dir));
    }
    @Test public void cancelledOrEmptyUpdateKeepsExistingRows() throws Exception {
        File dir=folder.newFolder();
        Transport net=new Transport();
        OfflineComments.store(dir,2,rows("原始"),net);
        assertThrows(IOException.class,()->OfflineComments.store(dir,2,Collections.emptyList(),net));
        net.cancel();
        assertThrows(IOException.class,()->OfflineComments.store(dir,2,rows("中断"),net));
        assertEquals("原始",OfflineComments.read(dir,2).get(0).body);
        assertEquals(1,dir.list().length);
    }
    @Test public void detectTruncation() throws Exception {
        File dir=folder.newFolder();
        OfflineComments.store(dir,4,rows("缓存"),new Transport());
        try(RandomAccessFile f=new RandomAccessFile(new File(dir,"comments.bin"),"rw")){
            f.setLength(f.length()-1);
        }
        assertThrows(IOException.class,()->OfflineComments.read(dir,4));
    }
}
