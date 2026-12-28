package com.example.piliplus.tv.legacy;

import java.util.*;
import org.json.*;

final class SearchResults {
    enum Type {
        VIDEO("视频","video"), BANGUMI("番剧","media_bangumi"), FILM("影视","media_ft"),
        USER("用户","bili_user"), LIVE("直播间","live_room"), ARTICLE("专栏","article");
        final String label,api;
        Type(String name,String key) { label=name; api=key; }
    }
    static final class Hit {
        final long id;
        final String title,caption,summary;
        Hit(long id,String title,String caption,String summary) {
            this.summary=summary;
            this.id=id;
            this.title=title;
            this.caption=caption;
        }
    }
    final List<Hit> rows=new ArrayList<>();
    final boolean more;

    static SearchResults load(Catalog c,Type type,String query,int page) throws Exception {
        Map<String,String> args=new HashMap<>();
        args.put("keyword",query);
        args.put("search_type",type.api);
        args.put("page",String.valueOf(page));
        args.put("page_size","20");
        return new SearchResults(c.signed("web-interface/wbi/search/type",args),type,page);
    }

    SearchResults(JSONObject data,Type type,int page) {
        JSONArray list=data.optJSONArray("result");
        int size=list==null?0:list.length();
        int pages=data.optInt("numPages",-1);
        long total=data.optLong("numResults",-1);
        more=size>0 && (pages>=0?pages>page:total>=0?total>20L*page:size>=20);
        Set<Long> ids=new HashSet<>();
        for(int i=0;i<size;i++) {
            JSONObject row=list.optJSONObject(i);
            if(row==null) continue;
            boolean user=type==Type.USER,live=type==Type.LIVE;
            long id=row.optLong(user?"mid":live?"roomid":type==Type.ARTICLE?"id":"season_id");
            String title=Video.clean(row.optString(user?"uname":"title",""));
            if(id<=0 || title.isEmpty() || "null".equals(title) || !ids.add(id)) continue;
            String extra=user?"UID "+id:Video.clean(row.optString(live?"uname":type==Type.ARTICLE?"category_name":"season_type_name",""));
            rows.add(new Hit(id,title,extra.isEmpty()?title:title+"    ·    "+extra,
                    type==Type.ARTICLE?Video.clean(row.optString("desc","")):""));
        }
    }
}
