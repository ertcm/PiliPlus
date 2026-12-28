package com.example.piliplus.tv.legacy;

import android.content.SharedPreferences;
import java.io.IOException;
import okhttp3.*;
import org.json.JSONObject;

final class LiveMedal {
    static final String OWNER="autoMedalUid";
    private static final String BASE="https://api.live.bilibili.com/xlive/app-ucenter/v1/fansMedal/";
    final Transport net=new Transport();
    private final SharedPreferences db;
    private final Account.Login who;
    private final long anchor;
    private volatile boolean closed;
    volatile String status="正在查询";

    static boolean enabled(Account.Login login,long owner) {
        return login!=null && owner>0 && login.uid==owner && login.writable();
    }

    LiveMedal(SharedPreferences db,Account.Login who,long anchor) {
        this.db=db; this.who=who; this.anchor=anchor;
    }

    boolean active() {
        return !closed && who==Account.currentLogin() && enabled(who,db.getLong(OWNER,0));
    }

    void close() { closed=true; net.cancel(); }

    static long number(JSONObject data,String key) {
        Object n=data.opt(key);
        return n instanceof Number && ((Number)n).longValue()==((Number)n).doubleValue()?
                ((Number)n).longValue():0;
    }

    // Zero means no matching medal. Negative means already worn.
    static long candidate(JSONObject data,long anchor) throws IOException {
        if(anchor<=0 || data==null) throw new IOException();
        JSONObject current=data.optJSONObject("curr_weared_v2");
        if(current!=null && number(current,"ruid")==anchor) return -1;
        if(!data.isNull("curr_weared_v2") && current==null) throw new IOException();
        JSONObject lookup=data.optJSONObject("lookup_v2");
        if(lookup==null) return 0;
        if(number(lookup,"ruid")!=anchor || number(lookup,"id")<=0) throw new IOException();
        return number(lookup,"id");
    }

    static Request build(Account.Login who,long anchor,long id) throws IOException {
        if(who==null || who.uid<=0 || !who.writable() || anchor<=0 || anchor==who.uid || id<0)
            throw new IOException();
        String cookie="SESSDATA="+who.session.value();
        if(id==0) return Transport.request(BASE+"user_medal_info?uid="+who.uid+"&up_uid="+anchor)
                .header("Cookie",cookie).build();
        return Transport.request(BASE+"wear").header("Cookie",cookie+"; bili_jct="+who.csrf)
                .post(new FormBody.Builder().add("medal_id",String.valueOf(id)).add("target_id","0")
                        .add("room_id","0").add("csrf_token",who.csrf).add("csrf",who.csrf).build()).build();
    }

    private JSONObject call(long id) throws Exception {
        if(!active()) throw new IOException();
        Call call=net.start(build(who,anchor,id),12);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            JSONObject json=new JSONObject(new String(Transport.bounded(response.body().byteStream(),262144),"UTF-8"));
            if(!active() || !(json.opt("code") instanceof Number) || json.optDouble("code")!=0) throw new IOException();
            return json.optJSONObject("data");
        } finally { net.finished(call); }
    }

    void run() {
        try {
            long id=candidate(call(0),anchor);
            if(id<=0) { status=id<0?"已佩戴":"未拥有该粉丝牌"; return; }
            status="正在佩戴";
            call(id);
            status="已佩戴";
        } catch(Exception e) {
            status="正在佩戴".equals(status)?"佩戴结果未确认":"未能核对粉丝牌";
        }
    }
}
