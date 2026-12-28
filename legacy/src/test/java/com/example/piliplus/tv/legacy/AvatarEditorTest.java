package com.example.piliplus.tv.legacy;

import okhttp3.*;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;
import java.util.*;
import java.io.IOException;

public class AvatarEditorTest {
    private Account.Login login() throws Exception {
        String tail="; Path=/; Domain=.bilibili.com; Secure; Max-Age=3600";
        return Account.parseLogin(Headers.of("Set-Cookie","SESSDATA=fixtureonly"+tail,
                "Set-Cookie","bili_jct=1234567890abcdef1234567890abcdef"+tail,
                "Set-Cookie","DedeUserID=12345"+tail),HttpUrl.get("https://passport.bilibili.com/x/passport-login/web/qrcode/poll"));
    }
    @org.junit.Test public void scale() throws Exception {
        assertEquals(1,AvatarEditor.sample(300,400));
        assertEquals(4,AvatarEditor.sample(4096,2000));
        assertThrows(IOException.class,()->AvatarEditor.sample(-1,1));
        assertThrows(IOException.class,()->AvatarEditor.sample(20000,500));
    }
    @org.junit.Test public void post() throws Exception {
        Request req=AvatarEditor.request(login(),new byte[]{1,2});
        assertEquals("POST",req.method());
        assertEquals("api.bilibili.com",req.url().host());
        assertEquals("/x/member/web/face/update",req.url().encodedPath());
        assertEquals(login().csrf,req.url().queryParameter("csrf"));
        assertEquals(3,((okhttp3.MultipartBody)req.body()).size());
        assertThrows(IOException.class,()->AvatarEditor.request(null,new byte[]{1}));
        assertThrows(IOException.class,()->AvatarEditor.request(login(),new byte[0]));
    }
}
