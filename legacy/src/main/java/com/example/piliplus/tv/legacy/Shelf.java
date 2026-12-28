package com.example.piliplus.tv.legacy;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** Retain both the loaded page and last remote selection for each section. */
final class Shelf {
    static final int RECOMMEND = 0, POPULAR = 1, RANK = 2, WEEKLY = 3, PRECIOUS = 4,
            SEARCH = 5, STARS = 6, HISTORY = 7, PGC = 8, LIVE = 9, OFFLINE = 10, SETTINGS = 11;
    static final String[] TITLES = {"推荐", "热门", "排行榜", "每周必看", "入站必刷", "搜索", "收藏", "观看记录", "番剧", "直播", "离线", "设置"};
    final List<Video> items = new ArrayList<>();
    final int type;
    int selected, fetched;
    int week;
    String query = "", error;
    boolean loading, slow, end, cached;
    Catalog task;
    Shelf(int type) { this.type = type; }

    boolean local() { return type == STARS || type == HISTORY; }
    boolean searchEmpty() { return type == SEARCH && query.length() == 0; }
    boolean needData() { return type!=OFFLINE && type!=LIVE && type!=PGC && type!=SETTINGS && !local() && !searchEmpty() && fetched == 0 && !loading && error == null; }

    boolean markSlow(Catalog request) {
        if (!loading || task != request) return false;
        slow = true;
        return true;
    }

    void retryIfSlow() {
        if (slow && loading) stop();
    }

    void stop() {
        if (task != null) task.net.cancel();
        task = null;
        loading = slow = false;
    }

    void replaceLocal(List<Video> records) {
        String old = selected < items.size() ? items.get(selected).key() : null;
        items.clear();
        items.addAll(records);
        for (int i = 0; i < items.size(); i++) if (items.get(i).key().equals(old)) selected = i;
        selected = Math.min(selected, Math.max(0, items.size() - 1));
        end = true;
        fetched = 1;
    }

    static boolean publicFeed(int type) { return type >= RECOMMEND && type <= PRECIOUS; }
    boolean publicFeed() { return publicFeed(type); }

    void preview(List<Video> data) {
        if (!publicFeed() || fetched != 0 || data.isEmpty()) return;
        loaded(1, data);
        cached = true;
    }

    void loaded(int page, List<Video> data) {
        if (page == 1) {
            cached = false;
            items.clear();
            selected = 0;
        }
        int start = items.size();
        Set<String> ids = new HashSet<>();
        for (Video item : items) ids.add(item.bvid);
        for (Video item : data) if (ids.add(item.bvid)) items.add(item);
        end = type == RANK || type == WEEKLY || type == PRECIOUS || Video.validId(query) || items.size() == start || items.size() >= 480;
        if (page > 1 && items.size() != start) selected = start;
        fetched = page;
        error = null;
    }
}
