package com.example.piliplus.tv.legacy;

import java.io.IOException;
import okhttp3.*;
import org.json.JSONObject;

final class EpisodeAction {
    private static final String BASE="https://api.bilibili.com/pgc/season/episode/";
    final boolean liked,collected;
    final int coins;

    private static int number(JSONObject data,String key,int max) throws IOException {
        if(data==null || !(data.opt(key) instanceof Number) || data.optInt(key)<0 ||
                data.optInt(key)>max || data.optDouble(key)!=data.optInt(key))
            throw new Transport.Failure("无法核对本集互动状态");
        return data.optInt(key);
    }

    EpisodeAction(JSONObject data) throws IOException {
        liked=number(data,"like",1)==1;
        collected=number(data,"favorite",1)==1;
        coins=number(data,"coin_number",2);
    }

    boolean complete() { return liked && collected && coins>0; }
    String caption() {
        return (liked?"已点赞":"未点赞")+"    已投 "+coins+" 枚    "+(collected?"已收藏":"未收藏");
    }

    static Request build(Account.Login who,long episode,long season,boolean submit) throws IOException {
        if(who==null || who.uid<=0 || episode<=0 || season<0 || (submit && !who.writable()))
            throw new Transport.Failure("请重新扫码登录");
        String cookie="SESSDATA="+who.session.value();
        Request.Builder request=Transport.request(BASE+(submit?"like/triple":"community?ep_id="+episode))
                .header("User-Agent",Transport.DESKTOP)
                .header("Referer","https://www.bilibili.com/bangumi/play/"+(season>0?"ss"+season:"ep"+episode));
        if(submit) {
            cookie+="; bili_jct="+who.csrf;
            request.header("Origin","https://www.bilibili.com").post(new FormBody.Builder()
                    .add("ep_id",String.valueOf(episode)).add("csrf",who.csrf).build());
        }
        return request.header("Cookie",cookie).build();
    }

    static boolean confirmed(JSONObject data) {
        try { return new EpisodeAction(data).complete() && number(data,"coin",1)==1; }
        catch(IOException invalid) { return false; }
    }

    static JSONObject call(Transport net,Account.Login who,Video v,boolean submit) throws Exception {
        if(who!=Account.currentLogin()) throw new Transport.Failure("账号已变化，请重新进入");
        Call call=net.start(build(who,v.episodeId,v.seasonId,submit),15);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            JSONObject data=new JSONObject(new String(Transport.bounded(response.body().byteStream(),65536),"UTF-8"));
            int code=data.getInt("code");
            if(code!=0) throw new Transport.Failure(code==-101 || code==-111?"登录失效，请重新扫码":
                    "本集互动未完成（"+code+"）");
            if(who!=Account.currentLogin()) throw new Transport.Failure("账号已变化，请重新核对");
            return data.optJSONObject("data");
        } finally { net.finished(call); }
    }
}
