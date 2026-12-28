package com.example.piliplus.tv.legacy;
import org.json.*;
import static org.junit.Assert.*;
import org.junit.Test;

public class SpaceAlbumsTest {
    @Test public void distinguishIdsAndPaging() throws Exception {
        JSONObject meta=new JSONObject().put("name","同名").put("season_id",77).put("series_id",77);
        JSONObject entry=new JSONObject().put("meta",meta);
        JSONArray rows=new JSONArray().put(entry).put(entry).put(JSONObject.NULL);
        JSONObject items=new JSONObject().put("seasons_list",rows).put("series_list",rows)
                .put("page",new JSONObject().put("total",11));
        JSONObject data=new JSONObject().put("items_lists",items);
        SpaceAlbums result=SpaceAlbums.index(data,1);
        assertEquals(2,result.albums.size());
        assertTrue(result.more);
        assertFalse(SpaceAlbums.index(data,2).more);
        assertTrue(result.albums.get(0).path(12,2,true).contains("season_id=77&sort_reverse=true&page_size=30&page_num=2"));
        assertTrue(result.albums.get(1).path(12,3,false).contains("series_id=77&sort=desc&ps=30&pn=3"));
    }

    @Test public void titlePrefix() throws Exception {
        JSONObject meta=new JSONObject().put("name","合集·作品").put("season_id",99);
        JSONObject items=new JSONObject().put("seasons_list",new JSONArray().put(new JSONObject().put("meta",meta)));
        assertEquals("作品",SpaceAlbums.index(new JSONObject().put("items_lists",items),1).albums.get(0).name);
    }

    @Test public void archiveOwnerAndTotal() throws Exception {
        JSONObject item=new JSONObject().put("bvid","BV17B2jz5EYC").put("title","测试");
        JSONObject data=new JSONObject().put("archives",new JSONArray().put(item).put(item))
                .put("page",new JSONObject().put("total",31));
        SpaceAlbums list=SpaceAlbums.contents(data,"作者",1,0);
        assertEquals(1,list.videos.size());
        assertEquals("作者",list.videos.get(0).author);
        assertTrue(list.more);
        assertFalse(SpaceAlbums.contents(data,"作者",2,88).more);
    }
}
