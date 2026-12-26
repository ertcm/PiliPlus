package com.example.piliplus.tv.legacy;

import android.app.ActivityManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONException;

import java.util.ArrayList;
import java.util.List;

final class Preferences {
    static final String HISTORY = "history", STARS = "stars", SEARCHES = "searches";
    static final String[] QUALITY = {"自动", "360P", "720P"};
    static final String[] LOAD = {"自动", "精简", "标准"};
    static final String[] MINIMUM = {"不限", "0.5 秒", "1 秒", "2 秒", "3 秒", "5 秒", "10 秒"};
    private static final int[] MINIMUM_MS = {0, 500, 1000, 2000, 3000, 5000, 10000};
    private static final int[] QN = {0, 16, 64};
    private final SharedPreferences db, draftDb;
    private final Records history = new Records(HISTORY, 100);
    private final Records stars = new Records(STARS, 500);
    final boolean slow;
    final int memory;
    final int sdk = Build.VERSION.SDK_INT;

    Preferences(Context context) {
        db = context.getSharedPreferences("legacy", Context.MODE_PRIVATE);
        draftDb = context.getSharedPreferences("segment-drafts", Context.MODE_PRIVATE);
        ActivityManager am = (ActivityManager) context.getSystemService(Context.ACTIVITY_SERVICE);
        // Some old builds report a larger memory class than Dalvik actually grants.
        int heapMb = (int) (Runtime.getRuntime().maxMemory() / (1024 * 1024));
        memory = Math.max(1, Math.min(am == null ? 32 : am.getMemoryClass(), heapMb));
        slow = sdk < 19 || memory <= 64 || (sdk >= 19 && am != null && KitKat.isLowRam(am));
    }

    private static final class KitKat {
        @android.annotation.TargetApi(19)
        static boolean isLowRam(ActivityManager am) { return am.isLowRamDevice(); }
    }

    int option(String key, int fallback) {
        int value = db.getInt(key, fallback);
        int count = key.startsWith("segment.") ? SponsorBlock.MODES.length :
                "quality".equals(key) ? QUALITY.length : "load".equals(key) ? LOAD.length :
                "decoder".equals(key) ? SoftwarePlayer.MODES.length :
                "segmentLimit".equals(key) ? MINIMUM_MS.length : 2;
        return value >= 0 && value < count ? value : fallback;
    }
    boolean paused() { return option("pauseRecords", 0) != 0; }
    void set(String key, int value) {
        if (("sponsor".equals(key) && value == 0) || ("pauseRecords".equals(key) && value == 1))
            SponsorBlock.recent.clear();
        db.edit().putInt(key, value).apply();
    }
    boolean light() {
        int option = option("load", 0);
        return option == 0 ? slow : option == 1;
    }
    int qn() {
        int option = option("quality", 0);
        return option == 0 ? (light() || sdk < 21 ? 16 : 64) : QN[option];
    }
    int minimumMs() { return MINIMUM_MS[option("segmentLimit", 0)]; }
    boolean sponsor() { return option("sponsor", 1) != 0; }
    boolean danmaku() { return option("danmaku", light() ? 0 : 1) != 0; }
    int commentOption(CommentStyle.Option option) {
        return option.valid(db.getInt(option.key, option.initial));
    }
    CommentStyle commentStyle() { return new CommentStyle(light(), this::commentOption); }
    void resetCommentStyle() {
        SharedPreferences.Editor change = db.edit();
        for (CommentStyle.Option option : CommentStyle.Option.values()) change.remove(option.key);
        change.apply();
    }

    int[] modes() {
        int[] values = new int[SponsorBlock.KEYS.length];
        for (int i = 0; i < values.length; i++) {
            values[i] = sponsor() ? option("segment." + SponsorBlock.KEYS[i], SponsorBlock.ONCE) :
                    SponsorBlock.OFF;
        }
        return values;
    }

    String communityUser() {
        String id = db.getString("communityUser", null);
        if (!Community.validUser(id)) {
            id = java.util.UUID.randomUUID().toString().replace("-", "");
            db.edit().putString("communityUser", id).apply();
        }
        return id;
    }

