package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.Collections;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import static org.junit.Assert.*;

public class OfflineTest {
    @Rule public TemporaryFolder folder=new TemporaryFolder();
    private Video video(int page) {
        return new Video("BV1234567890",8,90+page,"投稿","作者","",0,80,page,"分集",0);
    }
    private Catalog.Stream stream(int ms) {
        return new Catalog.Stream(Collections.emptyList(),16,70000,ms,80000);
    }
    private Offline store(int page) throws Exception {
        return Offline.save(folder.getRoot(),video(page),stream(80000),(pos,data,offset,n)->n,
                bytes->assertTrue(bytes<=70000));
    }
    @Test public void marksStayWithTheirPartAndSurviveFailedWrite() throws Exception {
        Offline item=store(1);
        File dir=item.file.getParentFile();
        OfflineExtras.saveMarks(item,CommunityEndpoint.DEFAULT,Collections.singletonList(new SponsorBlock.Segment(1234,6789,0,"mute","abc")));
        assertTrue(new File(dir,"segments.json.tmp").mkdir());
        assertThrows(IOException.class,()->OfflineExtras.saveMarks(item,CommunityEndpoint.DEFAULT,Collections.emptyList()));
        SponsorBlock.Segment mark=OfflineExtras.marks(dir,item.video,CommunityEndpoint.DEFAULT).get(0);
        assertEquals(1234,mark.start);
        assertEquals(6789,mark.end);
        assertEquals("mute",mark.action);
        assertEquals("abc",mark.id);
        assertThrows(IOException.class,()->OfflineExtras.marks(dir,video(2),CommunityEndpoint.DEFAULT));
        OfflineExtras.saveMarks(item,CommunityEndpoint.DEFAULT,Collections.emptyList());
        assertTrue(OfflineExtras.marks(dir,item.video,CommunityEndpoint.DEFAULT).isEmpty());
        assertTrue(Offline.remove(dir));
    }

    @Test public void offlineSegmentsFollowTheirServerIncludingLegacyFiles() throws Exception {
        Offline item=store(1);
        File dir=item.file.getParentFile();
        CommunityEndpoint other=CommunityEndpoint.parse("https://example.org/media");
        OfflineExtras.saveMarks(item,other,Collections.singletonList(new SponsorBlock.Segment(1,900,0,"skip","id")));
        assertEquals(1,OfflineExtras.marks(dir,item.video,other).size());
        assertThrows(Transport.Failure.class,()->OfflineExtras.marks(dir,item.video,CommunityEndpoint.DEFAULT));
        try(FileWriter out=new FileWriter(new File(dir,OfflineExtras.MARKS))) {
            out.write(new org.json.JSONObject().put("key",item.video.key()).put("marks",new org.json.JSONArray()).toString());
        }
        assertTrue(OfflineExtras.marks(dir,item.video,CommunityEndpoint.DEFAULT).isEmpty());
        assertThrows(Transport.Failure.class,()->OfflineExtras.marks(dir,item.video,other));
    }

    @Test public void cachedAlbumOrdersBySubmissionThenPart() throws Exception {
        Offline first=store(1),second=store(2);
        Video other=new Video("BV1234567891",9,101,"前一集","作者","",0,80,1,"",0);
        Offline previous=Offline.save(folder.getRoot(),other,stream(80000),(p,b,o,n)->n,bytes->{});
        Catalog.Detail album=new Catalog.Detail(first.video,Collections.singletonList(first.video),
                java.util.Arrays.asList(other,first.video,second.video),"",1);
        album.albumId=77;
        album.albumTitle="测试合集";
        OfflineExtras.saveAlbum(first,album);
        OfflineExtras.saveAlbum(previous,album);
        java.util.List<Offline> cached=Offline.list(folder.getRoot());
        assertEquals(other.key(),cached.get(0).video.key());
        assertEquals(3,Offline.filter(cached,"测试合集").size());
        assertEquals(2,Offline.focus(cached,second.video.key(),0));
        assertEquals(0,Offline.focus(Offline.filter(cached,"前一集"),second.video.key(),2));
        assertEquals(1,Offline.focus(cached,null,1));
        assertEquals(2,Offline.filter(cached,"bv1234567890").size());
        assertEquals(1,Offline.filter(cached,"前一集").size());
        assertEquals(0,Offline.filter(cached,"未下载").size());
        java.util.List<Video> queue=OfflineExtras.queue(cached,second.video);
        assertEquals(3,queue.size());
        assertEquals(other.key(),queue.get(0).key());
        assertEquals(first.video.key(),queue.get(1).key());
        assertEquals(second.video.key(),queue.get(2).key());
        album.albumId=78;
        OfflineExtras.saveAlbum(previous,album);
        assertEquals(2,OfflineExtras.queue(Offline.list(folder.getRoot()),first.video).size());
    }

