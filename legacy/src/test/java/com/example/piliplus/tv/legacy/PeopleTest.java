package com.example.piliplus.tv.legacy;

import okhttp3.*;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;
import java.util.*;
import java.io.IOException;

public class PeopleTest {
    private Account.Login login() throws Exception {
        String tail="; Path=/; Domain=.bilibili.com; Secure; Max-Age=3600";
        return Account.parseLogin(Headers.of("Set-Cookie","SESSDATA=fixtureonly"+tail,
                "Set-Cookie","bili_jct=1234567890abcdef1234567890abcdef"+tail,
                "Set-Cookie","DedeUserID=12345"+tail),HttpUrl.get("https://passport.bilibili.com/x/passport-login/web/qrcode/poll"));
    }

    private String field(Request req,String name) {
        FormBody form=(FormBody)req.body();
        for(int i=0;i<form.size();i++) if(form.name(i).equals(name)) return form.value(i);
        return null;
    }
    private JSONObject fixture() throws Exception {
        JSONObject entry=new JSONObject().put("mid",5012345678L).put("uname","示例");
        return new JSONObject().put("total",21).put("list",new JSONArray().put(entry).put(entry));
    }

    @Test public void pages() throws Exception {
        Account.Login who=login();
        Request fans=People.query(who,People.Kind.FANS,2,false);
        assertEquals("/x/relation/fans",fans.url().encodedPath());
        assertEquals("attention",fans.url().queryParameter("order_type"));
        assertEquals("12345",fans.url().queryParameter("vmid"));
        assertEquals("2",fans.url().queryParameter("pn"));
        assertEquals("50",People.query(who,People.Kind.BLOCKED,1,false).url().queryParameter("ps"));
        assertEquals("",People.query(who,People.Kind.FOLLOW,1,false).url().queryParameter("order_type"));
        People first=new People(People.Kind.FANS,1,false,fixture());
        assertTrue(first.more);
        assertEquals(1,first.users.size());
        assertFalse(new People(People.Kind.FANS,2,false,fixture()).more);
        assertFalse(new People(People.Kind.FANS,1,false,fixture().put("list",JSONObject.NULL)).more);
    }

    @Test public void distinctOperations() throws Exception {
        Account.Login who=login();
        for(People.Kind kind:People.Kind.values()) {
            People page=new People(kind,1,false,fixture());
            Request req=page.mutation(who,page.users.get(0));
            assertEquals("POST",req.method());
            assertEquals("/x/relation/modify",req.url().encodedPath());
            assertEquals("5012345678",field(req,"fid"));
            assertEquals(kind==People.Kind.FANS?"7":kind==People.Kind.FOLLOW?"2":"6",field(req,"act"));
            assertEquals(who.csrf,field(req,"csrf"));
            assertNull(req.url().queryParameter("csrf"));
        }
    }

    @Test public void changedMember() throws Exception {
        Account.Login who=login();
        People page=new People(People.Kind.FANS,1,false,fixture());
        assertThrows(IOException.class,()->page.mutation(who,new Catalog.Creator(5012345678L,"已更名")));
        assertThrows(IOException.class,()->page.mutation(who,new Catalog.Creator(123,"示例")));
        assertThrows(IOException.class,()->page.mutation(null,page.users.get(0)));
        assertThrows(IOException.class,()->People.query(who,People.Kind.FANS,0,false));
    }
}
