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

    @Test public void remoteFocusSurvivesReorderOrRemoval() {
        Inbox.Item a=new Inbox.Item(777,"","");
        Inbox.Item b=new Inbox.Item(888,"","");
        Inbox.Focus focus=Inbox.Focus.row(b,1);
        assertEquals(0,focus.position(Arrays.asList(b,a),true));
        assertEquals(0,focus.position(Collections.singletonList(a),true));
        assertEquals(0,focus.position(Collections.emptyList(),false));
        assertEquals(2,Inbox.Focus.MORE.position(Arrays.asList(a,b),true));
        assertEquals(1,Inbox.Focus.MORE.position(Arrays.asList(a,b),false));
        assertEquals(0,Inbox.Focus.MORE.position(Collections.emptyList(),false));
        assertEquals(3,Inbox.Focus.REFRESH.position(Arrays.asList(a,b),true));
        assertEquals(2,Inbox.Focus.REFRESH.position(Arrays.asList(a,b),false));
    }

    @Test public void remoteFocusDistinguishesMessagesFromSamePerson() throws Exception {
        JSONArray messages=new JSONArray();
        for(long pos:new long[]{20,19,18}) messages.put(new JSONObject().put("sender_uid",777)
                .put("receiver_id",12345).put("msg_seqno",pos).put("msg_type",1));
        JSONObject data=new JSONObject().put("messages",messages);
        Inbox page=new Inbox(login(),777,0,data);
        Inbox.Focus focus=Inbox.Focus.row(page.items.get(2),2);
        assertEquals(1,focus.position(new Inbox(login(),777,20,data).items,false));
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

    @org.junit.Test public void sessionActions() throws Exception {
        org.json.JSONObject row=new org.json.JSONObject().put("talker_id",777).put("session_type",1)
            .put("unread_count",2).put("max_seqno","1234567890123456");
        org.json.JSONObject data=new org.json.JSONObject().put("session_list",new org.json.JSONArray().put(row));
        Inbox page=new Inbox(login(),0,0,data);
        Inbox.Item item=page.items.get(0);
        assertEquals("0",page.fields(item,Inbox.Action.PIN).get("op_type"));
        assertEquals("1234567890123456",page.fields(item,Inbox.Action.READ).get("ack_seqno"));
        assertEquals("777",page.fields(item,Inbox.Action.REMOVE).get("talker_id"));
        assertFalse(page.fields(item,Inbox.Action.REMOVE).containsKey("op_type"));
        assertThrows(IOException.class,()->page.fields(item,Inbox.Action.UNPIN));
        row.put("top_ts","1234567890123456").put("unread_count",0);
        Inbox pinned=new Inbox(login(),0,0,data);
        assertEquals("1",pinned.fields(pinned.items.get(0),Inbox.Action.UNPIN).get("op_type"));
        assertFalse(pinned.actions(pinned.items.get(0)).contains(Inbox.Action.READ));
        assertThrows(IOException.class,()->pinned.fields(item,Inbox.Action.REMOVE));
    }

    @org.junit.Test public void recallOnlyMine() throws Exception {
        org.json.JSONArray rows=new org.json.JSONArray();
        for(int i=0;i<4;i++) rows.put(new org.json.JSONObject().put("msg_seqno",20-i)
            .put("msg_key",i==3?"invalid":"9223372036854775810").put("msg_status",i==2?1:0)
            .put("sender_uid",i==1?777:12345).put("receiver_id",i==1?12345:777).put("msg_type",1));
        Inbox page=new Inbox(login(),777,0,new org.json.JSONObject().put("messages",rows));
        java.util.Map<String,String> values=page.fields(page.items.get(0),Inbox.Action.RECALL);
        assertEquals("9223372036854775810",values.get("msg[content]"));
        assertEquals("5",values.get("msg[msg_type]"));
        assertEquals("777",values.get("msg[receiver_id]"));
        assertEquals("12345",values.get("msg[sender_uid]"));
        for(int i=1;i<4;i++) assertTrue(page.actions(page.items.get(i)).isEmpty());
        assertThrows(IOException.class,()->page.fields(page.items.get(0),Inbox.Action.REMOVE));
    }

    @org.junit.Test public void redactLastOnly() {
        Inbox.Item item=new Inbox.Item(777,"对方","摘要");
        item.lastKey="101";
        Inbox.redact(item,java.util.Collections.singleton("100"));
        assertEquals("摘要",item.body);
        Inbox.redact(item,java.util.Collections.singleton("101"));
        assertEquals("[消息已撤回]",item.body);
    }

    @org.junit.Test public void signedMutation() throws Exception {
        Catalog catalog=new Catalog();
        java.lang.reflect.Field key=Catalog.class.getDeclaredField("requestKey");
        key.setAccessible(true);
        key.set(catalog,"abcdefghijklmnopqrstuvwxyz123456");
        org.json.JSONObject row=new org.json.JSONObject().put("talker_id",777).put("session_type",1);
        Inbox page=new Inbox(login(),0,0,new org.json.JSONObject().put("session_list",new org.json.JSONArray().put(row)));
        Request req=page.mutation(catalog,page.items.get(0),Inbox.Action.REMOVE);
        assertEquals("POST",req.method());
        assertEquals("/session_svr/v1/session_svr/remove_session",req.url().encodedPath());
        assertNull(req.url().query());
        okio.Buffer buffer=new okio.Buffer();
        req.body().writeTo(buffer);
        String form=buffer.readUtf8();
        assertTrue(form.contains("talker_id=777"));
        assertTrue(form.contains("w_rid="));
        assertTrue(form.contains("csrf="+page.owner.csrf));
    }

    @org.junit.Test public void draftLimits() throws Exception {
        assertThrows(IOException.class,()->Inbox.validateText(" \n "));
        StringBuilder text=new StringBuilder();
        for(int i=0;i<500;i++) text.appendCodePoint(0x1f601);
        assertEquals(text.toString(),Inbox.validateText(text.toString()));
        assertThrows(IOException.class,()->Inbox.validateText(text+"字"));
        assertThrows(IOException.class,()->Inbox.send(null,login(),12345,"消息"));
        assertThrows(IOException.class,()->Inbox.send(null,null,777,"消息"));
    }

    @org.junit.Test public void sendText() throws Exception {
        Catalog catalog=new Catalog();
        java.lang.reflect.Field key=Catalog.class.getDeclaredField("requestKey");
        key.setAccessible(true);
        key.set(catalog,"abcdefghijklmnopqrstuvwxyz123456");
        String draft="中文 😁\n\"test\" & #!?%";
        Request req=Inbox.send(catalog,login(),777,draft);
        assertEquals("POST",req.method());
        assertEquals("/web_im/v1/web_im/send_msg",req.url().encodedPath());
        assertEquals("777",req.url().queryParameter("w_receiver_id"));
        assertEquals("12345",req.url().queryParameter("w_sender_uid"));
        assertFalse(req.url().toString().contains("test"));
        assertNull(req.url().queryParameter("csrf"));
        okhttp3.FormBody body=(okhttp3.FormBody)req.body();
        java.util.Map<String,String> fields=new java.util.HashMap<>();
        for(int i=0;i<body.size();i++) fields.put(body.name(i),body.value(i));
        assertEquals(req.url().queryParameter("w_dev_id"),fields.get("msg[dev_id]"));
        assertEquals("1",fields.get("msg[msg_type]"));
        assertEquals("777",fields.get("msg[receiver_id]"));
        assertEquals(draft,new org.json.JSONObject(fields.get("msg[content]")).getString("content"));
    }
}
