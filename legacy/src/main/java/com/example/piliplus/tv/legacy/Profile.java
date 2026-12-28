package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.*;
import java.text.SimpleDateFormat;
import okhttp3.*;
import org.json.JSONObject;

final class Profile {
    static final String[] LABEL={"昵称","签名","性别","生日"};
    static final String[] SEX={"保密","男","女"};
    private static final String[] ENDPOINT={"uname","sign","sex","birthday"};
    private static final String[] FIELD={"uname","user_sign","sex","birthday"};
    final String[] values;

    Profile(JSONObject data,long uid) throws IOException {
        if(data==null || uid<=0 || !Long.toString(uid).equals(data.optString("mid")))
            throw new Transport.Failure("资料与登录账号不匹配");
        String sex=data.optString("sex","0");
        if(!sex.matches("[012]")) sex="0";
        values=new String[]{data.optString("name",""),data.optString("sign",""),sex,data.optString("birthday","")};
    }

    static String display(int index,String value) {
        return index==2?SEX[Integer.parseInt(value)]:value.isEmpty()?"未设置":value;
    }

    static String validate(int index,String raw) throws IOException {
        if(index<0 || index>=4 || raw==null) throw new IOException();
        String v=raw.trim();
        int length=v.codePointCount(0,v.length());
        if(index==0 && (length==0 || length>16)) throw new Transport.Failure("昵称需要 1 到 16 个字");
        if(index==1 && length>70) throw new Transport.Failure("签名最多 70 个字");
        if(index==2 && !v.matches("[012]")) throw new Transport.Failure("请选择性别");
        if(index==3) {
            SimpleDateFormat format=new SimpleDateFormat("yyyy-MM-dd",Locale.US);
            format.setLenient(false);
            Date date=format.parse(v,new java.text.ParsePosition(0));
            if(date==null || !v.equals(format.format(date)) || date.after(new Date()))
                throw new Transport.Failure("请填写有效生日，如 2000-01-01");
        }
        return v;
    }

    static Request request(Account.Login login,int index,String value) throws Exception {
        if(login==null || !login.writable() || login.uid<=0 || login.access.isEmpty())
            throw new Transport.Failure("请使用 TV 扫码登录");
        Map<String,String> p=new TreeMap<>();
        p.put("build","2001100"); p.put("channel","master"); p.put("mobi_app","android_hd");
        p.put("platform","android"); p.put("c_locale","zh_CN"); p.put("s_locale","zh_CN");
        p.put("statistics",new JSONObject().put("appId",5).put("platform",3).put("version","2.0.1").put("abtest","").toString());
        Request.Builder builder=new Request.Builder().header("User-Agent",TvLogin.UA).header("Cache-Control","no-store");
        if(index==-1) {
            HttpUrl.Builder url=HttpUrl.get("https://app.bilibili.com/x/v2/account/myinfo").newBuilder();
            for(Map.Entry<String,String> e:p.entrySet()) url.addQueryParameter(e.getKey(),e.getValue());
            if(!login.session.matches(url.build())) throw new IOException();
            return builder.url(url.build()).header("Cookie","SESSDATA="+login.session.value()).build();
        }
        String clean=validate(index,value);
        p.put("access_key",login.access);
        p.put(FIELD[index],clean);
        String body=TvLogin.signed(p,System.currentTimeMillis()/1000);
        return builder.url("https://api.bilibili.com/x/member/app/"+ENDPOINT[index]+"/update")
                .post(RequestBody.create(MediaType.parse("application/x-www-form-urlencoded"),body)).build();
    }

    static Profile execute(Transport net,Account.Login owner,int index,String value) throws Exception {
        if(owner!=Account.currentLogin()) throw new IOException();
        Call call=net.start(request(owner,index,value),15);
        try(Response res=call.execute()) {
            if(!res.isSuccessful() || res.body()==null) throw new IOException();
            JSONObject root=new JSONObject(new String(Transport.bounded(res.body().byteStream(),131072),"UTF-8"));
            if(owner!=Account.currentLogin()) throw new IOException();
            int code=root.getInt("code");
            if(code!=0) throw new Transport.Failure("资料请求未完成（"+code+"）");
            return index==-1?new Profile(root.optJSONObject("data"),owner.uid):null;
        } finally { net.finished(call); }
    }
}
