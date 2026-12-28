package com.example.piliplus.tv.legacy;

import java.util.*;
import org.json.*;

final class LiveAreas {
    static final String URL="https://api.live.bilibili.com/room/v1/Area/getList?need_entrance=1&parent_id=0";
    final int parent,id;
    final String group,name;

    LiveAreas(int parent,int id,String group,String name) {
        this.parent=parent; this.id=id; this.group=group; this.name=name;
    }

    String key() { return parent+"/"+id; }

    static List<LiveAreas> fetch(Catalog c) throws Exception {
        JSONObject result=new JSONObject(new String(c.net.getPublic(URL,2097152,false),"UTF-8"));
        if(result.optInt("code",-1)!=0) throw new Transport.Failure("直播分区暂不可用");
        List<LiveAreas> areas=parse(result.getJSONArray("data"));
        if(areas.isEmpty()) throw new Transport.Failure("未获取到直播子分区");
        return areas;
    }

    static List<LiveAreas> parse(JSONArray data) {
        List<LiveAreas> areas=new ArrayList<>();
        Set<String> seen=new HashSet<>();
        for(int i=0;i<data.length();i++) {
            JSONObject category=data.optJSONObject(i);
            if(category==null) continue;
            int parent=category.optInt("id");
            String group=category.optString("name").trim();
            JSONArray rows=category.optJSONArray("list");
            if(parent<=0 || group.isEmpty() || rows==null) continue;
            for(int j=0;j<rows.length();j++) {
                JSONObject item=rows.optJSONObject(j);
                if(item==null || item.optInt("parent_id",parent)!=parent || item.isNull("name")) continue;
                LiveAreas entry=new LiveAreas(parent,item.optInt("id"),group,item.optString("name").trim());
                if(entry.id>0 && !entry.name.isEmpty() && seen.add(entry.key())) areas.add(entry);
            }
        }
        return areas;
    }

    static String encode(List<LiveAreas> entries) {
        JSONArray data=new JSONArray();
        for(LiveAreas a:entries) data.put(new JSONArray().put(a.parent).put(a.id).put(a.group).put(a.name));
        return data.toString();
    }

    static List<LiveAreas> decode(String raw) {
        List<LiveAreas> result=new ArrayList<>();
        Set<String> seen=new HashSet<>();
        try {
            JSONArray data=new JSONArray(raw);
            for(int i=0;i<data.length();i++) {
                JSONArray a=data.optJSONArray(i);
                if(a==null) continue;
                LiveAreas item=new LiveAreas(a.optInt(0),a.optInt(1),a.optString(2),a.optString(3));
                if(item.id>0 && item.parent>0 && !item.name.isEmpty() && !item.group.isEmpty() &&
                        seen.add(item.key())) result.add(item);
            }
        } catch(JSONException ignored) {}
        return result;
    }

    static String ownerKey(long uid) {
        if(uid<0) throw new IllegalArgumentException();
        return "pinned."+uid;
    }
}
