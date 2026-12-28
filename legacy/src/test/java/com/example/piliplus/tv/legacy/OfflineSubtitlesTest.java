package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.*;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import static org.junit.Assert.*;

public class OfflineSubtitlesTest {
    @Rule public TemporaryFolder tmp=new TemporaryFolder();
    private final Transport net=new Transport();
    private final List<Subtitles.Track> tracks=Arrays.asList(new Subtitles.Track("中文","secret"),
            new Subtitles.Track("English","secret"),new Subtitles.Track("第三",""),new Subtitles.Track("第四",""));
    private byte[] data(Subtitles.Track track) throws IOException {
        return ("{body:[{from:1,to:2,content:'"+track.label+"'}]}").getBytes("UTF-8");
    }
    @Test public void separateTracksAndParts() throws Exception {
        File dir=tmp.newFolder();
        assertEquals(3,OfflineSubtitles.store(dir,11,tracks,net,this::data));
        assertEquals(Arrays.asList("中文","English","第三"),OfflineSubtitles.labels(dir,11));
        assertEquals("English",OfflineSubtitles.load(dir,11,1,"English").at(1100));
        assertThrows(IOException.class,()->OfflineSubtitles.labels(dir,12));
        assertThrows(IOException.class,()->OfflineSubtitles.load(dir,11,1,"中文"));
        assertTrue(Offline.remove(dir));
    }
    @Test public void interruptedRefreshPreservesAllTracks() throws Exception {
        File dir=tmp.newFolder();
        OfflineSubtitles.store(dir,11,tracks,net,this::data);
        assertEquals(0,OfflineSubtitles.store(dir,11,Collections.emptyList(),net,this::data));
        assertThrows(IOException.class,()->OfflineSubtitles.store(dir,11,tracks,net,t->{
            if(t==tracks.get(1)) throw new IOException();
            return data(t);
        }));
        assertThrows(IOException.class,()->OfflineSubtitles.store(dir,11,tracks,net,t->{
            net.cancel();
            return data(t);
        }));
        assertEquals(1,dir.list().length);
        assertEquals("中文",OfflineSubtitles.load(dir,11,0,"中文").at(1300));
    }
    @Test public void rejectTruncatedAndOversizeTracks() throws Exception {
        File dir=tmp.newFolder();
        assertThrows(IOException.class,()->OfflineSubtitles.store(dir,11,tracks,net,t->new byte[Subtitles.BYTES+1]));
        OfflineSubtitles.store(dir,11,tracks,net,this::data);
        try(RandomAccessFile f=new RandomAccessFile(new File(dir,OfflineSubtitles.NAME),"rw")) {
            f.setLength(f.length()-1);
        }
        assertThrows(IOException.class,()->OfflineSubtitles.labels(dir,11));
    }
}
