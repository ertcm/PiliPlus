package com.example.piliplus.tv.legacy;

import java.io.IOException;
import okhttp3.*;
import org.json.JSONObject;

final class VideoAction {
    enum Kind {
        LIKE("点赞"), UNLIKE("取消点赞"), ONE("投 1 枚硬币"), TWO("投 2 枚硬币"), TRIPLE("一键三连");
        final String label;
        Kind(String label) { this.label=label; }
    }
    final boolean liked,favorite;
    final int coins;

    VideoAction(JSONObject data) throws IOException {
        if(data==null || !(data.opt("like") instanceof Boolean) ||
                !(data.opt("favorite") instanceof Boolean) || !(data.opt("coin") instanceof Number)
                || data.optDouble("coin")!=data.optInt("coin") || data.optInt("coin")<0 || data.optInt("coin")>2)
            throw new Transport.Failure("无法核对视频互动状态");
        liked=data.optBoolean("like");
        favorite=data.optBoolean("favorite");
        coins=data.optInt("coin");
    }

    boolean allowed(Kind kind,int limit) {
        switch(kind) {
            case LIKE: return !liked;
            case UNLIKE: return liked;
            case ONE: return limit>coins;
            case TWO: return limit==2 && coins==0;
            case TRIPLE: return limit>0 && (!liked || !favorite || coins<limit);
            default: return false;
        }
    }

    static boolean coin(Kind kind) { return kind==Kind.ONE || kind==Kind.TWO; }

    static Request build(Account.Login login,long aid,Kind kind) throws IOException {
        return build(login,aid,kind,false);
    }

    static Request build(Account.Login login,long aid,Kind kind,boolean alsoLike) throws IOException {
        if(alsoLike && !coin(kind)) throw new IllegalArgumentException();
        if(login==null || login.uid<=0 || aid<=0) throw new Transport.Failure("请重新扫码登录");
        String base="https://api.bilibili.com/x/web-interface/";
        String cookie="SESSDATA="+login.session.value();
        if(kind==null) return Transport.request(base+"archive/relation?aid="+aid).header("Cookie",cookie).build();
        if(!login.writable()) throw new Transport.Failure("请重新扫码登录");
        FormBody.Builder form=new FormBody.Builder().add("aid",String.valueOf(aid))
                .add("csrf",login.csrf).add("source","web_normal").add("spmid","333.788.0.0");
        String endpoint;
        if(kind==Kind.TRIPLE) {
            endpoint="archive/like/triple";
            form.add("eab_x","2").add("ramval","0").add("ga","1")
                    .add("statistics","{\"appId\":100,\"platform\":5}");
        } else if(kind==Kind.ONE || kind==Kind.TWO) {
            endpoint="coin/add";
            form.add("multiply",kind==Kind.ONE?"1":"2").add("select_like",alsoLike?"1":"0");
        } else {
            endpoint="archive/like";
            form.add("like",kind==Kind.LIKE?"1":"2");
        }
        return Transport.request(base+endpoint).header("Cookie",cookie+"; bili_jct="+login.csrf)
                .header("Origin","https://www.bilibili.com").header("Referer","https://www.bilibili.com/video/av"+aid)
                .post(form.build()).build();
    }

    static boolean complete(JSONObject data) {
        return data!=null && Boolean.TRUE.equals(data.opt("like")) && Boolean.TRUE.equals(data.opt("coin"))
                && Boolean.TRUE.equals(data.opt("fav"));
    }

    static String result(Kind kind,JSONObject data) {
        if(kind!=Kind.TRIPLE) return kind.label+"成功";
        if(!complete(data))
            return "三连可能只完成部分操作，请核对刷新后的状态";
        int count=data.optInt("multiply",-1);
        return count>=0 && count<=2?"三连成功，投币 "+count+" 枚":"三连成功，请核对投币状态";
    }

    static JSONObject call(Transport net,Account.Login login,long aid,Kind kind) throws Exception {
        return call(net,login,aid,kind,false);
    }

    static JSONObject call(Transport net,Account.Login login,long aid,Kind kind,boolean alsoLike) throws Exception {
        if(login!=Account.currentLogin()) throw new Transport.Failure("账号已变化，请重新进入");
        Call call=net.start(build(login,aid,kind,alsoLike),15);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            JSONObject json=new JSONObject(new String(Transport.bounded(response.body().byteStream(),65536),"UTF-8"));
            int code=json.getInt("code");
            if(code!=0) throw new Transport.Failure(code==-101 || code==-111?"登录失效，请重新扫码":
                    "视频互动未完成（"+code+"）");
            if(login!=Account.currentLogin()) throw new Transport.Failure("账号已变化，请重新查看互动状态");
            return json.optJSONObject("data");
        } finally { net.finished(call); }
    }
}
