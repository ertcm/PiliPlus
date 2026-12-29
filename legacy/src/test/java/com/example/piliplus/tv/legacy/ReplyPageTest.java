package com.example.piliplus.tv.legacy;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class ReplyPageTest {
    @Test public void emotePagerSkipsDisabledButtonsAndHandlesShortFinalRow() {
        assertEquals(0,EmotePicker.pagerStep(16,24,0,10));
        assertEquals(1,EmotePicker.pagerStep(18,24,0,10));
        assertEquals(-1,EmotePicker.pagerStep(19,24,1,10));
        assertEquals(1,EmotePicker.pagerStep(23,24,1,10));
        assertEquals(-1,EmotePicker.pagerStep(10,11,9,10));
        assertEquals(0,EmotePicker.pagerStep(5,11,9,10));
        assertEquals(0,EmotePicker.pagerStep(4,5,0,1));
        assertEquals(0,EmotePicker.pagerStep(-1,0,0,1));
    }

    @Test public void confirmShowsRepliesBeforeOpeningAnEditor() throws Exception {
        ReplyPage.Post root=new ReplyPage.Post(new JSONObject().put("rcount",5),false);
        ReplyPage.Post post=new ReplyPage.Post(new JSONObject(),false);
        assertEquals(ReplyPage.Open.THREAD,root.open(null,false));
        assertEquals(ReplyPage.Open.FULL,root.open(root,false));
        assertEquals(ReplyPage.Open.REPLY,post.open(root,false));
        assertEquals(ReplyPage.Open.REPLY,post.open(null,false));
        assertEquals(ReplyPage.Open.FULL,post.open(root,true));
        root.images.add("https://i0.hdslb.com/test.jpg");
        assertEquals(ReplyPage.Open.PHOTO,root.open(null,true));
        assertEquals(ReplyPage.Open.THREAD,root.open(null,false));
    }

    @Test public void headerAndPaginationCannotSelectSomeoneElsesReply() throws Exception {
        ReplyPage page=new ReplyPage();
        ReplyPage.Post root=new ReplyPage.Post(new JSONObject(),false);
        ReplyPage.Post child=new ReplyPage.Post(new JSONObject(),false);
        page.posts.add(child);
        assertNull(page.postAt(root,-1));
        assertSame(root,page.postAt(root,0));
        assertSame(child,page.postAt(root,1));
        assertSame(child,page.postAt(null,0));
        assertNull(page.postAt(root,2));
        assertNull(page.postAt(null,1));
    }

    @Test public void iconCacheEvictsWithoutDisablingLaterEmotes() {
        ReplyMedia.Icons<Integer> cache=new ReplyMedia.Icons<>();
        for(int i=0;i<48;i++) cache.put("url"+i,i);
        assertEquals(Integer.valueOf(0),cache.get("url0"));
        cache.put("next",49);
        assertTrue(cache.containsKey("url0"));
        assertFalse(cache.containsKey("url1"));
        assertTrue(cache.containsKey("next"));
        for(int i=0;i<100;i++) cache.put("icon"+i,i);
        assertEquals(48,cache.size());
        assertEquals(Integer.valueOf(99),cache.get("icon99"));
    }

    @Test public void lateEmoteMatchesOnlyAnIntactToken() {
        assertTrue(EmotePicker.matches("新文字[笑]",3,6,"[笑]"));
        assertFalse(EmotePicker.matches("新文字[哭]",3,6,"[笑]"));
        assertFalse(EmotePicker.matches("新文字",-1,-1,"[笑]"));
        assertFalse(EmotePicker.matches("新文字",3,6,"[笑]"));
    }

    @Test public void invalidDateDoesNotWrap() throws Exception {
        assertEquals("",new ReplyPage.Post(new JSONObject().put("ctime",Long.MAX_VALUE),false).date);
        assertTrue(new ReplyPage.Post(new JSONObject().put("ctime",1700000000L),false).date.startsWith("2023"));
    }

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
