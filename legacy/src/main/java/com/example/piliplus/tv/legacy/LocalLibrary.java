package com.example.piliplus.tv.legacy;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

final class LocalLibrary {
    static List<Video> filter(List<Video> source, String query) {
        String term = query.trim().toLowerCase(Locale.ROOT);
        if (term.isEmpty()) return source;
        List<Video> rows = new ArrayList<>();
        for (Video v : source) {
            if (v.title.toLowerCase(Locale.ROOT).contains(term) ||
                    v.author.toLowerCase(Locale.ROOT).contains(term) ||
                    v.part.toLowerCase(Locale.ROOT).contains(term) ||
                    v.bvid.toLowerCase(Locale.ROOT).contains(term)) rows.add(v);
        }
        return rows;
    }

    final List<Video> rows;
    final Set<String> checked = new HashSet<>();
    final boolean stars;

    LocalLibrary(List<Video> source, boolean favorites) {
        rows = new ArrayList<>(source);
        stars = favorites;
    }

    String key(Video v) { return stars ? v.bvid : v.key(); }

    void toggle(int index) {
        String key = key(rows.get(index));
        if (!checked.remove(key)) checked.add(key);
    }

    void all() {
        if (checked.size() == rows.size()) checked.clear();
        else for (Video v : rows) checked.add(key(v));
    }

    String[] choices() {
        String[] labels = new String[rows.size()+2];
        labels[0] = "确认移除所选    " + checked.size() + " / " + rows.size();
        labels[1] = checked.size() == rows.size() ? "取消全选" : "全选当前列表";
        for (int i = 0; i < rows.size(); i++) {
            Video video = rows.get(i);
            labels[i+2] = (checked.contains(key(video)) ? "☑  " : "□  ") +
                    (video.part.isEmpty() ? "" : "P" + video.page + "  ") + video.title;
        }
        return labels;
    }
}
