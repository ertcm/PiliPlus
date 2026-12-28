package com.example.piliplus.tv.legacy;

import okhttp3.HttpUrl;
import java.util.List;

final class LiveRouting {
    static final int[] SECONDS={8,15,30,60};
    static final String[] LABELS={"8 秒","15 秒（默认）","30 秒","60 秒"};
    static int index(int value) { return value>=0 && value<SECONDS.length?value:1; }

    static String host(String url) {
        HttpUrl parsed=HttpUrl.parse(url);
        return parsed==null?"":parsed.host();
    }

    static int first(List<String> routes,String preferred) {
        if(preferred!=null && !preferred.isEmpty())
            for(int i=0;i<routes.size();i++) if(preferred.equals(host(routes.get(i)))) return i;
        return 0;
    }

    private int remaining;
    private int size;
    private int current;
    void begin(int count,int selected) {
        if(count<=0 || selected<0 || selected>=count) throw new IllegalArgumentException();
        size=count;
        remaining=count-1;
        current=selected;
    }
    int next() {
        if(remaining<=0) return -1;
        remaining--;
        current=(current+1)%size;
        return current;
    }
}