    void changeUser(String id) {
        if (!Community.validUser(id)) throw new IllegalArgumentException();
        db.edit().putString("communityUser", id).apply();
    }

    List<SegmentDraft> drafts(Video video) {
        return SegmentDraft.decode(draftDb.getString(video.key(), null));
    }

    boolean saveDrafts(Video video, List<SegmentDraft> drafts) {
        if (drafts.isEmpty()) {
            draftDb.edit().remove(video.key()).apply();
        } else {
            if (!draftDb.contains(video.key()) && draftDb.getAll().size() >= 100) return false;
            draftDb.edit().putString(video.key(), SegmentDraft.encode(drafts)).apply();
        }
        return true;
    }

    void clearDrafts() { draftDb.edit().clear().apply(); }

    private JSONArray stored(String name) {
        try { return new JSONArray(db.getString(name, "[]")); }
        catch (JSONException e) { return new JSONArray(); }
    }

    // The player checkpoints every 15 seconds. Retain decoded entries while
    // the serialized value is unchanged and reuse unchanged JSON strings.
    private final class Records {
        final String name;
        final int capacity;
        private String snapshot;
        private final List<Video> items = new ArrayList<>();
        private final List<String> encoded = new ArrayList<>();

        Records(String name, int capacity) {
            this.name = name;
            this.capacity = capacity;
        }

        void load() {
            String raw = db.getString(name, "[]");
            if (raw.equals(snapshot)) return;
            snapshot = raw;
            items.clear();
            encoded.clear();
            try {
                JSONArray rows = new JSONArray(raw);
                for (int i = 0; i < rows.length() && items.size() < capacity; i++) {
                    Video v = Video.parse(rows.optJSONObject(i));
                    if (v == null) continue;
                    items.add(v);
                    encoded.add(v.json().toString());
                }
            } catch (JSONException ignored) {}
        }

        boolean change(Video v, boolean remove) {
            load();
            for (int i = items.size() - 1; i >= 0; i--) {
                Video old = items.get(i);
                if (v.bvid.equals(old.bvid) && (STARS.equals(name) || old.cid == v.cid)) {
                    items.remove(i);
                    encoded.remove(i);
                }
            }
            if (!remove) {
                if (items.size() >= capacity) {
                    if (STARS.equals(name)) return false;
                    items.remove(capacity - 1);
                    encoded.remove(capacity - 1);
                }
                items.add(0, v);
                encoded.add(0, v.json().toString());
            }
            snapshot = "[" + android.text.TextUtils.join(",", encoded) + "]";
            db.edit().putString(name, snapshot).apply();
            return true;
        }
    }

    private Records records(String name) { return STARS.equals(name) ? stars : history; }

    List<Video> videos(String name) {
        Records list = records(name);
        list.load();
        return new ArrayList<>(list.items);
    }

    Video find(String name, String bvid, long cid) {
        Records list = records(name);
        list.load();
        for (Video v : list.items) if (bvid.equals(v.bvid) && (cid == 0 || v.cid == cid)) return v;
        return null;
    }

    boolean save(String name, Video v, boolean remove) {
        if (HISTORY.equals(name) && paused() && !remove) return false;
        if (HISTORY.equals(name) && remove) SponsorBlock.recent.clear();
        return records(name).change(v, remove);
    }

    void clear(String name) {
        if (HISTORY.equals(name)) SponsorBlock.recent.clear();
        db.edit().remove(name).apply();
    }

    List<String> searches() {
        JSONArray a = stored(SEARCHES);
        List<String> list = new ArrayList<>();
        for (int i = 0; i < a.length(); i++) list.add(a.optString(i));
        return list;
    }

    void remember(String text) {
        if (paused()) return;
        JSONArray a = new JSONArray().put(text);
        for (String old : searches()) {
            if (a.length() >= 10) break;
            if (!text.equals(old)) a.put(old);
        }
        db.edit().putString(SEARCHES, a.toString()).apply();
    }
}
