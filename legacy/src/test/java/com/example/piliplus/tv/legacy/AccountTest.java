package com.example.piliplus.tv.legacy;

import okhttp3.Headers;
import okhttp3.HttpUrl;
import org.junit.Test;
import java.io.IOException;
import static org.junit.Assert.*;

public class AccountTest {
    @Test public void encryptedSessionRoundTrip() throws Exception {
        javax.crypto.KeyGenerator generator=javax.crypto.KeyGenerator.getInstance("AES");
        generator.init(256);
        javax.crypto.SecretKey key=generator.generateKey();
        long end=System.currentTimeMillis()+3600000;
        okhttp3.Cookie c=new okhttp3.Cookie.Builder().name("SESSDATA").value("example%2Ctoken")
                .domain("bilibili.com").secure().expiresAt(end).build();
        byte[] data=SessionVault.seal(key,c);
        assertEquals(c.value(),SessionVault.unseal(key,data,end-1).value());
        assertEquals(end,SessionVault.unseal(key,data,end-1).expiresAt());
        assertThrows(IOException.class,()->SessionVault.unseal(key,data,end));
        assertThrows(IOException.class,()->SessionVault.unseal(key,new byte[8],end-1));
        assertThrows(java.security.GeneralSecurityException.class,()->SessionVault.unseal(generator.generateKey(),data,end-1));
        data[16]^=1;
        assertThrows(java.security.GeneralSecurityException.class,()->SessionVault.unseal(key,data,end-1));
    }

    @Test public void transientCookiesStayInMemory() throws Exception {
        okhttp3.Cookie c=new okhttp3.Cookie.Builder().name("SESSDATA").value("example%2Ctoken")
                .domain("bilibili.com").secure().build();
        assertThrows(IOException.class,()->SessionVault.seal(null,c));
    }

    @Test public void scope() {
        assertTrue(Account.accepts(HttpUrl.get("https://api.bilibili.com/x/player/playurl?cid=1")));
        for(String url:new String[]{"http://api.bilibili.com/x/player/playurl",
            "https://api.bilibili.com:8443/x/player/playurl","https://api.bilibili.com/x/player/playurl/other",
            "https://api.bilibili.com/x/web-interface/popular","https://bsb.prts.cc/x/player/playurl",
            "https://cdn.bilivideo.com/x/player/playurl","https://api.bilibili.com.invalid/x/player/playurl"})
            assertFalse(Account.accepts(HttpUrl.get(url)));
    }

    @Test public void sessionOnly() throws Exception {
        HttpUrl source=HttpUrl.get("https://passport.bilibili.com/x/passport-login/web/qrcode/poll");
        String cookie="SESSDATA=example%2Ctoken; Path=/; Secure";
        Headers headers=Headers.of("Set-Cookie","other=ignored","Set-Cookie",cookie+"; Domain=.bilibili.com");
        assertEquals("SESSDATA=example%2Ctoken",Account.cookie(headers,source));
        assertThrows(IOException.class,()->Account.cookie(Headers.of("Set-Cookie",cookie),source));
        assertThrows(IOException.class,()->Account.cookie(Headers.of("Set-Cookie",cookie+
            "; Domain=.bilibili.com; Max-Age=0"),source));
    }

    @Test public void officialQrOnly() throws Exception {
        String link="https://account.bilibili.com/h5/account-h5/auth/scan-web?key=test";
        assertEquals(240,Account.qr(link,240).getWidth());
        assertThrows(IOException.class,()->Account.qr(link.replace("https","http"),240));
        assertThrows(IOException.class,()->Account.qr(link.replace("scan-web","redirect"),240));
        assertThrows(IOException.class,()->Account.qr(link.replace(".com/",".com.invalid/"),240));
    }
}
