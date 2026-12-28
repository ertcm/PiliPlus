package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.Arrays;
import okhttp3.HttpUrl;
import org.junit.Test;
import static org.junit.Assert.*;

public class StreamRoutesTest {
    @Test public void preferWithoutLosingFallbacks() {
        HttpUrl a = HttpUrl.get("https://one.bilivideo.com/file");
        HttpUrl b = HttpUrl.get("https://two.bilivideo.com/file");
        HttpUrl c = HttpUrl.get("https://three.bilivideo.com/file");
        Catalog.Stream s = new Catalog.Stream(Arrays.asList(a,b,c),64,888);
        Catalog.Stream other = StreamRoutes.prefer(s,2);
        assertEquals(Arrays.asList(c,a,b),other.urls);
        assertEquals(a,s.urls.get(0));
        assertEquals(s.quality,other.quality);
        assertEquals(s.bytes,other.bytes);
        assertSame(s,StreamRoutes.prefer(s,3));
    }
    @Test public void distinguishShortStreamFromMultipartDuration() {
        assertTrue(StreamRoutes.shortened(4138,1000000,1000000));
        assertTrue(StreamRoutes.shortened(4138,4138000,1000000));
        assertFalse(StreamRoutes.shortened(4138,250000,250000));
        assertFalse(StreamRoutes.shortened(1000,1000000,1000000));
    }
    @Test public void usePartDurationAcrossMirrors() {
        HttpUrl a = HttpUrl.get("https://one.bilivideo.com/file");
        HttpUrl b = HttpUrl.get("https://two.bilivideo.com/file");
        Catalog.Stream full = new Catalog.Stream(Arrays.asList(a,b),64,888,999991,1000000);
        assertFalse(StreamRoutes.shortened(4138,StreamRoutes.prefer(full,1),1000000));
        Catalog.Stream clip = new Catalog.Stream(Arrays.asList(a,b),64,888,600000,4137795);
        assertTrue(StreamRoutes.shortened(600,StreamRoutes.prefer(clip,1),600000));
        assertTrue(StreamRoutes.shortened(600,clip,0));
        assertFalse(StreamRoutes.shortened(600,clip,4138000));
    }
    @Test public void missingDemuxDurationUsesActualFileLength() {
        Catalog.Stream clip=new Catalog.Stream(Arrays.asList(HttpUrl.get("https://one.bilivideo.com/v")),
                16,44014*1024,999991,4137795);
        assertEquals(999991,PlaybackActivity.playableDuration(4138000,clip,0));
        assertEquals(1000000,PlaybackActivity.playableDuration(4138000,clip,1000000));
        assertEquals(4138000,PlaybackActivity.playableDuration(4138000,null,-1));
    }

    @Test public void resumeClipWithoutStartingOver() {
        assertEquals(989991,PlaybackActivity.resumePosition(1000000,999991,true,false));
        assertEquals(0,PlaybackActivity.resumePosition(1000000,1000000,false,false));
        assertEquals(1000000,PlaybackActivity.resumePosition(1000000,4137795,false,false));
        assertEquals(999000,PlaybackActivity.resumePosition(999000,1000000,false,true));
    }
    @Test public void httpsEdgePortOnlyForMedia() throws Exception {
        assertEquals(4483,Transport.checked("https://node.edge.mountaintoys.cn:4483/video").port());
        for(String url:new String[]{"https://api.bilibili.com:4483/path",
                "https://node.edge.mountaintoys.cn:4484/path","https://bsb.prts.cc:4483/path",
                "https://node.edge.mountaintoys.cn.invalid:4483/video","https://node.mountaintoys.cn:4483/video",
                "https://user@node.edge.mountaintoys.cn:4483/video"})
            assertThrows(IOException.class,()->Transport.checked(url));
    }

    @Test public void distinguishDeniedMediaFromApi() {
        okhttp3.Response response=new okhttp3.Response.Builder().request(new okhttp3.Request.Builder()
                .url("https://example.bilivideo.com/file").build()).protocol(okhttp3.Protocol.HTTP_1_1)
                .code(403).message("Forbidden").build();
        Transport.Failure failure=assertThrows(Transport.Failure.class,()->MediaBridge.sizeOf(response,0));
        assertEquals("媒体读取 HTTP 403",LocalLog.category(failure));
        assertEquals("HTTP 403",LocalLog.category(Transport.httpFailure(403)));
    }