    @Test public void cacheJoinedTracksAndReadBack() throws Exception {
        DashMux mux=new DashMux(DashTest.track(false,2000),DashTest.track(true,2000));
        DashMux.Source a=DashTest.source(true),v=DashTest.source(false);
        Catalog.Stream stream=new Catalog.Stream(Collections.emptyList(),16,mux.length,4000,4000);
        Offline saved=Offline.save(folder.getRoot(),video(1),stream,
                (p,b,o,n)->mux.read(v,a,p,b,o,n),bytes->assertTrue(bytes<=mux.length));
        assertEquals(mux.length,saved.file.length());
        try(RandomAccessFile file=new RandomAccessFile(saved.file,"r")) {
            file.seek(mux.length-4);
            assertEquals(22,file.readInt());
        }
    }

    @Test public void mobileClipCannotBeSavedAsFullEpisode() {
        Video longPart=new Video("BV1234567890",8,99,"投稿","作者","",0,4138,1,"分集",0);
        Catalog.Stream clip=new Catalog.Stream(Collections.emptyList(),16,123456,999991,1000000);
        assertThrows(IOException.class,()->Offline.check(longPart,clip,Long.MAX_VALUE));
    }

    @Test public void selectedPartsAreIndependentAndRetainPageOrder() throws Exception {
        Offline first=store(1),second=store(2),third=store(3);
        OfflineBatch batch=new OfflineBatch(null,Offline.list(folder.getRoot()));
        batch.selection.toggle(2);
        batch.selection.toggle(0);
        assertEquals(140000,batch.bytes());
        assertEquals(91,batch.chosen().get(0).cid);
        assertEquals(93,batch.chosen().get(1).cid);
        OfflineBatch.Result result=OfflineBatch.execute(batch.chosen(),new Transport(),(v,i)->
                assertTrue(Offline.remove(Offline.folder(folder.getRoot(),v))));
        assertEquals(2,result.success);
        assertTrue(second.file.exists());
        assertFalse(first.file.exists());
        assertFalse(third.file.exists());
    }

    @Test public void stopAfterCurrentItemAndContinueAfterFailure() {
        OfflineBatch batch=new OfflineBatch(java.util.Arrays.asList(video(1),video(2),video(3)),null);
        batch.selection.all();
        Transport net=new Transport();
        OfflineBatch.Result result=OfflineBatch.execute(batch.chosen(),net,(v,i)->{
            if(i==0) throw new Transport.Failure("无可用视频");
            if(i==1) net.cancel();
            else fail();
        });
        assertEquals(1,result.success);
        assertEquals(1,result.failed);
        assertEquals("无可用视频",result.error);
        batch.selection.all();
        assertTrue(batch.chosen().isEmpty());
    }

    @Test public void orderedPartsAndDamagedFile() throws Exception {
        Offline second=store(2);
        Offline first=store(1);
        assertEquals(2,Offline.list(folder.getRoot()).size());
        assertEquals(91,Offline.list(folder.getRoot()).get(0).video.cid);
        try(RandomAccessFile f=new RandomAccessFile(first.file,"rw")) { f.setLength(100); }
        assertEquals(1,Offline.list(folder.getRoot()).size());
        assertTrue(Offline.remove(second.file.getParentFile()));
        assertTrue(Offline.list(folder.getRoot()).isEmpty());
        assertEquals(70000,store(1).file.length());
    }
    @Test public void cancelledStreamLeavesNoIncompleteEntry() throws Exception {
        assertThrows(IOException.class,()->Offline.save(folder.getRoot(),video(1),stream(80000),
                (pos,data,offset,n)->pos==0 ? n : -1, bytes->{}));
        assertEquals(0,folder.getRoot().list().length);
    }
    private static final class Download implements Offline.Source {
        final String tag;
        final boolean stop;
        long second=-1;
        Download(String tag,boolean stop) { this.tag=tag; this.stop=stop; }
        public String validator() { return tag; }
        public int read(long pos,byte[] buffer,int off,int count) throws IOException {
            if(pos>0) {
                second=pos;
                if(stop) throw new IOException("Interrupted");
            }
            int n=count;
            java.util.Arrays.fill(buffer,off,off+n,(byte)(pos==0 ? 7 : 9));
            return n;
        }
    }
    @Test public void interruptedAlbumKeepsOrderAcrossRestart() throws Exception {
        File root=folder.getRoot();
        Offline.Source reader=new Offline.Source() {
            public String validator() { return "\"etag\""; }
            public OfflineExtras.Album album() { return new OfflineExtras.Album(123,"合集",7); }
            public int read(long pos,byte[] data,int off,int count) throws IOException {
                if(pos>0) throw new IOException("interrupted");
                return count;
            }
        };
        assertThrows(IOException.class,()->Offline.save(root,video(1),stream(80000),reader,n->{}));
        Offline part=Offline.list(root).get(0);
        assertEquals(7,part.album.order);
        assertTrue(OfflineExtras.queue(Offline.list(root),video(1)).isEmpty());
        Offline done=Offline.save(root,video(1),stream(80000),new Download("\"new-tag\"",false),n->{});
        assertFalse(done.partial());
        assertEquals(123,done.album.id);
        assertEquals(7,done.album.order);
        assertEquals("合集",done.album.title);
    }

