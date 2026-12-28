package com.example.piliplus.tv.legacy;

import org.junit.Test;
import static org.junit.Assert.*;
import java.io.IOException;
import org.json.*;
import okhttp3.*;
import javax.crypto.*;

public class TvLoginTest {
    private static final String KEY="0123456789abcdef0123456789abcdef";
    private static final String URL="https://passport.bilibili.com/x/passport-tv-login/h5/qrcode/auth?auth_code="+KEY;
    @Test public void endpoints() throws Exception {
        TvLogin.check(URL,KEY);
        assertThrows(IOException.class,()->TvLogin.check(URL,KEY+"x"));
        assertThrows(IOException.class,()->TvLogin.check(URL+"&auth_code="+KEY,KEY));
        assertThrows(IOException.class,()->TvLogin.check(URL.replace("https:","http:"),KEY));
        assertThrows(IOException.class,()->TvLogin.check(URL.replace(".com/",".com.invalid/"),KEY));
        Request generate=TvLogin.request(null);
        assertEquals("POST",generate.method());
        assertNull(generate.header("Cookie"));
        assertEquals("android_hd",generate.url().queryParameter("mobi_app"));
        assertEquals(KEY,TvLogin.request(KEY).url().queryParameter("auth_code"));
    }
    private JSONObject fixture() throws Exception {
        JSONArray list=new JSONArray();
        for(String[] pair:new String[][]{{"SESSDATA","fixtureonly"},{"DedeUserID","123"},{"bili_jct",KEY}})
            list.put(new JSONObject().put("name",pair[0]).put("value",pair[1]));
        return new JSONObject().put("cookie_info",new JSONObject().put("cookies",list))
            .put("token_info",new JSONObject().put("mid",123).put("expires_in",3600).put("access_token",KEY));
    }
    @Test public void rejectMismatchAndExpiry() throws Exception {
        JSONObject data=fixture();
        data.getJSONObject("token_info").put("mid",999);
        assertThrows(IOException.class,()->TvLogin.parse(data,System.currentTimeMillis()));
        data.getJSONObject("token_info").put("mid",123).put("expires_in",0);
        assertThrows(IOException.class,()->TvLogin.parse(data,System.currentTimeMillis()));
    }
    @Test public void remember() throws Exception {
        long now=System.currentTimeMillis();
        Account.Login login=TvLogin.parse(fixture(),now);
        assertTrue(login.writable());
        assertEquals(now+3600000,login.session.expiresAt());
        SecretKey key=KeyGenerator.getInstance("AES").generateKey();
        Account.Login copy=SessionVault.unpack(key,SessionVault.pack(key,login),now);
        assertEquals(KEY,copy.access);
        assertEquals(123L,copy.uid);
        assertEquals(KEY,copy.csrf);
    }
}