    @Test public void safeMediaRedirect() throws Exception {
        okhttp3.Request raw=Transport.request("https://a.bilivideo.com/video")
                .header("Range","bytes=123-").header("Cookie","ignored").header("Authorization","ignored").build();
        okhttp3.Request next=Transport.mediaRedirect(raw,"https://b.edge.mountaintoys.cn:4483/other");
        assertEquals("bytes=123-",next.header("Range"));
        assertNull(next.header("Cookie"));
        assertNull(next.header("Authorization"));
        assertEquals("/other",Transport.mediaRedirect(raw,"/other").url().encodedPath());
        for(String value:new String[]{null,"http://a.bilivideo.com/other","https://api.bilibili.com/x/",
                "https://untrusted.invalid/media","https://a.bilivideo.com/video","https://a.bilivideo.com:9999/other"})
            assertThrows(IOException.class,()->Transport.mediaRedirect(raw,value));
    }

    @Test public void scopedDeliveryNodes() throws Exception {
        okhttp3.Request origin=Transport.request("https://upos-sz-mirrorhw.bilivideo.com/video")
                .header("Cookie","private").header("Range","bytes=0-65535").build();
        for(String host:new String[]{"zz12.yirujs.com","zz13.yirujs.com"}) {
            String url="https://"+host+"/video";
            assertThrows(IOException.class,()->Transport.checked(url));
            okhttp3.Request target=Transport.mediaRedirect(origin,url);
            assertNull(origin.header("User-Agent"));
            assertNull(target.header("User-Agent"));
            assertEquals("https://www.bilibili.com/",target.header("Referer"));
            assertNull(target.header("Cookie"));
            assertEquals("bytes=0-65535",target.header("Range"));
            assertThrows(IOException.class,()->Transport.mediaRedirect(target,"https://next.bilivideo.com/file"));
            assertThrows(IOException.class,()->Transport.mediaRedirect(Transport.request("https://api.bilibili.com/x/").build(),url));
        }
        for(String url:new String[]{"https://zz12.yirujs.com:4483/v","https://zz12.yirujs.com.invalid/v",
                "https://zz11.yirujs.com/v","http://zz12.yirujs.com/v","https://x@zz13.yirujs.com/v"})
            assertThrows(IOException.class,()->Transport.mediaRedirect(origin,url));
    }

    @Test public void tryAlternativeAtMobileBoundary() {
        Catalog.Stream cap=new Catalog.Stream(Arrays.asList(HttpUrl.get("https://one.bilivideo.com/v")),64,888,999991,1000000);
        assertTrue(Catalog.needsAlternative(4138,cap));
        assertFalse(Catalog.needsAlternative(1000,cap));
        assertFalse(Catalog.needsAlternative(0,cap));
    }
    @Test public void onlyAcceptSingleSafeMp4() throws Exception {
        org.json.JSONObject reply=new org.json.JSONObject("{format:'mp4',durl:[{url:'https://one.bilivideo.com/v',length:4138000}]}");
        assertFalse(Catalog.needsAlternative(4138,Catalog.mp4(reply,64)));
        reply.put("format","flv");
        assertThrows(IOException.class,()->Catalog.mp4(reply,64));
        reply.put("format","mp4").getJSONArray("durl").put(new org.json.JSONObject());
        assertThrows(IOException.class,()->Catalog.mp4(reply,64));
    }
    @Test public void boundedSample() throws Exception {
        ByteArrayInputStream in = new ByteArrayInputStream(new byte[70000]);
        assertEquals(65536,StreamRoutes.sample(in,70000));
        assertEquals(4464,in.available());
        assertThrows(IOException.class,() -> StreamRoutes.sample(in,70000));
    }
    @Test public void bufferFitsHeap() {
        assertEquals(192,MediaReader.bufferKb(4,14,16L<<20));
        assertEquals(384,MediaReader.bufferKb(4,19,32L<<20));
        assertEquals(768,MediaReader.bufferKb(3,23,64L<<20));
        assertEquals(1024,MediaReader.bufferKb(0,30,128L<<20));
    }
}