    @Test public void resumeOnlyMatchingMedia() throws Exception {
        File root=folder.getRoot();
        assertThrows(IOException.class,()->Offline.save(root,video(1),stream(80000),
                new Download("\"video-a\"",true),n->{}));
        Offline saved=Offline.list(root).get(0);
        assertTrue(saved.partial());
        assertEquals(65536,saved.bytes);
        assertEquals(70000,saved.total);
        OfflineBatch selection=new OfflineBatch(null,Offline.list(root));
        selection.selection.all();
        assertEquals(1,selection.chosen(true).size());
        assertTrue(selection.chosen(false).isEmpty());
        assertEquals(0,Offline.resume(saved.file.getParentFile(),stream(80000),"\"video-b\""));
        assertEquals(0,Offline.resume(saved.file.getParentFile(),stream(79999),"\"video-a\""));
        assertEquals(0,Offline.resume(saved.file.getParentFile(),
                new Catalog.Stream(Collections.emptyList(),64,70000,80000,80000),"\"video-a\""));
        java.util.List<Long> offsets=new java.util.ArrayList<>();
        Offline.Source next=new Offline.Source() {
            public String validator() { return "\"video-a\""; }
            public int read(long pos,byte[] data,int off,int n) {
                offsets.add(pos);
                java.util.Arrays.fill(data,off,off+n,(byte)9);
                if(pos==0) java.util.Arrays.fill(data,off,off+n,(byte)7);
                return n;
            }
        };
        Offline done=Offline.save(root,video(1),stream(80000),next,n->{});
        assertFalse(done.partial());
        assertEquals(Long.valueOf(65536),offsets.get(1));
        try(RandomAccessFile in=new RandomAccessFile(done.file,"r")) {
            assertEquals(7,in.read());
            in.seek(65536);
            assertEquals(9,in.read());
        }
        assertEquals(1,Offline.list(root).size());
    }
    @Test public void sameTagButDifferentContentsRestartsDownload() throws Exception {
        File root=folder.getRoot();
        assertThrows(IOException.class,()->Offline.save(root,video(1),stream(80000),
                new Download("\"video-a\"",true),n->{}));
        try(RandomAccessFile f=new RandomAccessFile(Offline.list(root).get(0).file,"rw")) {
            f.write(3);
        }
        Offline complete=Offline.save(root,video(1),stream(80000),new Download("\"video-a\"",false),n->{});
        try(FileInputStream f=new FileInputStream(complete.file)) { assertEquals(7,f.read()); }
    }
    @Test public void restartOnceIfResumeIsRejected() throws Exception {
        File root=folder.getRoot();
        assertThrows(IOException.class,()->Offline.save(root,video(1),stream(80000),
                new Download("\"video-a\"",true),n->{}));
        File media=Offline.list(root).get(0).file;
        try(RandomAccessFile out=new RandomAccessFile(media,"rw")) { out.setLength(68000); }
        java.util.List<Long> offsets=new java.util.ArrayList<>();
        Offline.Source source=new Offline.Source() {
            public String validator() { return "\"video-a\""; }
            public int read(long pos,byte[] data,int off,int n) throws IOException {
                offsets.add(pos);
                if(pos==68000) throw new Offline.Restart();
                java.util.Arrays.fill(data,off,off+n,(byte)7);
                return n;
            }
        };
        Offline done=Offline.save(root,video(1),stream(80000),source,n->{});
        assertEquals(java.util.Arrays.asList(0L,68000L,0L,65536L),offsets);
        assertEquals(70000,done.bytes);
        assertFalse(done.partial());
    }
    @Test public void unsuccessfulRestartKeepsPartialData() throws Exception {
        File root=folder.getRoot();
        assertThrows(IOException.class,()->Offline.save(root,video(1),stream(80000),
                new Download("\"video-a\"",true),n->{}));
        int[] calls={0};
        Offline.Source source=new Offline.Source() {
            public String validator() { return "\"video-a\""; }
            public int read(long pos,byte[] data,int off,int n) throws IOException {
                calls[0]++;
                if(calls[0]>1) throw new Offline.Restart();
                java.util.Arrays.fill(data,off,off+n,(byte)7);
                return n;
            }
        };
        assertThrows(Offline.Restart.class,()->Offline.save(root,video(1),stream(80000),source,n->{}));
        assertEquals(3,calls[0]);
        assertEquals(65536,Offline.list(root).get(0).bytes);
    }
    @Test public void weakValidatorIsNotResumable() throws Exception {
        File root=folder.getRoot();
        assertThrows(IOException.class,()->Offline.save(root,video(1),stream(80000),
                new Download("W/\"unstable\"",true),n->{}));
        assertEquals(0,root.list().length);
    }
    @Test public void reserveSpaceAndRejectPreview() throws Exception {
        assertThrows(IOException.class,()->Offline.check(video(1),stream(80000),1000000));
        assertThrows(IOException.class,()->Offline.check(video(1),stream(20000),100000000));
        Offline.check(video(1),stream(80000),100000000);
    }
}
