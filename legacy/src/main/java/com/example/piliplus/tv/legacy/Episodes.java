package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONObject;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;

final class Episodes {
    enum End { STOP, HOLD, WAIT_FOCUS, REPEAT, NEXT }

    static End ending(boolean foreground, boolean focus, boolean stopAtEnd, boolean shortened, int order) {
        if (!foreground) return End.HOLD;
        if (stopAtEnd) return End.STOP;
        if (shortened || order == 0) return End.HOLD;
        if (!focus) return End.WAIT_FOCUS;
        if (order == 2) return End.REPEAT;
        return order == 1 || order == 3 ? End.NEXT : End.HOLD;
    }

    static int target(int current, int count, int delta, boolean loop) {
        if (current < 0 || current >= count || count < 2) return -1;
        int next = current + delta;
        if (next >= 0 && next < count) return next;
        return loop ? (next < 0 ? count - 1 : 0) : -1;
    }

    static int index(List<Video> list, Video current) {
        String key = current.key();
        for (int i = 0; i < list.size(); i++) {
            if (list.get(i).key().equals(key)) return i;
        }
        return -1;
    }

    static boolean previousPartNeeded(Video current, Video target, int delta) {
        return delta < 0 && current.episodeId == 0 && target.episodeId == 0
                && !current.bvid.equals(target.bvid);
    }

    static Video lastPart(Video target, List<Video> pages) {
        if (pages.isEmpty()) return target;
        Video last = pages.get(pages.size()-1);
        return target.bvid.equals(last.bvid) ? last : target;
    }

    // Expand the playing BV only. Each neighbouring BV loads its own parts on entry.
    static List<Video> flatten(Video current, List<Video> pages, JSONObject season) {
        JSONArray sections = season == null ? null : season.optJSONArray("sections");
        if (sections == null) return pages;
        List<Video> result = new ArrayList<>();
        HashSet<String> seen = new HashSet<>();
        for (int i = 0; i < sections.length(); i++) {
            JSONObject section = sections.optJSONObject(i);
            JSONArray items = section == null ? null : section.optJSONArray("episodes");
            if (items == null) continue;
            for (int j = 0; j < items.length(); j++) {
                JSONObject row = items.optJSONObject(j);
                if (row == null) continue;
                String bv = row.optString("bvid");
                if (!Video.validId(bv) || seen.contains(bv)) continue;
                if (bv.equals(current.bvid)) {
                    result.addAll(pages);
                } else {
                    JSONObject page = row.optJSONObject("page");
                    long cid = row.optLong("cid");
                    if (cid <= 0 && page != null) cid = page.optLong("cid");
                    long aid = row.optLong("aid");
                    if (cid <= 0 || aid <= 0) continue;
                    JSONObject arc = row.optJSONObject("arc");
                    String name = Video.clean(row.optString("title"));
                    result.add(new Video(bv, aid, cid, name.isEmpty() ? bv : name,
                            current.author, arc == null ? "" : arc.optString("pic"),
                            arc == null ? 0 : arc.optLong("pubdate"),
                            arc == null ? 0 : Video.seconds(arc.optString("duration")), 1, "", 0));
                }
                seen.add(bv);
            }
        }
        return seen.contains(current.bvid) ? result : pages;
    }
}
