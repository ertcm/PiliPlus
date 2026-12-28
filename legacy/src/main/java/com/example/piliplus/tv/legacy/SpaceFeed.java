package com.example.piliplus.tv.legacy;

import java.util.*;
import org.json.*;

final class SpaceFeed {
    static final String BASE="polymer/web-dynamic/v1/";
    final List<Entry> entries=new ArrayList<>();
    String next="";
    static final class Entry {
        final String id;
        long authorId;
        final ReplyPage.Post post;
        final Video video;
        final boolean article;
        Entry(String id,ReplyPage.Post post,Video video,boolean article) {
            this.id=id; this.post=post; this.video=video; this.article=article;
        }
        String label() {
            return (post.livePhotos.isEmpty()?"":"[实况] ")+(video==null?"":"[视频] ")+(post.images.isEmpty()?"":"[图×"+post.images.size()+"] ")+
                    (post.date.isEmpty()?"":post.date+"    ")+Video.clean(post.text);
        }
    }

    private static JSONObject obj(JSONObject src,String key) {
        JSONObject result=src.optJSONObject(key);
        return result==null?new JSONObject():result;
    }
    private static String str(JSONObject src,String key) {
        return src.isNull(key)?"":src.optString(key).trim();
    }
    private static void append(StringBuilder text,String s) {
        if(s.isEmpty() || text.length()>64000) return;
        if(text.length()>0) text.append("\n");
        text.append(s);
    }
    static void pictures(ReplyPage.Post post,JSONArray rows) {
        if(rows==null) return;
        for(int i=0;i<rows.length() && i<100;i++) {
            JSONObject row=rows.optJSONObject(i);
            if(row==null) continue;
            String src=ReplyPage.Post.image(row.optString("url",row.optString("src")));
            if(src!=null && post.images.size()<36 && !post.images.contains(src)) post.images.add(src);
            String clip=LivePhoto.source(str(row,"live_url"));
            if(clip!=null && post.livePhotos.size()<36 && !post.livePhotos.contains(clip)) post.livePhotos.add(clip);
        }
    }
    static ReplyPage.Post body(String author,long ts,int likes,String text) throws JSONException {
        return new ReplyPage.Post(new JSONObject().put("member",new JSONObject().put("uname",author))
                .put("ctime",ts).put("like",likes).put("content",new JSONObject().put("message",text)),false);
    }

    static SpaceFeed fetch(Catalog catalog,Catalog.Creator info,boolean article,int page,String offset) throws Exception {
        Map<String,String> params=new HashMap<>();
        params.put("host_mid",String.valueOf(info.mid));
        params.put("offset",offset);
        params.put("web_location","333.1387");
        if(article) {
            params.put("page",String.valueOf(page));
            params.put("type","all");
        } else {
            params.put("platform","web");
            params.put("timezone_offset","-480");
            params.put("features","itemOpusStyle,listOnlyfans,opusBigCover,ugcDelete,onlyfansAssetsV2");
        }
        return parse(catalog.signed(BASE+(article?"opus/feed/space":"feed/space"),params),info.author,article,offset);
    }

