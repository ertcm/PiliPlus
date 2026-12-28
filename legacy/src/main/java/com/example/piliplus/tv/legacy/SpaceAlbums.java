package com.example.piliplus.tv.legacy;

import java.util.*;
import org.json.*;

final class SpaceAlbums {
    static final class Album {
        final boolean series;
        final long id;
        final String name;
        final int total;
        Album(boolean series,long id,String name,int total) {
            this.series=series;
            this.id=id;
            this.name=name;
            this.total=total;
        }

        String label() {
            return (series?"视频列表":"合集")+"    "+name+(total>0?"    ·    "+total+" 个视频":"");
        }

        String path(long mid,int page,boolean asc) {
            String base=series?"series/archives?mid="+mid+"&series_id="+id+"&sort="+(asc?"asc":"desc")+
                    "&ps=30&pn="+page:"polymer/web-space/seasons_archives_list?mid="+mid+
                    "&season_id="+id+"&sort_reverse="+asc+"&page_size=30&page_num="+page;
            return base+"&web_location=333.1387";
        }
    }

    final List<Album> albums=new ArrayList<>();
    final List<Video> videos=new ArrayList<>();
    boolean more;

    static SpaceAlbums index(JSONObject data,int page) throws Exception {
        SpaceAlbums out=new SpaceAlbums();
        JSONObject items=data.getJSONObject("items_lists");
        int count=0;
        for(boolean series:new boolean[]{false,true}) {
            JSONArray rows=items.optJSONArray(series?"series_list":"seasons_list");
            if(rows==null) continue;
            count+=rows.length();
            Set<Long> seen=new HashSet<>();
            for(int i=0;i<rows.length();i++) {
                JSONObject row=rows.optJSONObject(i);
                JSONObject meta=row==null?null:row.optJSONObject("meta");
                if(meta==null) continue;
                long id=meta.optLong(series?"series_id":"season_id");
                String name=Video.clean(meta.optString("name"));
                if(!series && (name.startsWith("合集·") || name.startsWith("合集：")) && name.length()>3)
                    name=name.substring(3).trim();
                if(id>0 && !name.isEmpty() && seen.add(id))
                    out.albums.add(new Album(series,id,name,meta.optInt("total")));
            }
        }
        JSONObject paging=items.optJSONObject("page");
        int total=paging==null?-1:paging.optInt("total",-1);
        out.more=count>0 && (total<0?count>=10:page*10L<total);
        return out;
    }

    static SpaceAlbums contents(JSONObject data,String author,int page,int expected) throws Exception {
        SpaceAlbums out=new SpaceAlbums();
        JSONArray rows=data.optJSONArray("archives");
        if(rows==null) return out;
        Set<String> seen=new HashSet<>();
        for(int i=0;i<rows.length();i++) {
            JSONObject row=rows.optJSONObject(i);
            if(row==null || row.optString("redirect_url").contains("/bangumi/")) continue;
            if(!row.has("owner") && row.optString("author").isEmpty()) row.put("author",author);
            Video video=Video.parse(row);
            if(video!=null && seen.add(video.bvid)) out.videos.add(video);
        }
        JSONObject paging=data.optJSONObject("page");
        int total=paging==null?expected:paging.optInt("total",expected);
        out.more=rows.length()>0 && (total>0?page*30L<total:rows.length()>=30);
        return out;
    }
}
