package com.example.piliplus.tv.legacy;

import okhttp3.*;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;
import java.util.*;
import java.io.IOException;

public class FollowGroupsTest {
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
    private JSONArray groups() throws Exception {
        JSONArray rows=new JSONArray();
        for(int id:new int[]{0,-10,12,34}) rows.put(new JSONObject().put("tagid",id).put("name","组"+id).put("count",2));
        return rows;
    }
    private JSONObject relation(int id) throws Exception {
        return new JSONObject().put("attribute",2).put("tag",new JSONArray().put(id));
    }

    @Test public void assignment() throws Exception {
        Account.Login who=login();
        FollowGroups data=new FollowGroups(who,23456,groups(),relation(-10));
        Set<Integer> ids=new HashSet<>(Arrays.asList(34,-10,12));
        Request req=data.mutation(FollowGroups.Action.ASSIGN,0,"",ids);
        assertEquals("/x/relation/tags/addUsers",req.url().encodedPath());
        assertEquals("23456",field(req,"fids"));
        assertEquals("-10,12,34",field(req,"tagids"));
        assertEquals(who.csrf,field(req,"csrf"));
        assertNull(req.url().queryParameter("csrf"));
        ids.clear();
        assertEquals("0",field(data.mutation(FollowGroups.Action.ASSIGN,0,"",ids),"tagids"));
        ids.add(45);
        assertThrows(IOException.class,()->data.mutation(FollowGroups.Action.ASSIGN,0,"",ids));
        assertThrows(IOException.class,()->data.mutation(FollowGroups.Action.ASSIGN,0,"",data.original));
    }

    @Test public void stale() throws Exception {
        Account.Login who=login();
        FollowGroups data=new FollowGroups(who,23456,groups(),relation(12));
        assertTrue(data.unchanged(new FollowGroups(who,23456,groups(),relation(12))));
        assertFalse(data.unchanged(new FollowGroups(who,23456,groups(),relation(34))));
        JSONArray renamed=groups();
        renamed.getJSONObject(2).put("name","新名称");
        assertFalse(data.unchanged(new FollowGroups(who,23456,renamed,relation(12))));
        assertThrows(IOException.class,()->new FollowGroups(who,23456,groups(),relation(456)));
        assertThrows(IOException.class,()->new FollowGroups(who,23456,groups(),relation(12).put("attribute",0)));
    }

    @Test public void keepPendingSelectionAfterCreate() throws Exception {
        Account.Login who=login();
        FollowGroups before=new FollowGroups(who,23456,groups(),relation(12));
        Set<Integer> pending=Collections.singleton(34);
        JSONArray extra=groups().put(new JSONObject().put("tagid",45).put("name","新建"));
        assertTrue(before.canRestore(new FollowGroups(who,23456,extra,relation(12)),pending));
        assertFalse(before.canRestore(new FollowGroups(who,23456,extra,relation(34)),pending));
        extra.getJSONObject(3).put("name","改名");
        assertFalse(before.canRestore(new FollowGroups(who,23456,extra,relation(12)),pending));
        assertFalse(before.canRestore(new FollowGroups(login(),23456,groups(),relation(12)),pending));
    }

    @Test public void management() throws Exception {
        FollowGroups data=new FollowGroups(login(),0,groups(),null);
        Set<Integer> empty=Collections.emptySet();
        assertEquals("新组",field(data.mutation(FollowGroups.Action.CREATE,0," 新组 ",empty),"tag"));
        assertEquals("改名",field(data.mutation(FollowGroups.Action.RENAME,12,"改名",empty),"name"));
        assertEquals("34",field(data.mutation(FollowGroups.Action.DELETE,34,"",empty),"tagid"));
        assertThrows(IOException.class,()->data.mutation(FollowGroups.Action.DELETE,0,"",empty));
        assertThrows(IOException.class,()->data.mutation(FollowGroups.Action.RENAME,-10,"改名",empty));
        assertThrows(IOException.class,()->data.mutation(FollowGroups.Action.CREATE,0,"组12",empty));
    }
}
