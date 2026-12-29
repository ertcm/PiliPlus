package com.example.piliplus.tv.legacy;

import java.util.ArrayList;
import java.util.List;

import static com.example.piliplus.tv.legacy.Shelf.*;

/** Group only the available shelves. A rail highlight never changes the active shelf. */
final class HomeSections {
    static final int HOME = RECOMMEND, MINE = HISTORY;
    static final String DEFAULT_ORDER = "5,0,1,2,3,4,8,9,10,7,6";
    private final Navigation nav;
    final List<Integer> rail = new ArrayList<>();
    private final int[] last = new int[TITLES.length];

    HomeSections(Navigation nav) {
        this.nav = nav;
        for (int id : nav.tabs()) {
            int section = group(id);
            if (!rail.contains(section)) {
                rail.add(section);
                last[section] = id;
            }
        }
    }

    static int group(int tab) {
        return publicFeed(tab) ? HOME : tab == STARS ? MINE : tab;
    }

    static String name(int section) {
        if (section == HOME) return "首页";
        if (section == MINE) return "我的";
        if (section == OFFLINE) return "离线缓存";
        return TITLES[section];
    }

    void remember(int tab) {
        if (nav.visible(tab)) last[group(tab)] = tab;
    }

    int target(int section) { return last[section]; }

    List<Integer> tabs(int section) {
        List<Integer> result = new ArrayList<>();
        for (int i : nav.tabs()) if (group(i) == section) result.add(i);
        return result;
    }

    int neighbor(int tab, int step, boolean wrap) {
        List<Integer> row = tabs(group(tab));
        int index = row.indexOf(tab) + step;
        if (wrap && row.size() > 1) index = (index + row.size()) % row.size();
        return index < 0 || index >= row.size() ? tab : row.get(index);
    }

    /** Keep the editor's order identical to the rail and each section's tabs,
     * including when importing the previous flat list of all tabs. */
    static void groupOrder(Navigation nav) {
        List<Integer> ordered = new ArrayList<>();
        for (int id : nav.order) {
            if (ordered.contains(id)) continue;
            for (int item : nav.order) if (group(item) == group(id)) ordered.add(item);
        }
        nav.order.clear();
        nav.order.addAll(ordered);
    }

    static int sectionEdge(Navigation nav, int id, int direction) {
        int edge = nav.order.indexOf(id);
        while (edge + direction >= 0 && edge + direction < nav.order.size() &&
                group(nav.order.get(edge + direction)) == group(id)) edge += direction;
        return edge;
    }

    static void moveSection(Navigation nav, int id, int direction) {
        int first = sectionEdge(nav, id, -1);
        int after = sectionEdge(nav, id, 1) + 1;
        if (direction < 0 && first > 0) {
            int previous = sectionEdge(nav, nav.order.get(first - 1), -1);
            java.util.Collections.rotate(nav.order.subList(previous, after), after - first);
        } else if (direction > 0 && after < nav.order.size()) {
            int last = sectionEdge(nav, nav.order.get(after), 1);
            java.util.Collections.rotate(nav.order.subList(first, last + 1), first - after);
        }
    }

    static final int FEATURED = 5;
    private int slide;

    int offset(Shelf shelf) {
        return shelf.type == RECOMMEND && shelf.items.size() > FEATURED ? FEATURED : 0;
    }

    boolean showFeature(Shelf shelf, int columns) {
        return offset(shelf) != 0 && shelf.selected < FEATURED + columns;
    }

    int slide(Shelf shelf) {
        if (shelf.selected < offset(shelf)) slide = shelf.selected;
        return slide;
    }

    // Negative values refer to chrome, never indices into the underlying shelf.
    static final int HEADER = -1, RAIL = -2, MORE = -3;

    int horizontal(Shelf shelf, int columns, int step) {
        int first = offset(shelf), pos = shelf.selected;
        if (pos < first) return (pos + step + first) % first;
        int col = (pos - first) % columns;
        if (step < 0) return col == 0 ? RAIL : pos - 1;
        return col == columns - 1 || pos + 1 == shelf.items.size() ? pos : pos + 1;
    }

    int vertical(Shelf shelf, int columns, int delta) {
        int first = offset(shelf), pos = shelf.selected;
        if (pos < first) return delta < 0 ? HEADER : first;
        if (delta < 0) {
            if (pos < first + columns) return first == 0 ? HEADER : slide;
            return Math.max(first, pos + delta);
        }
        int end = shelf.items.size();
        if (pos - (pos - first) % columns + columns >= end) return shelf.end ? pos : MORE;
        return Math.min(end - 1, pos + delta);
    }
}
