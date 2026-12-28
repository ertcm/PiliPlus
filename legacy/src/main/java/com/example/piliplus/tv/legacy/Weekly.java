package com.example.piliplus.tv.legacy;

import java.util.*;
import org.json.JSONArray;
import org.json.JSONObject;

final class Weekly {
    static final int PAGE=20;
    final int number;
    final String label;

    private Weekly(int number,String name) {
        this.number=number;
        String prefix="第"+number+"期";
        label=name.isEmpty() ? prefix : name.contains(prefix) ? name : prefix+"    "+name;
    }

    static List<Weekly> parse(JSONArray data) {
        List<Weekly> result=new ArrayList<>();
        Set<Integer> seen=new HashSet<>();
        if(data!=null) for(int i=0;i<data.length();i++) {
            JSONObject item=data.optJSONObject(i);
            if(item==null) continue;
            int n=item.optInt("number");
            if(n<=0 || !seen.add(n)) continue;
            String name=Video.clean(item.optString("name"));
            result.add(new Weekly(n,name));
        }
        Collections.sort(result,(a,b)->b.number-a.number);
        return result;
    }

    static int index(List<Weekly> items,int number) {
        for(int i=0;i<items.size();i++) if(items.get(i).number==number) return i;
        return 0;
    }
}
