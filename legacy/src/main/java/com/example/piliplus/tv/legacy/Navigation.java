package com.example.piliplus.tv.legacy;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

import static com.example.piliplus.tv.legacy.Shelf.*;

final class Navigation {
    final List<Integer> order = new ArrayList<>();
    private int hidden;
    int start;

    Navigation(String raw, int mask, int initial) {
        for (String field : raw.split(",")) {
            try {
                int id = Integer.parseInt(field);
                if (id >= 0 && id < SETTINGS && !order.contains(id)) order.add(id);
            } catch (NumberFormatException ignored) {}
        }
        for (int id = 0; id < SETTINGS; id++) if (!order.contains(id)) order.add(id);
        hidden = mask & ((1<<SETTINGS)-1) & ~(1<<SEARCH);
        start = initial >= 0 && initial < SETTINGS && visible(initial) ? initial : first();
    }

    boolean visible(int id) { return (hidden & (1<<id)) == 0; }
    int mask() { return hidden; }
    private int first() {
        for (int id : order) if (visible(id)) return id;
        return SEARCH;
    }

    boolean toggle(int id) {
        if (id == SEARCH || id < 0 || id >= SETTINGS) return false;
        hidden ^= 1<<id;
        if (!visible(start)) start = first();
        return true;
    }

    void setStart(int id) {
        if (id < 0 || id >= SETTINGS) return;
        hidden &= ~(1<<id);
        start = id;
    }

    void move(int id,int delta) {
        int at = order.indexOf(id);
        int next = at+delta;
        if (at >= 0 && next >= 0 && next < order.size()) Collections.swap(order,at,next);
    }

    List<Integer> tabs() {
        List<Integer> result = new ArrayList<>();
        for (int id : order) if (visible(id)) result.add(id);
        result.add(SETTINGS);
        return result;
    }

    int neighbor(int current,int step,boolean wrap) {
        List<Integer> shown = tabs();
        int next = shown.indexOf(current)+step;
        if (wrap) return shown.get((next+shown.size())%shown.size());
        return next >= 0 && next < shown.size() ? shown.get(next) : current;
    }
}
