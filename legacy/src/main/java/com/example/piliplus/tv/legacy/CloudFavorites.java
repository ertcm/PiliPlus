package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.*;
import okhttp3.*;
import org.json.*;

final class CloudFavorites {
    static final String[] LABELS={"最近收藏","最多播放","最近投稿"};
    static final String[] ORDER={"mtime","view","pubtime"};
    static final class Folder {
        final long id;
        final String title;
        final int state,count;
        Folder(JSONObject item) {
            id=item.optLong("id");
            title=Video.clean(item.optString("title"));
            count=Math.max(0,item.optInt("media_count"));
            state=item.optInt("fav_state",-1);
        }
    }

    static void check(Account.Login who) throws IOException {
        if(who==null || who.uid<=0 || who!=Account.currentLogin())
            throw new Transport.Failure("登录信息已变化，请重新扫码");
    }

    static List<Folder> folders(Catalog c,Account.Login who,long aid) throws Exception {
        check(who);
        JSONObject data=c.data("v3/fav/folder/created/list-all?up_mid="+who.uid+
                (aid>0 ? "&rid="+aid+"&type=2" : ""));
        check(who);
        return parseFolders(data.optJSONArray("list"),who.uid);
    }

    static List<Folder> parseFolders(JSONArray list,long uid) {
        List<Folder> rows=new ArrayList<>();
        Set<Long> seen=new HashSet<>();
        if(list!=null) for(int i=0;i<list.length();i++) {
            JSONObject item=list.optJSONObject(i);
            if(item==null || item.optLong("mid",uid)!=uid) continue;
            Folder folder=new Folder(item);
            if(folder.id>0 && !folder.title.isEmpty() && seen.add(folder.id)) rows.add(folder);
        }
        return rows;
    }

    static CloudFavorites load(Catalog c,Account.Login who,Folder folder,int page,int order,String query)
            throws Exception {
        check(who);
        String params=new HttpUrl.Builder().scheme("https").host("api.bilibili.com")
                .addQueryParameter("keyword",query).build().encodedQuery();
        JSONObject data=c.data("v3/fav/resource/list?media_id="+folder.id+"&pn="+page+
                "&ps=20&order="+ORDER[order]+"&tid=0&type=0&platform=web&"+params);
        check(who);
        return new CloudFavorites(data);
    }

    final List<Video> videos=new ArrayList<>();
    final boolean more;
    CloudFavorites(JSONObject data) {
        JSONArray list=data.optJSONArray("medias");
        more=list!=null && list.length()>0 && data.optBoolean("has_more");
        Set<String> seen=new HashSet<>();
        if(list==null) return;
        for(int i=0;i<list.length();i++) {
            JSONObject item=list.optJSONObject(i);
            if(item==null || item.optInt("type")!=2 || item.optInt("attr")==9) continue;
            String bv=item.optString("bvid");
            if(!Video.validId(bv)) bv=item.optString("bv_id");
            if(!Video.validId(bv) || !seen.add(bv)) continue;
            JSONObject owner=item.optJSONObject("upper");
            String title=Video.clean(item.optString("title"));
            videos.add(new Video(bv,item.optLong("id"),0,title.isEmpty()?bv:title,
                    owner==null?"":Video.clean(owner.optString("name")),"",item.optLong("pubtime"),
                    Video.seconds(item.optString("duration")),1,"",0));
        }
    }

    static CloudFavorites later(Catalog c,Account.Login who,int page,int order,String query) throws Exception {
        check(who);
        Map<String,String> args=new HashMap<>();
        args.put("pn",String.valueOf(page));
        args.put("ps","20");
        args.put("viewed","0");
        args.put("key",query);
        args.put("asc",String.valueOf(order==1));
        args.put("need_split","true");
        args.put("web_location","333.881");
        JSONObject data=c.signed("v2/history/toview/web",args);
        check(who);
        return new CloudFavorites(data,page);
    }

    CloudFavorites(JSONObject data,int page) {
        JSONArray list=data.optJSONArray("list");
        more=list!=null && list.length()>0 && (data.has("count") ?
                data.optLong("count")>20L*page : list.length()>=20);
        Set<Long> seen=new HashSet<>();
        if(list==null) return;
        for(int i=0;i<list.length();i++) {
            JSONObject item=list.optJSONObject(i);
            Video v=Video.parse(item);
            if(v==null || v.aid<=0 || item.optBoolean("is_pgc") || item.optBoolean("is_pugv")
                    || !seen.add(v.aid)) continue;
            long sec=item.optLong("progress");
            videos.add(v.progress(v.cid>0 && sec>0 && sec<=Integer.MAX_VALUE/1000 &&
                    (v.duration<=0 || sec<v.duration) ? (int)sec*1000 : 0));
        }
    }

    static Request laterRequest(Account.Login who,long aid,boolean add) throws IOException {
        if(who==null || !who.writable() || who.uid<=0 || aid<=0) throw new Transport.Failure("请重新扫码登录");
        return Transport.request("https://api.bilibili.com/x/v2/history/toview/"+(add?"add":"v2/dels"))
                .header("Origin","https://www.bilibili.com")
                .header("Cookie","SESSDATA="+who.session.value()+"; bili_jct="+who.csrf)
                .post(new FormBody.Builder().add(add?"aid":"resources",String.valueOf(aid))
                        .add("csrf",who.csrf).build()).build();
    }

    static Request build(Account.Login who,long aid,Folder folder) throws IOException {
        if(who==null || who.uid<=0 || !who.writable()) throw new Transport.Failure("请重新扫码登录");
        if(aid<=0 || folder.id<=0 || (folder.state!=0 && folder.state!=1))
            throw new Transport.Failure("无法确认收藏状态，请刷新");
        String id=Long.toString(folder.id);
        FormBody body=new FormBody.Builder().add("resources",aid+":2")
                .add("add_media_ids",folder.state==0?id:"").add("del_media_ids",folder.state==1?id:"")
                .add("csrf",who.csrf).build();
        return Transport.request("https://api.bilibili.com/x/v3/fav/resource/batch-deal")
                .header("Origin","https://www.bilibili.com")
                .header("Cookie","SESSDATA="+who.session.value()+"; bili_jct="+who.csrf)
                .post(body).build();
    }

    static void change(Transport net,Account.Login who,long aid,Folder folder) throws Exception {
        check(who);
        submit(net,who,build(who,aid,folder),"收藏");
    }

    static void submit(Transport net,Account.Login who,Request request,String label) throws Exception {
        check(who);
        Call call=net.start(request,15);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            JSONObject reply=new JSONObject(new String(Transport.bounded(response.body().byteStream(),65536),"UTF-8"));
            int code=reply.getInt("code");
            if(code!=0) throw new Transport.Failure(code==-101 || code==-111 ? "登录失效，请重新扫码" :
                    label+"操作未完成（"+code+"）");
            check(who);
        } finally { net.finished(call); }
    }
}
