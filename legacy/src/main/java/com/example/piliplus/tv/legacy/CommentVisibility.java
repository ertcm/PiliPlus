package com.example.piliplus.tv.legacy;

import java.io.IOException;
import okhttp3.*;
import org.json.*;

final class CommentVisibility {
    enum Result {
        PUBLIC("游客可见"), DETAIL("游客可在详情查看，未在最新页确认"),
        OWNER("仅在当前账号下查到"), MISSING("游客与当前账号均未查到"),
        PARTIAL("已查 5 页，未查完"), UNKNOWN("暂时无法确认，请稍后重试");
        final String label;
        Result(String label) { this.label=label; }
    }
    enum Match { FOUND, ABSENT, MORE, UNKNOWN }
    interface Query { Match fetch(boolean signed,int page) throws Exception; }

    static Result compare(boolean top,Query query) {
        try {
            if(top && query.fetch(false,0)==Match.FOUND) return Result.PUBLIC;
            for(boolean signed:new boolean[]{false,true}) {
                for(int page=1;page<=5;page++) {
                    Match match=query.fetch(signed,page);
                    if(match==Match.FOUND) return signed?Result.OWNER:top?Result.DETAIL:Result.PUBLIC;
                    if(match==Match.UNKNOWN) return Result.UNKNOWN;
                    if(match==Match.ABSENT) break;
                    if(page==5) return Result.PARTIAL;
                }
            }
            return Result.MISSING;
        } catch(Exception | OutOfMemoryError unavailable) { return Result.UNKNOWN; }
    }

    static Match parse(JSONObject json,long root,long id,int page) {
        int code=json.optInt("code",-1);
        if(code==12022 && page>0) return Match.ABSENT;
        JSONObject data=json.optJSONObject("data");
        if(code!=0 || data==null) return Match.UNKNOWN;
        JSONObject head=data.optJSONObject("root");
        if(page>0 && head!=null && head.optLong("rpid")!=root) return Match.UNKNOWN;
        if(page>0 && root==id) return head!=null?Match.FOUND:Match.UNKNOWN;
        JSONArray replies=data.optJSONArray("replies");
        if(replies!=null) for(int i=0;i<replies.length();i++) {
            JSONObject row=replies.optJSONObject(i);
            if(row!=null && row.optLong("rpid")==id) return Match.FOUND;
        }
        if(page==0) return Match.UNKNOWN;
        JSONObject paging=data.optJSONObject("page");
        if(paging==null || paging.optInt("num",page)!=page) return Match.UNKNOWN;
        int size=paging.optInt("size",20),total=paging.optInt("count",-1);
        if(size<=0 || total<0 || (total>0 && (replies==null || replies.length()==0))) return Match.UNKNOWN;
        return (long)page*size>=total?Match.ABSENT:Match.MORE;
    }

    static Request build(Account.Login who,long aid,long thread,boolean signed,int page) throws IOException {
        if(aid<=0 || thread<=0 || page<0 || page>5 || (signed && (who==null || page==0))) throw new IOException();
        String path=page==0?"?sort=0&pn=1":"/reply?sort=1&root="+thread+"&pn="+page;
        Request.Builder req=Transport.request("https://api.bilibili.com/x/v2/reply"+path+"&type=1&ps=20&oid="+aid)
                .removeHeader("Cookie");
        if(signed) req.header("Cookie","SESSDATA="+who.session.value());
        return req.build();
    }

    static Result check(Transport net,Account.Login who,long aid,long thread,long id) {
        if(who==null || who.uid<=0 || id<=0) return Result.UNKNOWN;
        return compare(thread==id,(signed,page)->{
            CloudFavorites.check(who);
            Call call=net.start(build(who,aid,thread,signed,page),8);
            try(Response response=call.execute()) {
                if(!response.isSuccessful() || response.body()==null) return Match.UNKNOWN;
                JSONObject data=new JSONObject(new String(Transport.bounded(response.body().byteStream(),1048576),"UTF-8"));
                CloudFavorites.check(who);
                return parse(data,thread,id,page);
            } finally { net.finished(call); }
        });
    }
}
