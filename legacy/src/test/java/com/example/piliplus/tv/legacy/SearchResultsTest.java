package com.example.piliplus.tv.legacy;

import org.junit.Test;
import org.json.*;
import static org.junit.Assert.*;

public class SearchResultsTest {
    @Test public void distinctIdentityByCategory() throws Exception {
        JSONObject hit=new JSONObject().put("mid",34359738368L).put("season_id",12).put("roomid",43)
                .put("uname","<em>up</em>").put("title","<em>test</em>").put("season_type_name","番剧");
        JSONObject data=new JSONObject().put("numPages",2).put("result",new JSONArray().put(hit).put(hit).put(JSONObject.NULL));
        SearchResults users=new SearchResults(data,SearchResults.Type.USER,1);
        assertEquals(1,users.rows.size());
        assertEquals(34359738368L,users.rows.get(0).id);
        assertEquals("up",users.rows.get(0).title);
        assertTrue(users.more);
        SearchResults live=new SearchResults(data,SearchResults.Type.LIVE,2);
        assertEquals(43,live.rows.get(0).id);
        assertTrue(live.rows.get(0).caption.contains("up"));
        assertFalse(live.more);
        for(SearchResults.Type type:new SearchResults.Type[]{SearchResults.Type.BANGUMI,SearchResults.Type.FILM}) {
            SearchResults media=new SearchResults(data,type,1);
            assertEquals(12,media.rows.get(0).id);
            assertEquals("test",media.rows.get(0).title);
        }
    }

    @Test public void invalidRowsDoNotOpenOtherKinds() throws Exception {
        JSONObject data=new JSONObject().put("numResults",21).put("result",new JSONArray()
                .put(new JSONObject().put("title","a").put("mid",1)));
        SearchResults filtered=new SearchResults(data,SearchResults.Type.LIVE,1);
        assertTrue(filtered.rows.isEmpty());
        assertTrue(filtered.more);
        assertFalse(new SearchResults(data,SearchResults.Type.LIVE,2).more);
        assertFalse(new SearchResults(new JSONObject(),SearchResults.Type.USER,1).more);
    }
}