    static SpaceFeed parse(JSONObject data,String name,boolean article,String offset) throws Exception {
        SpaceFeed result=new SpaceFeed();
        String next=str(data,"offset");
        if((data.optBoolean("has_more") || data.optInt("has_more")==1) && next.length()<=512 &&
                !next.equals(offset)) result.next=next;
        Set<String> seen=new HashSet<>();
        JSONArray rows=data.optJSONArray("items");
        if(rows==null) return result;
        for(int i=0;i<rows.length() && result.entries.size()<40;i++) {
            JSONObject row=rows.optJSONObject(i);
            if(row==null) continue;
            String id=str(row,article?"opus_id":"id_str");
            if(!id.matches("[1-9][0-9]{0,23}") || !seen.add(id)) continue;
            if(article) {
                ReplyPage.Post p=body(name,0,obj(row,"stat").optInt("like"),str(row,"content"));
                pictures(p,new JSONArray().put(obj(row,"cover")));
                result.entries.add(new Entry(id,p,null,true));
                continue;
            }
            JSONObject modules=obj(row,"modules"), author=obj(modules,"module_author");
            StringBuilder text=new StringBuilder();
            List<JSONArray> photos=new ArrayList<>();
            Video video=null;
            for(int depth=0;depth<2 && row!=null;depth++,row=row.optJSONObject("orig")) {
                JSONObject m=obj(row,"modules"), dyn=obj(m,"module_dynamic"), major=obj(dyn,"major");
                if(depth==1) append(text,"转发自 "+str(obj(m,"module_author"),"name"));
                append(text,str(obj(dyn,"desc"),"text"));
                JSONObject archive=obj(major,"archive"), opus=obj(major,"opus");
                append(text,str(archive,"title"));
                append(text,str(opus,"title"));
                append(text,str(obj(opus,"summary"),"text"));
                if(video==null) video=Video.parse(archive);
                photos.add(opus.optJSONArray("pics"));
                photos.add(obj(major,"draw").optJSONArray("items"));
            }
            ReplyPage.Post p=body(author.optString("name",name),author.optLong("pub_ts"),
                    obj(obj(modules,"module_stat"),"like").optInt("count"),text.toString());
            for(JSONArray pics:photos) pictures(p,pics);
            Entry entry=new Entry(id,p,video,false);
            entry.authorId=author.optLong("mid");
            result.entries.add(entry);
        }
        return result;
    }

    static ReplyPage.Post article(Catalog c,Entry e) throws Exception {
        Map<String,String> params=new HashMap<>();
        params.put("id",e.id);
        params.put("timezone_offset","-480");
        params.put("features","htmlNewStyle,articleEnhance,onlyfansAssetsV2,ugcDelete");
        return paragraphs(obj(c.signed(BASE+"opus/detail",params),"item").getJSONArray("modules"),e.post.author);
    }

    static ReplyPage.Post paragraphs(JSONArray modules,String name) throws Exception {
        StringBuilder text=new StringBuilder();
        List<JSONArray> photos=new ArrayList<>();
        long time=0;
        int likes=0;
        for(int i=0;i<modules.length();i++) {
            JSONObject m=modules.optJSONObject(i);
            if(m==null) continue;
            if(m.optJSONObject("module_blocked")!=null) throw new Transport.Failure("当前账号无法查看这篇图文");
            append(text,str(obj(m,"module_title"),"text"));
            if(m.has("module_author")) time=obj(m,"module_author").optLong("pub_ts");
            if(m.has("module_stat")) likes=obj(obj(m,"module_stat"),"like").optInt("count");
            JSONArray list=obj(m,"module_content").optJSONArray("paragraphs");
            if(list==null) continue;
            for(int j=0;j<list.length();j++) {
                JSONObject p=list.optJSONObject(j);
                if(p==null) continue;
                JSONArray nodes=obj(p,"text").optJSONArray("nodes");
                StringBuilder line=new StringBuilder();
                if(nodes!=null) for(int k=0;k<nodes.length();k++) {
                    JSONObject n=nodes.optJSONObject(k);
                    if(n==null) continue;
                    String s=str(obj(n,"word"),"words");
                    line.append(s.isEmpty()?str(obj(n,"rich"),"text"):obj(n,"word").optString("words"));
                }
                append(text,line.toString());
                JSONArray pics=obj(p,"pic").optJSONArray("pics");
                if(pics!=null) photos.add(pics);
            }
        }
        ReplyPage.Post post=body(name,time,likes,text.toString());
        for(JSONArray pics:photos) pictures(post,pics);
        if(text.length()==0 && post.images.isEmpty() && post.livePhotos.isEmpty()) throw new Transport.Failure("未取得图文正文");
        return post;
    }
}
