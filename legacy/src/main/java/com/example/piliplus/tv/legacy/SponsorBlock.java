package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** Per-part playback state. All positions after parsing are milliseconds. */
final class SponsorBlock {
    static final String SERVER = "https://bsb.prts.cc";
    static final int ALWAYS = 0, ONCE = 1, MANUAL = 2, MARK = 3, OFF = 4;
    static final String[] MODES = {"总是跳过", "跳过一次", "手动跳过", "仅显示", "禁用"};
    static final String[] KEYS = {"sponsor", "selfpromo", "exclusive_access", "interaction",
        "poi_highlight", "intro", "outro", "preview", "padding", "filler", "music_offtopic", "jumpscare"};
    static final String[] LABELS = {"赞助", "自我推广", "品牌合作", "互动提醒",
        "精彩时刻", "开场动画", "片尾", "预览", "填充内容", "离题", "非音乐", "惊吓"};
    static final int[] COLORS = {0xff41db6a, 0xffead742, 0xff008a5c, 0xffcc55ff, 0xffff3684,
        0xff38dcf9, 0xff547bff, 0xff1d99da, 0xff9d9d9d, 0xff9863ff, 0xffff9900, 0xffe53935};
    private static final int MAX_MARKS = 256;

    // Only the most recent public reply, in RAM, while history is enabled.
    // Never share playback state (undo, manual mutes, "once") between players.
    static final class Recent {
        private String key;
        private long saved;
        private List<Segment> snapshot;

        void clear() {
            key = null;
            snapshot = null;
        }

        void remember(String part, List<Segment> rows, long now) {
            if (rows.isEmpty()) { clear(); return; }
            key = part;
            saved = now;
            snapshot = Collections.unmodifiableList(new ArrayList<>(rows));
        }

        List<Segment> get(String part, long now) {
            if (!part.equals(key) || now < saved || now - saved >= 300000L) {
                clear();
                return null;
            }
            return snapshot;
        }
    }

    static final Recent recent = new Recent();

    static final class Segment {
        final int start, end, category;
        final String action, id;

        Segment(int start, int end, int category, String action, String id) {
            this.start = start;
            this.end = end;
            this.category = category;
            this.action = action;
            this.id = id;
        }

        String name() { return LABELS[category]; }
        boolean skip() { return "skip".equals(action); }
        boolean mute() { return "mute".equals(action); }
        boolean contains(int time) { return start <= time && time < end; }
        boolean validFor(int duration) {
            return duration > 0 && start < duration && end <= duration + 1500L;
        }
    }

    static List<Segment> parse(JSONArray rows, long cid) {
        Set<String> ids = new HashSet<>();
        List<Segment> marks = new ArrayList<>();
        for (int i = 0; i < rows.length() && marks.size() < MAX_MARKS; i++) {
            JSONObject row = rows.optJSONObject(i);
            if (row == null || (!row.isNull("cid") && !String.valueOf(cid).equals(row.optString("cid")))) continue;
            JSONArray time = row.optJSONArray("segment");
            if (time == null || time.length() != 2) continue;
            int category = -1;
            for (int k = 0; k < KEYS.length; k++) {
                if (KEYS[k].equals(row.optString("category"))) category = k;
            }
            if (category < 0) continue;
            double from = time.optDouble(0), to = time.optDouble(1);
            if (!(from >= 0 && to >= from && to <= Integer.MAX_VALUE / 1000.0)) continue;
            int start = (int) Math.round(from * 1000), end = (int) Math.round(to * 1000);
            String action = row.optString("actionType", "skip");
            if (!("skip".equals(action) || "mute".equals(action) ||
                    "poi".equals(action) || "full".equals(action))) continue;
            // Highlights and whole-video tags are informational even if
            // an old server omits actionType or returns a skip action.
            if ("poi_highlight".equals(KEYS[category])) action = "poi";
            if ("exclusive_access".equals(KEYS[category])) action = "full";
            if ("poi".equals(action)) end = start;
            if (end == start && !"poi".equals(action) && !"full".equals(action)) continue;
            String id = row.optString("UUID", "").trim();
            if (id.length() > 128) continue;
            if (id.length() == 0) id = category + "/" + action + "/" + start + "/" + end;
            if (ids.add(id)) marks.add(new Segment(start, end, category, action, id));
        }
        Collections.sort(marks, new Comparator<Segment>() {
            @Override public int compare(Segment a, Segment b) { return a.start - b.start; }
        });
        return marks;
    }

