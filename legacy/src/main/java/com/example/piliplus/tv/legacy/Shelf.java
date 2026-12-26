package com.example.piliplus.tv.legacy;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** Retain both the loaded page and last remote selection for each section. */
final class Shelf {
    static final int POPULAR = 0, RANK = 1, SEARCH = 2, STARS = 3, HISTORY = 4, SETTINGS = 5;
    static final String[] TITLES = {"热门", "排行榜", "搜索", "收藏", "观看记录", "设置"};
    final List<Video> items = new ArrayList<>();
    final int type;
    int selected, fetched;
    String query = "", error;
    boolean loading, slow, end, cached;
    Catalog task;
    Shelf(int type) { this.type = type; }

    boolean local() { return type == STARS || type == HISTORY; }
    boolean searchEmpty() { return type == SEARCH && query.length() == 0; }
    boolean needData() { return !local() && !searchEmpty() && fetched == 0 && !loading && error == null; }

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

    boolean publicFeed() { return type == POPULAR || type == RANK; }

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
        end = type == RANK || Video.validId(query) || items.size() == start || items.size() >= 480;
        if (page > 1 && items.size() != start) selected = start;
        fetched = page;
        error = null;
    }
}
