package com.example.piliplus.tv.legacy;

import okhttp3.*;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;
import java.util.*;
import java.io.IOException;

public class LiveMedalTest {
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
    @Test public void onlyMatchingMedal() throws Exception {
        JSONObject data=new JSONObject();
        assertEquals(0,LiveMedal.candidate(data,123));
        JSONObject found=new JSONObject().put("ruid",123).put("id",5012345678L);
        data.put("lookup_v2",found);
        assertEquals(5012345678L,LiveMedal.candidate(data,123));
        assertThrows(IOException.class,()->LiveMedal.candidate(data,234));
        data.put("curr_weared_v2",found);
        assertEquals(-1,LiveMedal.candidate(data,123));
        data.remove("curr_weared_v2");
        found.put("id",0);
        assertThrows(IOException.class,()->LiveMedal.candidate(data,123));
    }

    @Test public void accountConsent() throws Exception {
        Account.Login who=login();
        assertFalse(LiveMedal.enabled(null,12345));
        assertFalse(LiveMedal.enabled(who,0));
        assertFalse(LiveMedal.enabled(who,12346));
        assertTrue(LiveMedal.enabled(who,12345));
        assertThrows(IOException.class,()->LiveMedal.build(who,who.uid,456));
        assertThrows(IOException.class,()->LiveMedal.build(who,0,456));
    }

    @Test public void readAndWear() throws Exception {
        Account.Login who=login();
        Request read=LiveMedal.build(who,789,0);
        assertEquals("GET",read.method());
        assertEquals("https://api.live.bilibili.com/xlive/app-ucenter/v1/fansMedal/user_medal_info?uid=12345&up_uid=789",read.url().toString());
        assertFalse(read.header("Cookie").contains("bili_jct"));
        Request wear=LiveMedal.build(who,789,5012345678L);
        assertEquals("POST",wear.method());
        assertEquals("https://api.live.bilibili.com/xlive/app-ucenter/v1/fansMedal/wear",wear.url().toString());
        assertEquals("5012345678",field(wear,"medal_id"));
        assertEquals(who.csrf,field(wear,"csrf_token"));
        assertEquals(who.csrf,field(wear,"csrf"));
        assertEquals("0",field(wear,"room_id"));
    }
}
