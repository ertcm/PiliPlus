package com.example.piliplus.tv.legacy;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class BangumiTest {
    @Test public void historyKeepsSeason() throws Exception {
        JSONObject e=new JSONObject().put("id",123).put("cid",44).put("bvid","BV17B2jz5EYC")
                .put("title","3").put("duration",1234000).put("badge","会员");
        Bangumi season=new Bangumi(new JSONObject().put("title","剧集").put("episodes",
                new JSONArray().put(e).put(e).put(new JSONObject())),91);
        assertEquals(1,season.episodes.size());
        Video v=Video.restore(season.episodes.get(0).progress(55000).json().toString());
        assertEquals(123,v.episodeId);
        assertEquals(91,v.seasonId);
        assertEquals(55000,v.position);
        assertEquals(1234,v.duration);
        assertTrue(v.label().contains("会员"));
        assertEquals(1,season.detail(v).episodes.size());
    }
    @Test public void todayAndRestrictions() throws Exception {
        Bangumi.Day day=new Bangumi.Day(new JSONObject().put("is_today",1).put("day_of_week",7)
                .put("episodes",new JSONArray().put(new JSONObject().put("season_id",90)).put(new JSONObject())));
        assertTrue(day.today);
        assertTrue(day.name.contains("周日"));
        assertEquals(1,day.slots.size());
        assertTrue(Bangumi.protectedMedia(new JSONObject().put("is_drm",1)));
        assertTrue(Bangumi.protectedMedia(new JSONObject().put("is_drm",true)));
        assertFalse(Bangumi.protectedMedia(null));
    }
}
