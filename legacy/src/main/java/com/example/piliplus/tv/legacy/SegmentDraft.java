package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** Local time is in milliseconds; only API requests use seconds. */
final class SegmentDraft {
    static final int SKIP = 0, MUTE = 1, FULL = 2, POINT = 3;
    static final String[] ACTIONS = {"skip", "mute", "full", "poi"};
    static final String[] LABELS = {"跳过", "静音", "整个视频", "精彩时刻"};
    private static final int[][] ALLOWED = {
            {SKIP, MUTE, FULL}, {SKIP, MUTE, FULL}, {FULL}, {SKIP, MUTE}, {POINT},
            {SKIP, MUTE}, {SKIP, MUTE}, {SKIP, MUTE}, {SKIP}, {SKIP, MUTE}, {SKIP}, {MUTE}
    };
    static final int MAX = 12;
    int start, end, category, action;

    SegmentDraft(int at) { start = end = at; }

    int[] allowed() { return ALLOWED[category]; }

    boolean allows(int value) {
        for (int option : allowed()) if (option == value) return true;
        return false;
    }

    void classify(int index) {
        category = index;
        if (!allows(action)) action = allowed()[0];
    }

    boolean interval() { return action == SKIP || action == MUTE; }

    void set(boolean first, long at, int duration) {
        int time = (int) Math.max(0, Math.min(at, duration));
        if (first) start = time;
        else end = time;
        end = Math.max(start, end);
    }

    String issue(int duration) {
        if (duration <= 0) return "请等视频加载完成";
        if (!allows(action)) return "分类与处理方式不匹配";
        if (action == FULL) return null;
        if (start < 0 || start >= duration || (interval() && end > duration)) return "时间超出视频范围";
        if (interval() && end <= start) return "请标记晚于起点的终点";
        return null;
    }

    static String time(int ms) {
        return Video.time(ms / 1000) + String.format(Locale.US, ".%03d", ms % 1000);
    }

    String label() {
        return SponsorBlock.LABELS[category] + " · " + LABELS[action] +
                (action == FULL ? "" : "   " + time(start) +
                        (interval() ? " – " + (end > start ? time(end) : "待标记") : ""));
    }

    static String encode(List<SegmentDraft> drafts) {
        JSONArray entries = new JSONArray();
        for (SegmentDraft d : drafts) {
            entries.put(new JSONArray().put(d.start).put(d.end)
                    .put(SponsorBlock.KEYS[d.category]).put(ACTIONS[d.action]));
        }
        return entries.toString();
    }

    static List<SegmentDraft> decode(String raw) {
        List<SegmentDraft> result = new ArrayList<>();
        if (raw == null || raw.length() > 8192) return result;
        try {
            JSONArray entries = new JSONArray(raw);
            for (int i = 0; i < entries.length() && result.size() < MAX; i++) {
                JSONArray row = entries.optJSONArray(i);
                if (row == null || row.length() != 4) continue;
                int start = row.optInt(0, -1), end = row.optInt(1, -1);
                if (start < 0 || end < start) continue;
                int category = index(SponsorBlock.KEYS, row.optString(2));
                int action = index(ACTIONS, row.optString(3));
                if (category < 0 || action < 0) continue;
                SegmentDraft draft = new SegmentDraft(start);
                draft.end = end;
                draft.category = category;
                if (!draft.allows(action)) continue;
                draft.action = action;
                result.add(draft);
            }
        } catch (JSONException ignored) {}
        return result;
    }

    private static int index(String[] keys, String value) {
        for (int i = 0; i < keys.length; i++) if (keys[i].equals(value)) return i;
        return -1;
    }

    JSONObject submission(Video video, int duration, String user, String version) throws JSONException {
        if (issue(duration) != null || !Video.validId(video.bvid) || video.cid <= 0 ||
                !Community.validUser(user)) throw new IllegalArgumentException();
        int from = action == FULL ? 0 : start;
        int to = interval() ? end : from;
        JSONObject segment = new JSONObject().put("category", SponsorBlock.KEYS[category])
                .put("actionType", ACTIONS[action])
                .put("segment", new JSONArray().put(from / 1000.0).put(to / 1000.0));
        return new JSONObject().put("videoID", video.bvid).put("cid", String.valueOf(video.cid))
                .put("userID", user).put("userAgent", "PiliPlus/" + version)
                .put("videoDuration", duration / 1000.0).put("segments", new JSONArray().put(segment));
    }
}
