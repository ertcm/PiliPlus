package com.example.piliplus.tv.legacy;

import java.util.ArrayList;
import java.util.List;
import java.util.HashSet;
import java.util.HashMap;
import java.text.SimpleDateFormat;
import java.util.Locale;
import java.util.Date;
import org.json.JSONArray;
import org.json.JSONObject;

final class ReplyPage {
    enum Open { THREAD, REPLY, FULL, PHOTO }

    Post postAt(Post root,int index) {
        if(root!=null && index==0) return root;
        if(root!=null) index--;
        return index>=0 && index<posts.size()?posts.get(index):null;
    }

    static final class Post {
        final long id,uid;
        final boolean liked;
        final String author, text, date;
        final int count, likes;
        final List<String> images=new ArrayList<>();
        final List<String> livePhotos=new ArrayList<>();
        final HashMap<String,String> emoji=new HashMap<>();
        static String image(String raw) {
            if(raw.length()>2048) return null;
            try {
                okhttp3.HttpUrl url=Transport.checked(raw);
                if(url.host().endsWith(".hdslb.com") || url.host().endsWith(".biliimg.com"))
                    return url.newBuilder().query(null).build().toString();
            } catch(java.io.IOException ignored) {}
            return null;
        }
        void media(JSONObject content) {
            if(content==null) return;
            JSONArray pics=content.optJSONArray("pictures");
            if(pics!=null) for(int i=0;i<Math.min(9,pics.length());i++) {
                JSONObject pic=pics.optJSONObject(i);
                String src=pic==null?null:image(pic.optString("img_src"));
                if(src!=null) images.add(src);
            }
            JSONObject icons=content.optJSONObject("emote");
            if(icons==null) return;
            java.util.Iterator<String> it=icons.keys();
            while(it.hasNext() && emoji.size()<24) {
                String token=it.next();
                if(token.isEmpty() || token.length()>64 || !text.contains(token)) continue;
                JSONObject icon=icons.optJSONObject(token);
                String src=icon==null?null:image(icon.optString("url"));
                if(src!=null) emoji.put(token,src);
            }
        }
        Post(JSONObject row, boolean pinned) {
            id=row.optLong("rpid");
            JSONObject member=row.optJSONObject("member"), content=row.optJSONObject("content");
            uid=row.optLong("mid",member==null?0:member.optLong("mid"));
            liked=row.optInt("action")==1;
            String name=member==null ? "" : Video.clean(member.optString("uname"));
            author=(pinned?"[置顶] ":"")+(name.isEmpty()?"用户":name);
            String raw=content==null?"":content.optString("message").trim();
            text=raw.isEmpty()?"[无文字]":raw;
            media(content);
            count=Math.max(0,row.optInt("rcount",row.optInt("count")));
            likes=Math.max(0,row.optInt("like"));
            long time=row.optLong("ctime");
            date=time<=0 || time>253402300799L?"":new SimpleDateFormat("yyyy-MM-dd HH:mm",Locale.US).format(new Date(time*1000));
        }
        Open open(Post root,boolean preview) {
            if(preview) return images.isEmpty()?Open.FULL:Open.PHOTO;
            if(this==root) return Open.FULL;
            return root==null && count>0?Open.THREAD:Open.REPLY;
        }
        String label() {
            return author+"  ·  "+likes+" 赞"+(count>0?"  ·  "+count+" 回复":"")+"\n"+(images.isEmpty()?"":"[图片×"+images.size()+"] ")+Video.clean(text);
        }
    }

    final List<Post> posts=new ArrayList<>();
    final HashSet<Long> seen=new HashSet<>();
    boolean more;
    String offset="";
    private void add(JSONObject row,boolean pinned) {
        if(row!=null && row.optLong("rpid")>0 && seen.add(row.optLong("rpid")))
            posts.add(new Post(row,pinned));
    }

    static ReplyPage parse(JSONObject data,int page,boolean cursorMode,String previous) {
        ReplyPage result=new ReplyPage();
        JSONObject top=data.optJSONObject("top");
        if(page==1 && top!=null) result.add(top.optJSONObject("upper"),true);
        JSONArray rows=data.optJSONArray("replies");
        if(rows!=null) for(int i=0;i<rows.length() && i<50;i++) result.add(rows.optJSONObject(i),false);
        JSONObject cursor=data.optJSONObject("cursor"), paging=data.optJSONObject("page");
        if(cursorMode && cursor!=null) {
            JSONObject reply=cursor.optJSONObject("pagination_reply");
            if(reply!=null) result.offset=reply.optString("next_offset","");
            result.more=!cursor.optBoolean("is_end") && !result.offset.isEmpty() &&
                    result.offset.length()<=4096 && !result.offset.equals(previous);
        } else if(!cursorMode && paging!=null) {
            int size=paging.optInt("size",20);
            result.more=size>0 && (long)page*size<paging.optLong("count");
        }
        if(result.posts.isEmpty()) result.more=false;
        return result;
    }

    static ReplyPage load(Catalog c,long aid,long root,boolean hot,int page,boolean guest,String offset) throws Exception {
        String args="type=1&oid="+aid;
        boolean cursor=guest && root==0;
        String path;
        if(root>0) path="v2/reply/reply?"+args+"&root="+root+"&pn="+page+"&ps=20&sort=1";
        else if(cursor) {
            HashMap<String,String> params=new HashMap<>();
            params.put("type","1");
            params.put("oid",String.valueOf(aid));
            params.put("mode",hot?"3":"2");
            params.put("pagination_str",new JSONObject().put("offset",offset).toString());
            params.put("plat","1");
            params.put("seek_rpid","0");
            return parse(c.signed("v2/reply/wbi/main",params),page,true,offset);
        }
        else path="v2/reply?"+args+"&sort="+(hot?1:0)+"&pn="+page+"&ps=20";
        return parse(c.data(path),page,cursor,offset);
    }
}
