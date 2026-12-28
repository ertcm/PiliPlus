package com.example.piliplus.tv.legacy;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class SpaceFeedTest {
    @Test public void forwardWithVideoAndRepeatedCursor() throws Exception {
        JSONObject archive=new JSONObject().put("title","作品").put("bvid","BV17B2jz5EYC");
        JSONObject original=new JSONObject().put("modules",new JSONObject()
                .put("module_author",new JSONObject().put("name","作者").put("mid",123))
                .put("module_dynamic",new JSONObject().put("major",new JSONObject().put("archive",archive))));
        JSONObject row=new JSONObject().put("id_str","12345678901234567890").put("orig",original);
        row.put("modules",new JSONObject().put("module_author",new JSONObject().put("mid",456)));
        JSONObject data=new JSONObject().put("items",new JSONArray().put(row).put(row))
                .put("has_more",true).put("offset","cursor");
        SpaceFeed feed=SpaceFeed.parse(data,"UP",false,"");
        assertEquals(1,feed.entries.size());
        assertEquals("cursor",feed.next);
        assertEquals(456,feed.entries.get(0).authorId);
        assertEquals("12345678901234567890",feed.entries.get(0).id);
        assertTrue(feed.entries.get(0).post.text.contains("转发自 作者"));
        assertEquals("BV17B2jz5EYC",feed.entries.get(0).video.bvid);
        assertEquals("",SpaceFeed.parse(data,"UP",false,"cursor").next);
    }
    @Test public void articlePreviewAndBody() throws Exception {
        JSONObject pic=new JSONObject().put("src","//i0.hdslb.com/demo.jpg");
        JSONObject item=new JSONObject().put("opus_id",10).put("content","摘要").put("cover",pic);
        SpaceFeed feed=SpaceFeed.parse(new JSONObject().put("items",new JSONArray().put(item)),"UP",true,"");
        assertEquals("摘要",feed.entries.get(0).post.text);
        assertEquals(1,feed.entries.get(0).post.images.size());
        JSONArray nodes=new JSONArray().put(new JSONObject().put("word",new JSONObject().put("words","正文")))
                .put(new JSONObject().put("rich",new JSONObject().put("text","@作者")));
        JSONArray paragraphs=new JSONArray().put(new JSONObject().put("text",new JSONObject().put("nodes",nodes)))
                .put(new JSONObject().put("pic",new JSONObject().put("pics",new JSONArray().put(pic))));
        JSONArray modules=new JSONArray().put(new JSONObject().put("module_content",new JSONObject().put("paragraphs",paragraphs)));
        ReplyPage.Post body=SpaceFeed.paragraphs(modules,"UP");
        assertEquals("正文@作者",body.text);
        assertEquals(1,body.images.size());
        modules.put(new JSONObject().put("module_blocked",new JSONObject()));
        assertThrows(Transport.Failure.class,()->SpaceFeed.paragraphs(modules,"UP"));
    }
}
