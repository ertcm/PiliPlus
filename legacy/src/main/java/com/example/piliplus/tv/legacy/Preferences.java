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
    static final String[] ORDER = {"播完暂停", "顺序播放", "单个循环", "列表循环"};
    int order() { return option("order", 0); }
    boolean advances() { return order() == 1 || order() == 3; }
    String autoLabel() { return "播完自动下一集    " + (advances() ? "开" : "关"); }
    static final String[] QUALITY = {"自动", "360P", "720P"};
    static final String[] LOAD = {"自动", "精简", "标准"};
    static final String[] MINIMUM = {"不限", "0.5 秒", "1 秒", "2 秒", "3 秒", "5 秒", "10 秒"};
    private static final int[] MINIMUM_MS = {0, 500, 1000, 2000, 3000, 5000, 10000};
    private static final int[] QN = {0, 16, 64};
    private final SharedPreferences db, draftDb;
    final LocalLog log;
    private final Records history = new Records(HISTORY, 100);
    private final Records stars = new Records(STARS, 500);
    final boolean slow;
    final int memory;
    final int sdk = Build.VERSION.SDK_INT;

    private boolean live;
    Preferences(Context context,boolean live) {
        this(context);
        this.live=live;
    }

    private String scoped(String key) {
        if(live) {
            if(key.equals("blockedWords") || key.equals("blockRepeat") || key.equals("blockColors") ||
                    key.equals("danmaku")) return "live."+key;
            for(CommentStyle.Option option:CommentStyle.Option.values())
                if(option.key.equals(key)) return "live."+key;
        }
        return key;
    }

    Preferences(Context context) {
        log = new LocalLog(context);
        db = context.getSharedPreferences("legacy", Context.MODE_PRIVATE);
        try {
            Transport.configure(new ProxySettings(option("proxyMode",0),db.getString("proxyAddress","")),option("ipv4Only",0)==1);
        } catch(IllegalArgumentException | ClassCastException invalid) {
            Transport.configure(new ProxySettings(0,""),false);
        }
        CommunityRoutes.preferSix=option("communityIPv6",0)==1;
        LibraryCache.capacity=option("cacheCapacity",0);
        Transport.retryPublic = option("retryPublic",1) == 1;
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

    Navigation navigation() {
        return new Navigation(db.getString("tabOrder",HomeSections.DEFAULT_ORDER),db.getInt("tabMask",0),
                db.getInt("tabStart",Shelf.RECOMMEND));
    }

    void saveNavigation(Navigation nav) {
        db.edit().putString("tabOrder",android.text.TextUtils.join(",",nav.order))
                .putInt("tabMask",nav.mask()).putInt("tabStart",nav.start).apply();
    }

    static final String[] BUFFER = {"自动","192 KB","384 KB","768 KB","1024 KB"};
    static final int[] SEEK_SECONDS = {5,10,15,30,60};
    static final int[] HIDE_MS = {2000,4200,6000,10000,15000};
    static final String[] UP_DOWN = {"播放菜单","选集","上一集 / 下一集","显示播放控件"};
    int option(String key, int fallback) {
        int value = db.getInt(scoped(key), fallback);
        int count = "loudMode".equals(key)?Loudness.MODES.length:
                "loudTarget".equals(key)?Loudness.TARGETS.length:
                "loudLimit".equals(key)?Loudness.LIMITS.length:
                "proxyMode".equals(key) ? ProxySettings.MODES.length :
                "cacheCapacity".equals(key) ? LibraryCache.CAPACITIES.length :
                "route".equals(key) ? StreamRoutes.OPTIONS.length :
                "readBuffer".equals(key) ? BUFFER.length :
                "diskCache".equals(key) ? LibraryCache.MODES.length :
                "seekSeconds".equals(key) ? SEEK_SECONDS.length :
                "hideMs".equals(key) ? HIDE_MS.length : "upDown".equals(key) ? UP_DOWN.length :
                "appearance".equals(key) ? Appearance.MODES.length :
                "fontScale".equals(key) ? Appearance.FONTS.length :
                "accent".equals(key) ? Appearance.SYSTEM+1 :
                "order".equals(key) ? ORDER.length : key.startsWith("segment.") ? SponsorBlock.MODES.length :
                "quality".equals(key) ? QUALITY.length : "load".equals(key) ? LOAD.length :
                "decoder".equals(key) ? SoftwarePlayer.MODES.length :
                "segmentLimit".equals(key) ? MINIMUM_MS.length : 2;
        return value >= 0 && value < count ? value : fallback;
    }
    int savedRate() { return PlaybackRate.valid(db.getInt("savedRate",100)); }
    int customColor() { return db.getInt("customColor",Appearance.SEEDS[Appearance.BROWN]) | 0xff000000; }

    UploadQueue queue() { return paused()?null:UploadQueue.decode(db.getString("uploadQueue",null)); }
    void queue(UploadQueue value) {
        if(value==null || paused()) db.edit().remove("uploadQueue").apply();
        else db.edit().putString("uploadQueue",value.encode()).apply();
    }

    boolean syncEnabled(Account.Login login) {
        return login!=null && login.uid>0 && login.writable() && db.getLong("syncProgressUid",0)==login.uid;
    }
    void syncOwner(long uid) {
        db.edit().putLong("syncProgressUid",uid).apply();
        ProgressSync.reset();
    }
    boolean paused() { return option("pauseRecords", 0) != 0; }
    void setProxy(ProxySettings route) {
        db.edit().putInt("proxyMode",route.mode).putString("proxyAddress",route.address).apply();
        Transport.configure(route,Transport.ipv4Only);
    }

    void set(String key, int value) {
        if("sponsor".equals(key) && value==0) CommunityRoutes.recent.clear();
        if (("sponsor".equals(key) && value == 0) || ("pauseRecords".equals(key) && value == 1))
            SponsorBlock.recent.clear();
        db.edit().putInt(scoped(key), value).apply();
        if("pauseRecords".equals(key) && value==1) { queue(null); ProgressSync.reset(); }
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
    CommentFilter filter() {
        List<String> words = new ArrayList<>();
        try {
            JSONArray list = new JSONArray(db.getString(scoped("blockedWords"),"[]"));
            for (int i=0; i<list.length() && words.size()<CommentFilter.LIMIT; i++)
                if (list.opt(i) instanceof String) CommentFilter.add(words,list.optString(i));
        } catch (JSONException ignored) {}
        return new CommentFilter(option("blockColors",0) == 1,option("blockRepeat",0) == 1,words);
    }

    void blockedWords(List<String> words) {
        db.edit().putString(scoped("blockedWords"),new JSONArray(words).toString()).apply();
    }

    boolean danmaku() { return option("danmaku", light() ? 0 : 1) != 0; }
    int commentOption(CommentStyle.Option option) {
        return option.valid(db.getInt(scoped(option.key), option.initial));
    }
    CommentStyle commentStyle() { return new CommentStyle(light(), this::commentOption); }
    void resetCommentStyle() {
        SharedPreferences.Editor change = db.edit();
        for (CommentStyle.Option option : CommentStyle.Option.values()) change.remove(scoped(option.key));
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

    private volatile CommunityEndpoint lastService=CommunityEndpoint.DEFAULT;

    CommunityEndpoint communityService() {
        CommunityEndpoint current=lastService;
        String base=db.getString("communityService",SponsorBlock.SERVER);
        if(!current.base.equals(base)) {
            current=CommunityEndpoint.parse(base);
            if(current==null) current=CommunityEndpoint.DEFAULT;
            lastService=current;
        }
        return current;
    }

    void communityService(CommunityEndpoint server) {
        db.edit().putString("communityService",server.base).apply();
        lastService=server;
        CommunityRoutes.recent.clear();
        SponsorBlock.recent.clear();
    }

    String communityUser() { return communityUser(communityService()); }
    String communityUser(CommunityEndpoint service) {
        String id = db.getString(service.userKey, null);
        if (!Community.validUser(id)) {
            id = java.util.UUID.randomUUID().toString().replace("-", "");
            db.edit().putString(service.userKey, id).apply();
        }
        return id;
    }

    void changeUser(String id) {
        if (!Community.validUser(id)) throw new IllegalArgumentException();
        db.edit().putString(communityService().userKey, id).apply();
    }

    List<SegmentDraft> drafts(DraftScope scope, Video video) {
        return SegmentDraft.decode(draftDb.getString(scope.key(video.key()), null));
    }

    boolean saveDrafts(DraftScope scope, Video video, List<SegmentDraft> drafts) {
        String key=scope.key(video.key());
        if (drafts.isEmpty()) {
            draftDb.edit().remove(key).apply();
        } else {
            if (!draftDb.contains(key) && scope.full(draftDb.getAll().keySet())) return false;
            draftDb.edit().putString(key, SegmentDraft.encode(drafts)).apply();
        }
        return true;
    }

    void clearDrafts(DraftScope scope) {
        SharedPreferences.Editor edit=draftDb.edit();
        for(String key:draftDb.getAll().keySet()) if(scope.owns(key)) edit.remove(key);
        edit.apply();
    }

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
            persist();
            return true;
        }

        private void persist() {
            snapshot = "[" + android.text.TextUtils.join(",", encoded) + "]";
            db.edit().putString(name, snapshot).apply();
        }

        int removeSelected(LocalLibrary selection) {
            load();
            int before = items.size();
            for (int i = before - 1; i >= 0; i--) {
                if (selection.checked.contains(selection.key(items.get(i)))) {
                    items.remove(i);
                    encoded.remove(i);
                }
            }
            if (before != items.size()) persist();
            return before - items.size();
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
        if (HISTORY.equals(name) && remove) {
            SponsorBlock.recent.clear();
            UploadQueue saved=queue();
            if(saved!=null && saved.current.key().equals(v.key())) queue(null);
        }
        return records(name).change(v, remove);
    }

    int removeSelected(LocalLibrary selection) {
        if (!selection.stars) {
            SponsorBlock.recent.clear();
            UploadQueue saved=queue();
            if(saved!=null && selection.checked.contains(saved.current.key())) queue(null);
        }
        return (selection.stars ? stars : history).removeSelected(selection);
    }

    void clear(String name) {
        if(HISTORY.equals(name)) queue(null);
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
