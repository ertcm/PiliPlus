package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import java.util.Arrays;
import java.util.List;
import static org.junit.Assert.*;

public class DiscoveryTest {
    private JSONObject video(String type) throws Exception {
        return new JSONObject().put("bvid","BV1xx411c7mD").put("goto",type).put("title","测试");
    }

    @Test public void authorSearchRequiresMatchingUid() throws Exception {
        JSONArray rows = new JSONArray().put(video("av").put("mid",123))
                .put(video("av").put("mid",456)).put(video("av"));
        assertEquals(1,Catalog.matchingAuthor(rows,123).size());
        assertTrue(Catalog.matchingAuthor(rows,0).isEmpty());
    }

    @Test public void tagsRemainInServerOrder() throws Exception {
        JSONObject tag = new JSONObject().put("tag_name"," 电影 ");
        assertEquals(Arrays.asList("电影","音乐"),Catalog.tagNames(new JSONArray()
                .put(tag).put(new JSONObject()).put(new JSONObject().put("tag_name","音乐")).put(tag)));
    }

    @Test public void parseSpaceDuration() throws Exception {
        Video v = Video.parse(video("av").put("length","10:25").put("created",12345));
        assertEquals(625,v.duration);
        assertEquals(12345,v.published);
    }

    @Test public void onlyOrdinaryVideos() throws Exception {
        JSONArray rows = new JSONArray().put(video("live")).put(video("av").put("ad_info",new JSONObject()))
                .put(video("av")).put(video("av").put("redirect_url","/bangumi/play/ep1"));
        assertEquals(1,Catalog.recommendations(rows).size());
    }

    @Test public void trendsPrioritizeTopAndRemoveDuplicates() throws Exception {
        JSONObject a = new JSONObject().put("keyword","猫");
        JSONObject b = new JSONObject().put("show_name","狗");
        assertEquals(Arrays.asList("猫","狗"),Catalog.trends(new JSONObject()
                .put("top_list",new JSONArray().put(a))
                .put("list",new JSONArray().put(b).put(a).put(new JSONObject()))));
    }

    @Test public void tabsRetainLoadedStateAndFiniteCollectionsStop() throws Exception {
        List<Video> videos = Catalog.recommendations(new JSONArray().put(video("av")));
        for (int type : new int[]{Shelf.RECOMMEND,Shelf.WEEKLY,Shelf.PRECIOUS}) {
            Shelf tab = new Shelf(type);
            assertTrue(tab.needData());
            tab.loaded(1,videos);
            assertFalse(tab.needData());
            assertEquals(type != Shelf.RECOMMEND,tab.end);
        }
    }
}
