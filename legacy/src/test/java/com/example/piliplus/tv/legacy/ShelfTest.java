package com.example.piliplus.tv.legacy;

import org.junit.Test;

import static org.junit.Assert.*;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;

public final class ShelfTest {
    @Test public void networkCompletionPreservesMenuSelectionOrClampsRemovedRows() {
        String[] old = {"选集", "画质", "弹幕设置  加载中", "空降助手  正在查询片段"};
        String[] result = {"选集", "画质", "弹幕设置  开启", "空降助手  1 个片段"};
        assertEquals(3, Tv.menuSelection(old, 3, result));
        assertEquals(1, Tv.menuSelection(old, 1, result));
        assertEquals(-1, Tv.menuSelection(old, -1, result));
        assertEquals(-1, Tv.menuSelection(old, 2, new String[0]));
        String[] marks = {"设置", "查询", "赞助 0:10"};
        String[] editable = {"设置", "查询", "标记", "草稿", "赞助 0:10"};
        assertEquals(4, Tv.menuSelection(marks, 2, editable));
        assertEquals(1, Tv.menuSelection(editable, 4, new String[]{"设置", "查询"}));
    }

    private static Video video(String id, int cid) {
        return new Video("BV123456789" + id, 5, cid, "小标题", "UP", "", 123, 1800, 1, "", 0);
    }

    @Test public void retryWaitsForASlowRequestAndOldTimerCannotAffectNewLoad() {
        Shelf list = new Shelf(Shelf.POPULAR);
        list.items.add(video("a", 1));
        Catalog first = list.task = new Catalog();
        list.loading = true;
        list.retryIfSlow();
        assertSame(first, list.task);
        assertTrue(list.markSlow(first));
        list.retryIfSlow();
        assertTrue(first.net.closed());
        assertNull(list.task);
        assertFalse(list.slow);
        assertFalse(list.loading);
        assertEquals(1, list.items.size());
        list.task = new Catalog();
        list.loading = true;
        assertFalse(list.markSlow(first));
        assertFalse(list.slow);
        list.stop();
    }

    @Test public void tabsRetainFocusUntilExplicitReload() {
        Shelf list = new Shelf(Shelf.POPULAR);
        Video a = video("a", 1), b = video("b", 2), c = video("c", 3);
        assertTrue(list.needData());
        list.loaded(1, Arrays.asList(a, b, b));
        assertEquals(2, list.items.size());
        list.selected = 1;
        assertFalse(list.needData());
        list.stop();
        assertEquals(1, list.selected);
        list.loaded(2, Arrays.asList(b, c));
        assertEquals(2, list.selected);
        list.loaded(3, Collections.singletonList(c));
        assertTrue(list.end);
        assertEquals(2, list.selected);
        list.loaded(1, Collections.singletonList(a));
        assertEquals(0, list.selected);
        assertEquals(1, list.items.size());
    }

    @Test public void historyTracksThePartWhenNewestPlaybackMovesToTheTop() {
        Shelf h = new Shelf(Shelf.HISTORY);
        Video first = video("a", 1), second = video("a", 2), other = video("b", 3);
        h.replaceLocal(Arrays.asList(first, second, other));
        h.selected = 1;
        h.replaceLocal(Arrays.asList(other, first, second));
        assertEquals(2, h.selected);
        h.replaceLocal(Collections.singletonList(other));
        assertEquals(0, h.selected);
        h.replaceLocal(Collections.emptyList());
        assertEquals(0, h.selected);
        assertFalse(h.needData());
    }

    @Test public void searchTextDurationsAndProgressRoundTrip() throws Exception {
        assertEquals("甲 & 乙", Video.clean("<em class=\"keyword\">甲</em> &amp; 乙"));
        assertEquals("1:01:01", Video.time(Video.seconds("61:01")));
        assertEquals(7500, Video.seconds("2:05:00"));
        for (String bad : new String[]{"", "10:", "4:66", "1:1:2:3", "-100", "999999999", null})
            assertEquals(0, Video.seconds(bad));
        assertNull(Video.restore("{broken"));
        Video restored = Video.restore(video("x", 12).progress(23456).json().toString());
        assertNotNull(restored);
        assertEquals(23456, restored.position);
        assertEquals(12, restored.cid);
        List<Video> parts = restored.parts(new JSONArray()
                .put(new JSONObject().put("cid", 0))
                .put(new JSONObject().put("cid", 14).put("duration", 11).put("part", "新分集")));
        assertEquals(1, parts.size());
        assertEquals(0, parts.get(0).position);
        assertEquals("P2  新分集", parts.get(0).label());
    }

    @Test public void longPressAcceleratesOnlyOnLongVideos() {
        assertEquals(10000, PlaybackActivity.seekStep(0, 10000000));
        assertEquals(20000, PlaybackActivity.seekStep(1400, 10000000));
        assertEquals(180000, PlaybackActivity.seekStep(4100, 10000000));
        assertEquals(45000, PlaybackActivity.seekStep(4100, 60000));
    }
}
