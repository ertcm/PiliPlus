package com.example.piliplus.tv.legacy;

import org.json.JSONObject;
import org.junit.Test;
import java.util.Arrays;
import static org.junit.Assert.*;
import static com.example.piliplus.tv.legacy.Shelf.*;

public class HomeSectionsTest {
    private final HomeSections sections = new HomeSections(new Navigation(HomeSections.DEFAULT_ORDER, 0, RECOMMEND));

    @Test public void groupedTabsRestoreTheirLastSelection() {
        assertEquals(Arrays.asList(SEARCH, HomeSections.HOME, PGC, LIVE, OFFLINE, HomeSections.MINE, SETTINGS),
                sections.rail);
        assertEquals(HISTORY, sections.target(HomeSections.MINE));
        sections.remember(STARS);
        sections.remember(WEEKLY);
        assertEquals(STARS, sections.target(HomeSections.MINE));
        assertEquals(WEEKLY, sections.target(HomeSections.HOME));
        assertEquals(RECOMMEND, sections.neighbor(RECOMMEND, -1, false));
        assertEquals(PRECIOUS, sections.neighbor(RECOMMEND, -1, true));
        assertEquals(STARS, sections.neighbor(HISTORY, 1, false));
        assertEquals(HISTORY, sections.neighbor(STARS, 1, true));
    }

    @Test public void hiddenGroupsAndReorderedTabsDoNotLeakBack() {
        Navigation nav = new Navigation("6,3,4,1,0,7", (1<<HISTORY)|(1<<RECOMMEND)|(1<<PGC), STARS);
        HomeSections custom = new HomeSections(nav);
        assertEquals(Arrays.asList(HomeSections.MINE, HomeSections.HOME, SEARCH, LIVE, OFFLINE, SETTINGS),
                custom.rail);
        assertEquals(STARS, custom.target(HomeSections.MINE));
        assertEquals(STARS, custom.neighbor(STARS, -1, true));
        assertEquals(WEEKLY, custom.target(HomeSections.HOME));
        assertEquals(Arrays.asList(WEEKLY, PRECIOUS, POPULAR, RANK), custom.tabs(HomeSections.HOME));
        assertEquals(Arrays.asList(SEARCH, SETTINGS),
                new HomeSections(new Navigation("", -1, -1)).rail);
    }

    @Test public void migratingAndMovingWholeSectionsKeepsTheTabOrder() {
        Navigation nav = new Navigation("2,5,7,1,6,4,3,0,8,9,10", 1<<RANK, POPULAR);
        HomeSections.groupOrder(nav);
        assertEquals(Arrays.asList(2,1,4,3,0,5,7,6,8,9,10), nav.order);
        HomeSections.moveSection(nav, POPULAR, 1);
        HomeSections.moveSection(nav, HISTORY, -1);
        assertEquals(Arrays.asList(5,7,6,2,1,4,3,0,8,9,10), nav.order);
        assertEquals(POPULAR, nav.start);
        assertFalse(nav.visible(RANK));
        HomeSections.moveSection(nav, OFFLINE, 1);
        HomeSections.moveSection(nav, SEARCH, -1);
        assertEquals(Arrays.asList(5,7,6,2,1,4,3,0,8,9,10), nav.order);
    }

    private Shelf feed(int count) {
        Shelf result = new Shelf(RECOMMEND);
        for (int i=0; i<count; i++) result.items.add(null);
        return result;
    }

    @Test public void downFromAnySlideStartsAfterTheLastSlideAndUpReturnsToIt() {
        for (int cols : new int[]{3,4}) {
            Shelf shelf = feed(21);
            for (int i=0; i<5; i++) {
                shelf.selected = i;
                assertEquals(i, sections.slide(shelf));
                assertEquals((i+1)%5, sections.horizontal(shelf, cols, 1));
                assertEquals((i+4)%5, sections.horizontal(shelf, cols, -1));
                assertEquals(HomeSections.HEADER, sections.vertical(shelf, cols, -cols));
                shelf.selected = sections.vertical(shelf, cols, cols);
                assertEquals(5, shelf.selected);
                assertTrue(sections.showFeature(shelf, cols));
                assertEquals(i, sections.vertical(shelf, cols, -cols));
                assertEquals(HomeSections.RAIL, sections.horizontal(shelf, cols, -1));
                shelf.selected = sections.vertical(shelf, cols, cols);
                assertFalse(sections.showFeature(shelf, cols));
                assertEquals(5, sections.vertical(shelf, cols, -cols));
            }
        }
    }

    @Test public void shortFeedAndPaginationStayReachable() {
        Shelf shelf = feed(5);
        assertEquals(0, sections.offset(shelf));
        assertEquals(HomeSections.HEADER, sections.vertical(shelf,4,-4));
        shelf.selected = 3;
        assertEquals(4, sections.vertical(shelf,4,4));
        shelf.selected = 4;
        assertEquals(HomeSections.MORE, sections.vertical(shelf,4,4));
        shelf.end = true;
        assertEquals(4, sections.vertical(shelf,4,4));
    }

    @Test public void liveAndSeriesTilesKeepTheSourceIdAndCover() throws Exception {
        JSONObject row = new JSONObject().put("roomid",523).put("uname","频道")
                .put("title","直播").put("user_cover","//i0.hdslb.com/live.png");
        Live room = Live.parseRooms(new org.json.JSONArray().put(row)).get(0);
        assertEquals(523,room.id);
        assertEquals("频道    直播",room.title);
        assertEquals("//i0.hdslb.com/live.png",room.cover);
        row.put("season_id",624).put("cover","//i0.hdslb.com/show.png")
                .put("title","剧集").put("index_show","连载中");
        CinemaIndex.Results index = new CinemaIndex.Results(
                new JSONObject().put("list",new org.json.JSONArray().put(row)));
        Bangumi.Slot slot = index.titles.get(0);
        assertEquals(624,slot.season);
        assertEquals("剧集",slot.title);
        assertEquals("连载中",slot.subtitle);
        assertEquals("//i0.hdslb.com/show.png",slot.image);
    }

    @Test public void actualPlayCountsSurviveLocalStorage() throws Exception {
        JSONObject item = new JSONObject().put("bvid","BV1234567890");
        assertEquals("", Video.parse(item).viewCount());
        item.put("stat",new JSONObject().put("view",0));
        assertEquals("0", Video.parse(item).viewCount());
        item.put("stat",new JSONObject().put("view",1245876));
        Video video = Video.parse(item);
        assertEquals("124.5万", video.viewCount());
        assertEquals(video.views, Video.parse(video.json()).views);
        item.remove("stat");
        item.put("cnt_info",new JSONObject().put("play",236000000));
        assertEquals("2.3亿", Video.parse(item).viewCount());
    }
}
