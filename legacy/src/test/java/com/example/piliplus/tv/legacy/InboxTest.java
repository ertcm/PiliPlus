package com.example.piliplus.tv.legacy;

import okhttp3.*;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;
import java.util.*;
import java.io.IOException;

public class InboxTest {
    private Account.Login login() throws Exception {
        String tail="; Path=/; Domain=.bilibili.com; Secure; Max-Age=3600";
        return Account.parseLogin(Headers.of("Set-Cookie","SESSDATA=fixtureonly"+tail,
                "Set-Cookie","bili_jct=1234567890abcdef1234567890abcdef"+tail,
                "Set-Cookie","DedeUserID=12345"+tail),HttpUrl.get("https://passport.bilibili.com/x/passport-login/web/qrcode/poll"));
    }
    @org.junit.Test public void conversations() throws Exception {
        org.json.JSONObject row=new org.json.JSONObject().put("talker_id",777).put("session_type",1)
            .put("session_ts","1234567890123456").put("unread_count",2)
            .put("last_msg",new org.json.JSONObject().put("msg_type",1).put("content",new org.json.JSONObject().put("content","测试").toString()));
        Inbox page=new Inbox(login(),0,0,new org.json.JSONObject().put("has_more",1)
            .put("session_list",new org.json.JSONArray().put(row).put(row)));
        assertEquals(1,page.items.size());
        assertEquals("测试",page.items.get(0).body);
        assertEquals(1234567890123456L,page.next);
    }

    @org.junit.Test public void participants() throws Exception {
        org.json.JSONArray messages=new org.json.JSONArray();
        for(long[] pair:new long[][]{{777,12345,90},{12345,777,89},{777,999,88},{999,12345,87},{777,12345,90}}) {
            messages.put(new org.json.JSONObject().put("sender_uid",pair[0]).put("receiver_id",pair[1])
                .put("msg_seqno",pair[2]).put("msg_type",2));
        }
        org.json.JSONObject data=new org.json.JSONObject().put("messages",messages).put("has_more",true);
        Inbox page=new Inbox(login(),777,0,data);
        assertEquals(2,page.items.size());
        assertEquals("[图片]",page.items.get(0).body);
        assertEquals(0,new Inbox(login(),777,87,data).next);
    }

    @org.junit.Test public void requests() throws Exception {
        Account.Login owner=login();
        assertThrows(IOException.class,()->Inbox.base(owner,"https://test.invalid"));
        assertThrows(IOException.class,()->Inbox.setting(owner,12345,false,1));
        assertThrows(IOException.class,()->Inbox.setting(owner,777,true,2));
        Request get=Inbox.setting(owner,777,false,-1);
        assertEquals("GET",get.method());
        assertNull(get.url().queryParameter("csrf"));
        Request post=Inbox.setting(owner,777,false,1);
        assertEquals("api.vc.bilibili.com",post.url().host());
        assertEquals("POST",post.method());
        assertNull(post.url().query());
        assertEquals("777",((okhttp3.FormBody)post.body()).value(6));
    }

    @org.junit.Test public void withdrawnAcrossPages() throws Exception {
        java.util.Set<String> hidden=new java.util.HashSet<>();
        org.json.JSONObject event=new org.json.JSONObject().put("msg_type",5).put("content","9988");
        new Inbox(login(),777,0,new org.json.JSONObject().put("messages",new org.json.JSONArray().put(event)),hidden);
        org.json.JSONObject row=new org.json.JSONObject().put("sender_uid",777).put("receiver_id",12345)
                .put("msg_type",2).put("msg_seqno",18).put("msg_key","9988")
                .put("content",new org.json.JSONObject().put("url","//i0.hdslb.com/p.jpg"));
        assertEquals("https://i0.hdslb.com/p.jpg",Inbox.photo(row));
        Inbox page=new Inbox(login(),777,20,new org.json.JSONObject().put("messages",new org.json.JSONArray().put(row)),hidden);
        assertEquals("[消息已撤回]",page.items.get(0).body);
        assertNull(page.items.get(0).photo);
        row.put("sys_cancel",true);
        assertNull(Inbox.photo(row));
        assertEquals("[消息已撤回]",Inbox.text(row));
    }

    @org.junit.Test public void unknownState() throws Exception {
        org.json.JSONObject row=new org.json.JSONObject().put("uid",777).put("setting",0);
        org.json.JSONObject data=new org.json.JSONObject().put("uid_settings",new org.json.JSONArray().put(row));
        assertThrows(IOException.class,()->Inbox.state(data,false,999));
        assertThrows(IOException.class,()->Inbox.state(data,true,777));
        assertEquals(0,Inbox.state(data,false,777));
    }
}
