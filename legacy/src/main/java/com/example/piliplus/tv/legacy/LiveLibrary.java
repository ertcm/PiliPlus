package com.example.piliplus.tv.legacy;

import android.content.SharedPreferences;
import java.util.*;
import org.json.*;

final class LiveLibrary {
    final List<Integer> order=new ArrayList<>();
    final Set<Integer> hidden=new HashSet<>();
    final List<Live> rooms=new ArrayList<>();

    static LiveLibrary load(SharedPreferences db) {
        return new LiveLibrary(db.getString("library","{}"));
    }

    LiveLibrary(String raw) {
        JSONObject state;
        try { state=new JSONObject(raw); } catch(JSONException ex) { state=new JSONObject(); }
        JSONArray areas=state.optJSONArray("areas");
        if(areas!=null) for(int n=0;n<areas.length();n++) {
            int id=areas.optInt(n);
            for(int i=0;i<Live.IDS.length;i++) {
                if(Math.abs(id)==Live.IDS[i] && !order.contains(i)) {
                    order.add(i);
                    if(id<0) hidden.add(i);
                }
            }
        }
        for(int i=0;i<Live.IDS.length;i++) if(!order.contains(i)) order.add(i);
        if(hidden.size()==order.size()) hidden.clear();
        JSONArray list=state.optJSONArray("rooms");
        if(list!=null) for(int n=0;n<list.length();n++) {
            JSONArray row=list.optJSONArray(n);
            if(row==null || row.optLong(0)<=0 || contains(row.optLong(0))) continue;
            rooms.add(new Live(row.optLong(0),row.optString(1)));
        }
    }

    String encode() {
        JSONArray areas=new JSONArray(), saved=new JSONArray();
        for(int i:order) areas.put(hidden.contains(i) ? -Live.IDS[i] : Live.IDS[i]);
        for(Live r:rooms) saved.put(new JSONArray().put(r.id).put(r.title));
        try { return new JSONObject().put("areas",areas).put("rooms",saved).toString(); }
        catch(JSONException e) { throw new IllegalStateException(e); }
    }

    void save(SharedPreferences db) { db.edit().putString("library",encode()).apply(); }

    List<Integer> visible() {
        List<Integer> visible=new ArrayList<>(order);
        visible.removeAll(hidden);
        return visible;
    }

    boolean toggleArea(int area) {
        if(hidden.remove(area)) return true;
        if(hidden.size()+1>=order.size()) return false;
        return hidden.add(area);
    }

    void move(int area,int index) {
        if(index<0 || index>=order.size() || !order.remove(Integer.valueOf(area))) return;
        order.add(index,area);
    }

    boolean contains(long id) {
        for(Live room:rooms) if(room.id==id) return true;
        return false;
    }

    boolean toggle(Live room) {
        for(int i=0;i<rooms.size();i++) if(rooms.get(i).id==room.id) {
            rooms.remove(i);
            return false;
        }
        rooms.add(0,room);
        return true;
    }
}
