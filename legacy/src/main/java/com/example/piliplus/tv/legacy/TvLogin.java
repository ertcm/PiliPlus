package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.net.URLEncoder;
import java.security.MessageDigest;
import java.util.*;
import okhttp3.*;
import org.json.*;

/** Same Android HD client parameters as lib/common/constants.dart and lib/http/login.dart. */
final class TvLogin {
    private static final String ROOT="https://passport.bilibili.com/x/passport-tv-login/qrcode/";
    static final String UA="Mozilla/5.0 BiliDroid/2.0.1 (bbcallen@gmail.com) os/android model/android_hd mobi_app/android_hd build/2001100 channel/master innerVer/2001100 osVer/15 network/2";

    static String signed(Map<String,String> params,long seconds) throws Exception {
        Map<String,String> fields=new TreeMap<>(params);
        fields.put("appkey","dfca71928277209b");
        fields.put("ts",Long.toString(seconds));
        StringBuilder query=new StringBuilder();
        for(Map.Entry<String,String> entry:fields.entrySet()) {
            if(query.length()>0) query.append('&');
            query.append(entry.getKey()).append('=').append(URLEncoder.encode(entry.getValue(),"UTF-8")
                .replace("+","%20").replace("%7E","~").replace("%21","!").replace("%27","'")
                .replace("%28","(").replace("%29",")"));
        }
        byte[] digest=MessageDigest.getInstance("MD5").digest((query.toString()+"b5475a8825547a4fc26c7d518eaaa02e").getBytes("UTF-8"));
        query.append("&sign=");
        for(byte b:digest) query.append(Integer.toHexString(256+(b&255)).substring(1));
        return query.toString();
    }

    static Request request(String code) throws Exception {
        Map<String,String> params=new TreeMap<>();
        params.put("local_id","0");
        if(code==null) {
            params.put("platform","android");
            params.put("mobi_app","android_hd");
        } else params.put("auth_code",code);
        return new Request.Builder().url(ROOT+(code==null?"auth_code":"poll")+"?"+
                signed(params,System.currentTimeMillis()/1000)).header("User-Agent",UA)
                .header("Cache-Control","no-store").post(new FormBody.Builder().build()).build();
    }

    static void check(String link,String key) throws IOException {
        HttpUrl url=HttpUrl.parse(link);
        if(url==null || !url.isHttps() || url.port()!=443 || !url.host().equals("passport.bilibili.com")
                || !url.encodedPath().equals("/x/passport-tv-login/h5/qrcode/auth") || !url.username().isEmpty()
                || !url.password().isEmpty() || url.fragment()!=null || link.length()>1024
                || !key.matches("[0-9a-zA-Z_-]{16,128}") || url.queryParameterValues("auth_code").size()!=1
                || !key.equals(url.queryParameter("auth_code"))) throw new IOException();
    }

    static Account.Login parse(JSONObject data,long now) throws Exception {
        JSONObject token=data.optJSONObject("token_info");
        if(token==null) token=data;
        long uid=token.getLong("mid");
        String access=token.getString("access_token");
        long lifetime=token.getLong("expires_in");
        if(uid<=0 || !access.matches("[a-zA-Z0-9_-]{16,256}") || lifetime<=0 || lifetime>366L*86400)
            throw new IOException();
        long expiry=now+lifetime*1000;
        JSONArray rows=data.getJSONObject("cookie_info").getJSONArray("cookies");
        String session=null,csrf=null;
        boolean matched=false;
        for(int i=0;i<rows.length();i++) {
            JSONObject row=rows.getJSONObject(i);
            String name=row.optString("name");
            if(!name.equals("SESSDATA") && !name.equals("bili_jct") && !name.equals("DedeUserID")) continue;
            String value=row.getString("value");
            if(name.equals("DedeUserID")) {
                if(!value.equals(Long.toString(uid))) throw new IOException();
                matched=true;
            } else if(name.equals("SESSDATA")) {
                if(session!=null || !Account.validValue(value)) throw new IOException();
                session=value;
            } else {
                if(csrf!=null || !value.matches("[a-fA-F0-9]{32}")) throw new IOException();
                csrf=value;
            }
            long end=row.optLong("expires",0);
            if(end>0 && end<expiry/1000) expiry=end*1000;
        }
        if(!matched || session==null || csrf==null || expiry<=now) throw new IOException();
        Cookie cookie=new Cookie.Builder().domain("bilibili.com").path("/").secure().httpOnly()
                .name("SESSDATA").value(session).expiresAt(expiry).build();
        return new Account.Login(cookie,csrf,uid,expiry,access);
    }
}
