package com.example.piliplus.tv.legacy;

import java.util.*;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class LiveAreasTest {
    @Test public void actualDirectoryShape() throws Exception {
        JSONObject item=new JSONObject().put("id","86").put("parent_id","2").put("name","英雄联盟");
        JSONArray list=new JSONArray().put(item).put(item)
                .put(new JSONObject().put("id","0").put("name","全部网游"))
                .put(new JSONObject().put("id",2).put("parent_id",3).put("name","无效"));
        List<LiveAreas> data=LiveAreas.parse(new JSONArray().put(new JSONObject()
                .put("id",2).put("name","网游").put("list",list)));
        assertEquals(1,data.size());
        assertEquals("2/86",data.get(0).key());
        assertEquals("英雄联盟",data.get(0).name);
    }
    @Test public void localCacheAndOrder() {
        List<LiveAreas> rows=Arrays.asList(new LiveAreas(2,86,"网游","英雄联盟"),new LiveAreas(3,86,"手游","示例"));
        Collections.swap(rows,0,1);
        List<LiveAreas> saved=LiveAreas.decode(LiveAreas.encode(rows));
        assertEquals("3/86",saved.get(0).key());
        assertEquals("2/86",saved.get(1).key());
        assertTrue(LiveAreas.decode("broken").isEmpty());
        assertNotEquals(LiveAreas.ownerKey(0),LiveAreas.ownerKey(456));
        assertThrows(IllegalArgumentException.class,()->LiveAreas.ownerKey(-1));
    }
}
