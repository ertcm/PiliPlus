package com.example.piliplus.tv.legacy;

import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;
import okhttp3.*;
import java.io.IOException;

public class ReviewsTest {
    private Account.Login login(long uid) {
        return new Account.Login(new okhttp3.Cookie.Builder().domain("bilibili.com").name("SESSDATA").value("fixture_only").build(),
            "00000000000000000000000000000000",uid,Long.MAX_VALUE);
    }
    private JSONObject row() throws Exception {
        return new JSONObject().put("review_id",123).put("score",10).put("content","短评")
            .put("author",new JSONObject().put("uname","作者").put("mid",777))
            .put("stat",new JSONObject().put("liked",1).put("likes",12));
    }
    @Test public void mediaAndPage() throws Exception {
        assertEquals(1234,new Bangumi(new JSONObject().put("media_id",1234),555).mediaId);
        JSONObject data=new JSONObject().put("list",new JSONArray().put(row()).put(row())).put("next","next").put("count",0);
        Reviews page=new Reviews(data,"");
        assertEquals(1,page.items.size());
        assertEquals(5,page.items.get(0).stars);
        assertEquals(-1,page.total);
        assertEquals("next",page.next);
        assertEquals("",new Reviews(data,"next").next);
        assertEquals(3,new Reviews(data.put("total",3),"").total);
    }

    @Test public void scoreAndScope() throws Exception {
        Reviews.Item item=new Reviews.Item(row());
        Request req=Reviews.build(login(777),555,item,Reviews.Action.EDIT,4," 改评 ");
        assertEquals("/pgc/review/short/modify",req.url().encodedPath());
        FormBody body=(FormBody)req.body();
        assertEquals("8",body.value(3));
        assertEquals("改评",body.value(4));
        assertThrows(IOException.class,()->Reviews.build(login(333),555,item,Reviews.Action.DELETE,0,""));
        assertThrows(IOException.class,()->Reviews.build(login(777),555,item,Reviews.Action.LIKE,0,""));
        assertThrows(IOException.class,()->Reviews.build(login(777),555,null,Reviews.Action.POST,6,"超限"));
        assertThrows(IOException.class,()->Reviews.build(login(777),555,null,Reviews.Action.POST,2," "));
        assertEquals("取消点赞",Reviews.Action.LIKE.label(item));
        assertEquals("发布短评",Reviews.Action.POST.label(null));
    }
}
