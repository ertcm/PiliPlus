package com.example.piliplus.tv.legacy;

import java.io.IOException;
import okhttp3.*;
import org.json.JSONObject;

enum Relation {
    NONE("未关注"), FOLLOWING("已关注"), MUTUAL("互相关注"), BLOCKED("已拉黑"), PRIVATE("悄悄关注");
    final String label;
    Relation(String label) { this.label=label; }

    static Relation parse(JSONObject data) throws IOException {
        if(data==null) throw new Transport.Failure("未获取到关注状态");
        switch(data.optInt("attribute",-1)) {
            case 0: return NONE;
            case 1: return PRIVATE;
            case 2: return FOLLOWING;
            case 4: return MUTUAL;
            case 128: return BLOCKED;
            default: throw new Transport.Failure("无法识别当前关注状态");
        }
    }

    static Request build(Account.Login login,long mid,Relation before) throws IOException {
        if(login==null || login.uid<=0 || mid<=0 || mid==login.uid)
            throw new Transport.Failure("请检查账号与 UP 主信息");
        String endpoint="https://api.bilibili.com/x/relation";
        String space="https://space.bilibili.com/"+mid;
        String cookie="SESSDATA="+login.session.value();
        if(before==null) return Transport.request(endpoint+"?fid="+mid)
                .header("Referer",space+"/").header("Cookie",cookie).build();
        if(before==BLOCKED || before==PRIVATE) throw new Transport.Failure("请在哔哩哔哩管理当前特殊关注状态");
        if(!login.writable()) throw new Transport.Failure("请重新扫码登录后再操作");
        FormBody body=new FormBody.Builder().add("fid",Long.toString(mid))
                .add("act",before==NONE?"1":"2").add("re_src","11")
                .add("gaia_source","web_main").add("spmid","333.1387").add("csrf",login.csrf).build();
        return Transport.request(endpoint+"/modify").header("Referer",space+"/dynamic")
                .header("Origin","https://space.bilibili.com")
                .header("Cookie",cookie+"; bili_jct="+login.csrf).post(body).build();
    }

    static Relation submit(Transport net,Account.Login login,long mid,Relation before) throws Exception {
        if(login!=Account.currentLogin()) throw new Transport.Failure("登录状态已变化，请重新查看");
        Call call=net.start(build(login,mid,before),12);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            JSONObject json=new JSONObject(new String(Transport.bounded(response.body().byteStream(),65536),"UTF-8"));
            int code=json.getInt("code");
            if(code!=0) throw new Transport.Failure(code==-101 || code==-111 ? "登录失效，请重新扫码" :
                    "关注操作未完成（"+code+"）");
            if(login!=Account.currentLogin()) throw new Transport.Failure("登录状态已变化，请重新查看");
            return before==null ? parse(json.optJSONObject("data")) : null;
        } finally { net.finished(call); }
    }
}
