package com.example.piliplus.tv.legacy;

import static org.junit.Assert.*;
import org.junit.Test;
import okhttp3.*;
import org.json.JSONObject;
import java.io.IOException;

public class ProfileTest {
    private Account.Login login(String token) {
        return new Account.Login(new Cookie.Builder().domain("bilibili.com").name("SESSDATA").value("fixture_only").build(),
                "00000000000000000000000000000000",12345,Long.MAX_VALUE,token);
    }

    @Test public void input() throws Exception {
        assertEquals("2000-02-29",Profile.validate(3,"2000-02-29"));
        for(String bad:new String[]{"2001-02-29","2000-2-2","2999-01-01","2020-12-13extra",""})
            assertThrows(IOException.class,()->Profile.validate(3,bad));
        assertThrows(IOException.class,()->Profile.validate(0,"   "));
        assertThrows(IOException.class,()->Profile.validate(0,"12345678901234567"));
        assertThrows(IOException.class,()->Profile.validate(2,"4"));
        assertEquals("",Profile.validate(1,"  "));
    }

    @Test public void accountScope() throws Exception {
        JSONObject data=new JSONObject().put("mid",12345).put("name","测试").put("sex",2);
        assertThrows(IOException.class,()->new Profile(data,9876));
        assertThrows(IOException.class,()->Profile.request(login(""),0,"测试"));
        Profile profile=new Profile(data,12345);
        assertEquals("女",Profile.display(2,profile.values[2]));
        Request req=Profile.request(login("fixture_token_1234"),-1,null);
        assertEquals("app.bilibili.com",req.url().host());
        assertFalse(req.url().toString().contains("fixture"));
    }

    @Test public void updateOnlyOneField() throws Exception {
        String[] words={"新昵称","中文 & !()*~","1","2000-02-29"};
        String[] keys={"uname","user_sign","sex","birthday"};
        for(int i=0;i<4;i++) {
            Request req=Profile.request(login("fixture_token_1234"),i,words[i]);
            assertEquals("POST",req.method());
            assertNull(req.url().query());
            assertEquals("api.bilibili.com",req.url().host());
            okio.Buffer out=new okio.Buffer();
            req.body().writeTo(out);
            String body=out.readUtf8();
            assertTrue(body.contains("access_key=fixture_token_1234"));
            assertTrue(body.contains("&sign="));
            for(int j=0;j<4;j++) assertEquals(i==j,body.contains("&"+keys[j]+"="));
            if(i==1) assertTrue(body.contains("%20%26%20!()*~"));
        }
    }
}
