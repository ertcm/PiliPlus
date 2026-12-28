package com.example.piliplus.tv.legacy;

import org.json.*;
import org.junit.Test;
import java.util.List;
import okhttp3.HttpUrl;
import static org.junit.Assert.*;

public class CinemaIndexTest {
    @Test public void composeAndReset() throws Exception {
        CinemaIndex index=new CinemaIndex(1);
        JSONObject order=new JSONObject().put("field","2").put("sort","1").put("name","播放");
        JSONArray values=new JSONArray().put(new JSONObject().put("name","不限"))
                .put(new JSONObject().put("name","原创").put("keyword","1,2&x=7"));
        JSONObject group=new JSONObject().put("field","style_id").put("values",values);
        JSONObject data=new JSONObject().put("order",new JSONArray().put(order))
                .put("filter",new JSONArray().put(group).put(new JSONObject().put("values",values).put("field","page")));
        List<CinemaIndex.Group> groups=CinemaIndex.filters(data);
        assertEquals(2,groups.size());
        index.choose(groups.get(0),0);
        index.choose(groups.get(1),1);
        HttpUrl url=HttpUrl.get("https://api.bilibili.com/pgc/"+index.path(2));
        assertEquals("4",url.queryParameter("season_type"));
        assertEquals("2",url.queryParameter("page"));
        assertEquals("1,2&x=7",url.queryParameter("style_id"));
        assertNull(url.queryParameter("x"));
        assertEquals("1",url.queryParameter("sort"));
        assertEquals(1,index.active(groups.get(1)));
        index.choose(groups.get(1),0);
        assertFalse(index.path(1).contains("style_id"));
    }

    @Test public void validSeasonsAndLastPage() throws Exception {
        JSONObject entry=new JSONObject().put("season_id",55).put("title","片名");
        JSONObject data=new JSONObject().put("has_next",1).put("list",new JSONArray().put(entry).put(entry));
        CinemaIndex.Results page=new CinemaIndex.Results(data);
        assertTrue(page.more);
        assertEquals(1,page.titles.size());
        assertFalse(new CinemaIndex.Results(data.put("list",new JSONArray())).more);
    }
}
