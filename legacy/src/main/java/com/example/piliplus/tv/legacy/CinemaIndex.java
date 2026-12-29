package com.example.piliplus.tv.legacy;

import java.util.*;
import org.json.*;
import okhttp3.HttpUrl;

final class CinemaIndex {
    static final String[] TYPES={"番剧","国创","纪录片","电影","剧集","综艺"};
    static final int[] IDS={1,4,3,2,5,7};

    static final class Option {
        final String label,value,sort;
        Option(String label,String value,String sort) {
            this.label=label; this.value=value; this.sort=sort;
        }
    }
    static final class Group {
        final String name,field;
        final List<Option> choices=new ArrayList<>();
        Group(String name,String field) { this.name=name; this.field=field; }
    }

    static List<Group> filters(JSONObject data) {
        List<Group> result=new ArrayList<>();
        JSONArray order=data.optJSONArray("order");
        Group orders=new Group("排序","order");
        if(order!=null) for(int i=0;i<order.length();i++) {
            JSONObject row=order.optJSONObject(i);
            if(row==null) continue;
            String field=row.optString("field").trim();
            if(!field.isEmpty()) orders.choices.add(new Option(Video.clean(row.optString("name","默认")),
                    field,row.optInt("sort")==1?"1":"0"));
        }
        if(!orders.choices.isEmpty()) result.add(orders);
        JSONArray groups=data.optJSONArray("filter");
        Set<String> used=new HashSet<>(Arrays.asList("order","sort","page","pagesize","season_type","type","st"));
        if(groups!=null) for(int i=0;i<groups.length();i++) {
            JSONObject row=groups.optJSONObject(i);
            if(row==null) continue;
            String field=row.optString("field");
            JSONArray options=row.optJSONArray("values");
            if(options==null || !field.matches("[a-zA-Z_][a-zA-Z0-9_]{0,48}") || !used.add(field)) continue;
            Group group=new Group(Video.clean(row.optString("name","筛选")),field);
            for(int j=0;j<options.length();j++) {
                JSONObject item=options.optJSONObject(j);
                if(item==null) continue;
                group.choices.add(new Option(Video.clean(item.optString("name","不限")),
                        item.optString("keyword","-1"),""));
            }
            if(!group.choices.isEmpty()) result.add(group);
        }
        return result;
    }

    final int type;
    final Map<String,Option> selected=new LinkedHashMap<>();
    CinemaIndex(int type) { this.type=type; }

    void choose(Group group,int index) {
        if(index==0 && !"order".equals(group.field)) selected.remove(group.field);
        else selected.put(group.field,group.choices.get(index));
    }

    int active(Group group) {
        Option current=selected.get(group.field);
        for(int i=0;i<group.choices.size();i++) {
            Option item=group.choices.get(i);
            if(current==null) {
                if("order".equals(group.field) && "3".equals(item.value) && "0".equals(item.sort)) return i;
            } else if(item.value.equals(current.value) && item.sort.equals(current.sort)) return i;
        }
        return 0;
    }

    String path(int page) {
        String id=String.valueOf(IDS[type]);
        Option order=selected.get("order");
        HttpUrl.Builder url=new HttpUrl.Builder().scheme("https").host("api.bilibili.com")
                .addQueryParameter("st",id).addQueryParameter("season_type",id).addQueryParameter("type","1")
                .addQueryParameter("order",order==null?"3":order.value).addQueryParameter("sort",order==null?"0":order.sort)
                .addQueryParameter("page",String.valueOf(page)).addQueryParameter("pagesize","21");
        for(Map.Entry<String,Option> p:selected.entrySet())
            if(!p.getKey().equals("order")) url.addQueryParameter(p.getKey(),p.getValue().value);
        return "season/index/result?"+url.build().encodedQuery();
    }

    String summary() {
        StringBuilder b=new StringBuilder();
        for(Option o:selected.values()) {
            if(b.length()>0) b.append(" · ");
            b.append(o.label);
        }
        return b.length()==0?"全部作品":b.toString();
    }

    static final class Results {
        final List<Bangumi.Slot> titles=new ArrayList<>();
        final boolean more;
        Results(JSONObject data) throws JSONException {
            JSONArray rows=data.optJSONArray("list");
            Set<Long> seen=new HashSet<>();
            if(rows!=null) for(int i=0;i<rows.length();i++) {
                JSONObject row=rows.optJSONObject(i);
                if(row==null) continue;
                long season=row.optLong("season_id");
                if(season<=0 || !seen.add(season)) continue;
                String badge=row.optString("badge","");
                titles.add(new Bangumi.Slot(new JSONObject().put("season_id",season)
                        .put("cover",row.optString("cover"))
                        .put("title",row.optString("title")).put("pub_index",row.optString("index_show"))
                        .put("pub_time",badge.isEmpty()?"":"["+badge+"]")));
            }
            more=!titles.isEmpty() && (data.optInt("has_next")==1 || data.optBoolean("has_next"));
        }
    }
}
