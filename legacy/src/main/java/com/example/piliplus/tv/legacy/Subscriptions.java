package com.example.piliplus.tv.legacy;

import java.util.*;
import java.io.IOException;
import okhttp3.*;
import org.json.*;

final class Subscriptions {
    static long seasonId(JSONObject entry) {
        JSONObject album=entry.optJSONObject("ugc_season");
        long top=entry.optLong("season_id"),inner=album==null?0:album.optLong("id");
        if(top>0 && inner>0 && top!=inner) return 0;
        return Math.max(0,top>0?top:inner);
    }

    static final class Item {
        final long id;
        final boolean folder;
        final String title,author;
        final int count;
        Item(JSONObject row) {
            id=row.optLong("id");
            folder=row.optInt("type")==11;
            title=Video.clean(row.optString("title"));
            JSONObject owner=row.optJSONObject("upper");
            author=owner==null?"":Video.clean(owner.optString("name"));
            count=row.optInt("media_count");
        }
        String label() { return (folder?"[收藏夹] ":"[合集] ")+title+"    "+author; }
    }
    final List<Item> items=new ArrayList<>();
    final boolean more;
    Subscriptions(JSONObject data,int page) {
        JSONArray list=data.optJSONArray("list");
        int n=list==null?0:list.length();
        more=n>0 && data.optBoolean("has_more",page*20L<data.optLong("count"));
        Set<String> seen=new HashSet<>();
        for(int i=0;i<n;i++) {
            JSONObject row=list.optJSONObject(i);
            if(row==null || (row.optInt("type")!=11 && row.optInt("type")!=21)) continue;
            Item item=new Item(row);
            if(item.id>0 && !item.title.isEmpty() && seen.add(item.folder+"/"+item.id)) items.add(item);
        }
    }

    static Subscriptions load(Catalog c,Account.Login who,int page) throws Exception {
        CloudFavorites.check(who);
        JSONObject data=c.data("v3/fav/folder/collected/list?up_mid="+who.uid+"&ps=20&pn="+page+"&platform=web");
        CloudFavorites.check(who);
        return new Subscriptions(data,page);
    }

    static final class Contents {
        final List<Video> videos=new ArrayList<>();
        final boolean more;
        Contents(Item item,JSONObject data,int page) {
            JSONArray list=data.optJSONArray("medias");
            int n=list==null?0:list.length();
            JSONObject info=data.optJSONObject("info");
            long total=info==null?item.count:info.optLong("media_count",item.count);
            more=n>0 && data.optBoolean("has_more",total>0?page*20L<total:n>=20);
            Set<String> seen=new HashSet<>();
            for(int i=0;i<n;i++) {
                JSONObject row=list.optJSONObject(i);
                if(row==null || row.optInt("attr")==9 || (item.folder && row.optInt("type",2)!=2)) continue;
                String bv=row.optString("bvid");
                if(!Video.validId(bv) || !seen.add(bv)) continue;
                JSONObject owner=row.optJSONObject("upper");
                videos.add(new Video(bv,row.optLong("id"),0,Video.clean(row.optString("title",bv)),
                        owner==null?item.author:Video.clean(owner.optString("name")),"",row.optLong("pubtime"),
                        Video.seconds(row.optString("duration")),1,"",0));
            }
        }
    }

    static Contents contents(Catalog c,Account.Login who,Item item,int page) throws Exception {
        CloudFavorites.check(who);
        String prefix=item.folder?"v3/fav/resource/list?type=0&tid=0&platform=web&order=mtime&media_id=":
                "space/fav/season/list?season_id=";
        JSONObject data=c.data(prefix+item.id+"&ps=20&pn="+page);
        CloudFavorites.check(who);
        return new Contents(item,data,page);
    }

    static boolean state(JSONObject data) throws IOException {
        if(data==null || !(data.opt("season_fav") instanceof Boolean))
            throw new Transport.Failure("无法确认合集订阅状态，请稍后重试");
        return data.optBoolean("season_fav");
    }

    static Request build(Account.Login who,long id,boolean subscribed,boolean folder) throws IOException {
        if(who==null || who.uid<=0 || !who.writable()) throw new Transport.Failure("请重新扫码登录");
        if(id<=0 || (folder && !subscribed)) throw new Transport.Failure("订阅类型或编号无效");
        FormBody.Builder form=new FormBody.Builder().add("csrf",who.csrf);
        if(folder) form.add("media_id",String.valueOf(id));
        else form.add("platform","web").add("season_id",String.valueOf(id));
        String path=folder?"folder/unfav":subscribed?"season/unfav":"season/fav";
        return Transport.request("https://api.bilibili.com/x/v3/fav/"+path)
                .header("Origin","https://www.bilibili.com")
                .header("Cookie","SESSDATA="+who.session.value()+"; bili_jct="+who.csrf)
                .post(form.build()).build();
    }
}