    final List<Segment> marks;
    private final Set<String> played = new HashSet<>();
    private final int[] modes;
    private int minimum;
    private int undoStart = -1, undoEnd, suppressedUntil = -1;
    private final Set<String> muted = new HashSet<>();

    SponsorBlock(List<Segment> marks, int[] modes) { this(marks, modes, 0); }

    SponsorBlock(List<Segment> marks, int[] modes, int minimum) {
        this.marks = new ArrayList<>(marks);
        this.modes = modes.clone();
        this.minimum = minimum;
    }

    // Only refresh an existing instance for the same video part. A new
    // CID always gets a separate instance. Bound remembered IDs to the reply.
    void replaceMarks(List<Segment> result) {
        if (result == marks) return;
        marks.clear();
        marks.addAll(result);
        Set<String> ids = new HashSet<>();
        for (Segment s : marks) ids.add(s.id);
        played.retainAll(ids);
        muted.retainAll(ids);
    }

    // Keep one-time playback, undo and resume state while editing a rule.
    // A manual mute must never leak into a disabled or differently handled rule.
    void configure(int[] rules, int minimumMs) {
        if (rules.length != modes.length) throw new IllegalArgumentException();
        for (Segment s : marks) {
            if (s.mute() && (rules[s.category] != modes[s.category] || s.end - s.start < minimumMs))
                muted.remove(s.id);
        }
        System.arraycopy(rules, 0, modes, 0, modes.length);
        minimum = minimumMs;
    }

    int mode(Segment segment) {
        if ((segment.skip() || segment.mute()) && segment.end - segment.start < minimum) return OFF;
        return modes[segment.category];
    }

    int visibleCount(int duration) {
        int count = 0;
        for (Segment item : marks)
            if (mode(item) != OFF && item.validFor(duration)) count++;
        return count;
    }

    private boolean auto(Segment segment) {
        int mode = mode(segment);
        return mode == ALWAYS || (mode == ONCE && !played.contains(segment.id));
    }

    /** The decoder may land slightly before the requested keyframe. Don't seek in a loop. */
    Segment at(int time, int duration, boolean automatic) {
        if (time < suppressedUntil || duration <= 0) return null;
        suppressedUntil = -1;
        for (Segment s : marks) {
            if (s.start > time) break;
            if (!s.contains(time) || !s.validFor(duration) || s.end - time < 250) continue;
            if (s.mute() && !automatic && mode(s) == MANUAL) return s;
            if (!s.skip()) continue;
            if (automatic ? auto(s) : mode(s) == MANUAL) return s;
        }
        return null;
    }

    int skip(Segment first, int position, int duration) {
        undoStart = Math.max(0, Math.min(first.start, position));
        undoEnd = first.end;
        played.add(first.id);
        for (Segment next : marks) {
            if (next.start > undoEnd) break;
            if (next.skip() && next.end > first.start && next.validFor(duration) && auto(next)) {
                undoEnd = Math.max(undoEnd, next.end);
                played.add(next.id);
            }
        }
        suppressedUntil = undoEnd;
        return Math.min(duration, undoEnd);
    }

    int undo() {
        int target = undoStart;
        if (target >= 0) suppressedUntil = undoEnd;
        undoStart = -1;
        return target;
    }

    /** An explicit remote-control seek is a fresh visit for "always" rules. */
    void onSeek() {
        muted.clear();
        suppressedUntil = -1;
        undoStart = -1;
    }

    void watchThrough(int end) {
        suppressedUntil = Math.max(suppressedUntil, end);
    }

    int watchUntil(int at) {
        return at < suppressedUntil ? suppressedUntil : 0;
    }

    boolean manualMute(Segment segment) { return muted.contains(segment.id); }

    void toggleMute(Segment segment) {
        if (segment.mute() && mode(segment) == MANUAL && !muted.remove(segment.id))
            muted.add(segment.id);
    }

    boolean muteAt(int time, int duration) {
        if (time < suppressedUntil) return false;
        boolean active = false;
        for (Segment s : marks) {
            if (!s.mute()) continue;
            if (!s.contains(time) || !s.validFor(duration) || mode(s) >= MARK) {
                muted.remove(s.id);
            } else if (auto(s) || muted.contains(s.id)) {
                muted.add(s.id);
                played.add(s.id);
                active = true;
            }
        }
        return active;
    }
}
