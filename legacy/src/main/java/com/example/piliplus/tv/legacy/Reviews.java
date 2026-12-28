package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.*;
import okhttp3.*;
import org.json.*;

final class Reviews {
    static final String BASE="https://api.bilibili.com/pgc/review/";
    enum Action {
        POST("发布短评","short/post"), EDIT("编辑短评","short/modify"), DELETE("删除短评","short/del"),
        LIKE("点赞","action/like"), DISLIKE("点踩","action/dislike");
        final String name,path;
        Action(String name,String path) { this.name=name; this.path=path; }
        String label(Item item) {
            return (this==LIKE && item.liked || this==DISLIKE && item.disliked)?"取消"+name:name;
        }
    }

    static final class Item {
        final long uid,id,article;
        final int stars;
        final boolean liked,disliked;
        final String author,body,title,info;
        Item(JSONObject row) {
            JSONObject user=row.optJSONObject("author"),stat=row.optJSONObject("stat");
            uid=user==null?0:user.optLong("mid");
            author=user==null?"用户":Video.clean(user.optString("uname","用户"));
            id=row.optLong("review_id");
            article=row.optLong("article_id");
            stars=Math.max(0,Math.min(5,row.optInt("score")/2));
            body=row.optString("content","").trim();
            String heading=Video.clean(row.optString("title",""));
            title=heading.isEmpty()?Video.clean(body):heading;
            liked=stat!=null && stat.optInt("liked")==1;
            disliked=stat!=null && stat.optInt("disliked")==1;
            info=(stars>0?stars+" 星":"未评分")+"    "+author+"    "+row.optString("push_time_str","")+
                    (stat!=null && stat.optInt("likes")>0?"    "+stat.optInt("likes")+" 赞":"");
        }
    }

    final List<Item> items=new ArrayList<>();
    final String next;
    final int total;
    Reviews(JSONObject data,String cursor) {
        JSONArray rows=data.optJSONArray("list");
        Set<Long> seen=new HashSet<>();
        if(rows!=null) for(int n=0;n<rows.length();n++) {
            JSONObject row=rows.optJSONObject(n);
            if(row==null) continue;
            Item item=new Item(row);
            if(item.id<=0 || seen.add(item.id)) items.add(item);
        }
        int count=data.optInt("count",-1);
        if(count<items.size()) count=data.optInt("total",-1);
        total=count<items.size()?-1:count;
        String more=data.isNull("next")?"":data.optString("next");
        next=items.isEmpty() || more.equals(cursor) || more.length()>1024?"":more;
    }

    static Reviews load(Catalog c,long media,boolean longer,boolean latest,String cursor) throws Exception {
        HttpUrl.Builder link=HttpUrl.get(BASE+(longer?"long":"short")+"/list").newBuilder()
                .addQueryParameter("media_id",Long.toString(media)).addQueryParameter("ps","20")
                .addQueryParameter("sort",latest?"1":"0").addQueryParameter("web_location","666.19");
        if(!cursor.isEmpty()) link.addQueryParameter("cursor",cursor);
        HttpUrl url=link.build();
        JSONObject root=Bangumi.request(c,"review/"+(longer?"long":"short")+"/list?"+url.encodedQuery());
        return new Reviews(root.getJSONObject("data"),cursor);
    }

    static String validate(String draft) throws IOException {
        String text=draft.trim();
        if(text.isEmpty() || text.codePointCount(0,text.length())>100) throw new Transport.Failure("请填写 1 至 100 字的短评");
        return text;
    }

    static Request build(Account.Login owner,long media,Item item,Action action,int stars,String text) throws IOException {
        if(owner==null || !owner.writable() || owner.uid<=0 || media<=0) throw new Transport.Failure("请重新登录");
        FormBody.Builder body=new FormBody.Builder().add("media_id",Long.toString(media)).add("csrf",owner.csrf);
        if(action!=Action.POST) {
            if(item==null || item.id<=0 || item.uid<=0 ||
                    ((action==Action.DELETE || action==Action.EDIT)!=(owner.uid==item.uid))) throw new IOException();
            body.add("review_id",Long.toString(item.id));
        } else if(item!=null) throw new IOException();
        if(action==Action.POST || action==Action.EDIT) {
            if(stars<1 || stars>5) throw new IOException();
            body.add("score",Integer.toString(stars*2)).add("content",validate(text));
        }
        if(action==Action.LIKE || action==Action.DISLIKE) body.add("review_type","2");
        return Transport.request(BASE+action.path).header("Cookie","SESSDATA="+owner.session.value()+"; bili_jct="+owner.csrf)
            .header("Referer","https://www.bilibili.com/bangumi/media/md"+media+"/").post(body.build()).build();
    }

    static void submit(Catalog c,Account.Login owner,Request req) throws Exception {
        if(owner!=Account.currentLogin()) throw new Transport.Failure("账号已变化");
        Call call=c.net.start(req,15);
        try(Response res=call.execute()) {
            if(!res.isSuccessful() || res.body()==null) throw new IOException();
            JSONObject root=new JSONObject(new String(Transport.bounded(res.body().byteStream(),65536),"UTF-8"));
            int code=root.getInt("code");
            if(code!=0) throw new Transport.Failure("短评操作未完成（"+code+"）");
        } finally { c.net.finished(call); }
    }
}
