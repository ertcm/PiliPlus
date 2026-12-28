package com.example.piliplus.tv.legacy;

import java.util.*;
import org.json.*;

final class UploadQueue {
    final long mid;
    final String order;
    final int page;
    final List<Video> items;
    final Video current;
    final boolean more;

    UploadQueue(long mid,String order,int page,List<Video> list,Video current,boolean more) {
        this.mid=mid;
        this.order=order;
        this.page=page;
        this.current=current;
        this.more=more;
        items=new ArrayList<>();
        Set<String> seen=new HashSet<>();
        for(Video v:list) if(v!=null && v.episodeId==0 && seen.add(v.bvid)) items.add(v);
        if(mid<=0 || page<1 || page==Integer.MAX_VALUE || items.size()>30 || current.cid<=0 ||
                !seen.contains(current.bvid) || !("click".equals(order)||"pubdate".equals(order)))
            throw new IllegalArgumentException();
    }

    UploadQueue at(Video v) { return new UploadQueue(mid,order,page,items,v,more); }

    List<Video> expand(List<Video> pages) {
        List<Video> rows=new ArrayList<>();
        for(Video v:items) {
            if(v.bvid.equals(current.bvid)) rows.addAll(pages);
            else rows.add(v);
        }
        return rows;
    }

    String encode() {
        try {
            JSONArray list=new JSONArray();
            for(Video v:items) list.put(v.json().put("pic",""));
            return new JSONObject().put("mid",mid).put("page",page).put("order",order)
                    .put("list",list).put("current",current.json()).put("more",more).toString();
        } catch(JSONException e) { throw new IllegalStateException(e); }
    }

    static UploadQueue decode(String raw) {
        if(raw==null || raw.length()>131072) return null;
        try {
            JSONObject data=new JSONObject(raw);
            JSONArray list=data.getJSONArray("list");
            if(list.length()>30) return null;
            List<Video> items=new ArrayList<>();
            for(int i=0;i<list.length();i++) items.add(Video.parse(list.getJSONObject(i)));
            return new UploadQueue(data.getLong("mid"),data.getString("order"),data.getInt("page"),
                    items,Video.parse(data.getJSONObject("current")),data.getBoolean("more"));
        } catch(Exception invalid) { return null; }
    }
}
