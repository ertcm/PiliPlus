package com.example.piliplus.tv.legacy;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class ReplyPageTest {
    @Test public void panWithinImage() {
        assertEquals(0,ReplyMedia.Gallery.clamp(50,-40),0);
        assertEquals(300,ReplyMedia.Gallery.clamp(Float.MAX_VALUE,600),0);
        assertEquals(-300,ReplyMedia.Gallery.clamp(-500,600),0);
    }

    @Test public void mediaHostsAndEmotes() throws Exception {
        JSONObject icon=new JSONObject().put("url","//i0.hdslb.com/test.png");
        JSONObject body=new JSONObject().put("message","你好[笑]").put("emote",
                new JSONObject().put("[笑]",icon).put("[其他]",icon))
                .put("pictures",new JSONArray().put(new JSONObject().put("img_src","https://api.bilibili.com/private"))
                .put(new JSONObject().put("img_src","http://i1.hdslb.com/test.jpg?x=y")));
        ReplyPage.Post p=new ReplyPage.Post(new JSONObject().put("content",body),false);
        assertEquals(1,p.emoji.size());
        assertEquals("https://i0.hdslb.com/test.png",p.emoji.get("[笑]"));
        assertEquals(1,p.images.size());
        assertEquals("https://i1.hdslb.com/test.jpg",p.images.get(0));
        assertEquals(8,ReplyMedia.sample(6000,2000,800));
        assertEquals(1,ReplyMedia.sample(80,80,80));
    }

    @Test public void uniquePinnedAndFullText() throws Exception {
        String text=new String(new char[500]).replace((char)0,'x');
        JSONObject row=new JSONObject().put("rpid",777777777777L).put("rcount",4)
                .put("content",new JSONObject().put("message",text));
        JSONObject d=new JSONObject().put("top",new JSONObject().put("upper",row))
                .put("replies",new JSONArray().put(row).put(JSONObject.NULL).put(new JSONObject()));
        ReplyPage p=ReplyPage.parse(d,1,true,"");
        assertEquals(1,p.posts.size());
        assertEquals(text,p.posts.get(0).text);
        assertTrue(p.posts.get(0).label().contains("置顶"));
        assertEquals(4,p.posts.get(0).count);
        assertFalse(p.more);
    }
    @Test public void guestCursorAndNumberedPages() throws Exception {
        JSONObject cursor=new JSONObject().put("pagination_reply",new JSONObject().put("next_offset","abc"));
        JSONObject d=new JSONObject().put("cursor",cursor)
                .put("page",new JSONObject().put("size",20).put("count",21))
                .put("replies",new JSONArray().put(new JSONObject().put("rpid",1)));
        assertTrue(ReplyPage.parse(d,1,true,"").more);
        assertFalse(ReplyPage.parse(d,2,true,"abc").more);
        cursor.put("is_end",true);
        assertFalse(ReplyPage.parse(d,1,true,"").more);
        assertTrue(ReplyPage.parse(d,1,false,"").more);
        assertFalse(ReplyPage.parse(d,2,false,"").more);
    }
}
