package com.example.piliplus.tv.legacy;

import java.io.*;
import org.junit.Test;
import org.json.*;
import static org.junit.Assert.*;

public class LivePhotoTest {
    @Test public void separateSources() throws Exception {
        ReplyPage.Post post=SpaceFeed.body("作者",0,0,"");
        JSONObject pic=new JSONObject().put("url","https://i0.hdslb.com/a.jpg")
                .put("live_url","//i0.hdslb.com/a.mp4?token=abc");
        SpaceFeed.pictures(post,new JSONArray().put(pic).put(pic).put(new JSONObject().put("live_url","https://bad.invalid/a")));
        assertEquals(1,post.images.size());
        assertEquals(1,post.livePhotos.size());
        assertEquals("https://i0.hdslb.com/a.mp4?token=abc",post.livePhotos.get(0));
    }

    @Test public void restrict() {
        assertNull(LivePhoto.source("https://api.bilibili.com/foo"));
        assertNull(LivePhoto.source("file:///sdcard/video.mp4"));
        assertNull(LivePhoto.source("https://i0.hdslb.com.evil.invalid/a"));
        assertNull(LivePhoto.source("https://name@i0.hdslb.com/a"));
        assertEquals("https://v.bilivideo.com/a",LivePhoto.source("http://v.bilivideo.com/a"));
    }

    @Test public void limit() throws Exception {
        byte[] clip="0000ftypisom123".getBytes("UTF-8");
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        LivePhoto.copy(new ByteArrayInputStream(clip),out,clip.length);
        assertArrayEquals(clip,out.toByteArray());
        assertThrows(IOException.class,()->LivePhoto.copy(new ByteArrayInputStream(clip),out,clip.length-1));
        clip[4]=0;
        assertThrows(IOException.class,()->LivePhoto.copy(new ByteArrayInputStream(clip),out,100));
    }
}
