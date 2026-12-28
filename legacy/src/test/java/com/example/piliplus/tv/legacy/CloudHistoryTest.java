package com.example.piliplus.tv.legacy;

import okhttp3.HttpUrl;
import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;

public class CloudHistoryTest {
    private JSONObject row(int cid,long progress) throws Exception {
        return new JSONObject().put("title","<em>标题</em>").put("author_name","作者")
                .put("duration",500).put("progress",progress).put("view_at",123)
                .put("history",new JSONObject().put("business","archive").put("oid",6543210987L)
                        .put("cid",cid).put("page",cid).put("bvid","BV1234567890"));
    }
    @Test public void removeOnlyServerKeysAndMergeSharedParts() throws Exception {
        JSONObject data=new JSONObject().put("list",new org.json.JSONArray().put(row(1,20).put("kid",91))
                .put(row(2,0).put("kid",91)).put(row(3,0)).put(row(4,0).put("kid",0))
                .put(row(5,0).put("kid",9.4)).put(row(6,0).put("kid",9999999999L)));
        CloudHistory parsed=CloudHistory.parse(data,false,1);
        assertEquals(6,parsed.rows.size());
        CloudHistory.Selection s=new CloudHistory.Selection(parsed);
        assertEquals(2,s.entries.size());
        s.toggle(2);
        assertTrue(s.checked.contains("archive_91"));
        s.toggle(1);
        assertEquals(2,s.checked.size());
        s.toggle(3);
        assertFalse(s.checked.contains("archive_9999999999"));
        s.toggle(2);
        assertTrue(s.checked.isEmpty());
        s.toggle(1);
        s.toggle(1);
        assertTrue(s.checked.isEmpty());
    }

    @Test public void invalidPauseStateIsNeverInverted() throws Exception {
        assertTrue(CloudHistory.paused(true));
        assertTrue(CloudHistory.paused(1));
        assertFalse(CloudHistory.paused(false));
        assertFalse(CloudHistory.paused(0));
        for(Object invalid:new Object[]{null,"1","false",2,-1,0.5,JSONObject.NULL})
            assertThrows(java.io.IOException.class,()->CloudHistory.paused(invalid));
    }

    @Test public void reportOnlyKnownPlaybackAndRealCompletion() {
        assertEquals(0,ProgressSync.progress(900,80000,false,false,false,false,false));
        assertEquals(0,ProgressSync.progress(5000,80000,false,false,true,false,false));
        assertEquals(0,ProgressSync.progress(5000,80000,false,false,false,true,false));
        assertEquals(0,ProgressSync.progress(5000,80000,false,false,false,false,true));
        assertEquals(79,ProgressSync.progress(79999,80000,false,false,false,false,false));
        assertEquals(80,ProgressSync.progress(80000,80000,true,true,false,false,false));
        assertEquals(-1,ProgressSync.progress(80000,80000,true,false,false,false,false));
        assertEquals(5,ProgressSync.progress(5000,80000,true,false,false,false,false));
    }

    @Test public void onlyNumericSuccessAcknowledgesProgress() throws Exception {
        assertTrue(ProgressSync.acknowledged(new JSONObject().put("code",0)));
        assertFalse(ProgressSync.acknowledged(new JSONObject()));
        for(Object code:new Object[]{"0",false,JSONObject.NULL,-101,0.5})
            assertFalse(ProgressSync.acknowledged(new JSONObject().put("code",code)));
    }

    @Test public void sameKidInDifferentLibrariesRemainsDistinct() throws Exception {
        org.json.JSONArray list=new org.json.JSONArray();
        for(String kind:new String[]{"archive","live","article","article-list","pgc","unknown"}) {
            JSONObject item=row(37,12).put("kid",91).put("live_status",1);
            item.getJSONObject("history").put("business",kind);
            if(kind.equals("pgc")) item.put("uri","https://www.bilibili.com/bangumi/play/ep87?from=history");
            list.put(item);
        }
        CloudHistory data=CloudHistory.parse(new JSONObject().put("list",list),true,1);
        assertEquals(5,data.rows.size());
        assertEquals(6543210987L,data.rows.get(1).destination);
        assertTrue(data.rows.get(1).label().contains("直播中"));
        assertEquals(6543210987L,data.rows.get(2).destination);
        assertEquals(37,data.rows.get(3).destination);
        CloudHistory.Entry ep=data.rows.get(4);
        assertEquals(87,ep.destination);
        JSONObject season=new JSONObject("{episodes:[{id:87,cid:2,bvid:'BV1234567890',duration:50000}]}");
        assertEquals(12000,ep.resolve(new Bangumi(season,123)).position);
        assertThrows(java.io.IOException.class,()->ep.resolve(new Bangumi(new JSONObject(),123)));
        CloudHistory.Selection s=new CloudHistory.Selection(data);
        s.toggle(1);
        assertEquals(5,s.checked.size());
        assertTrue(s.checked.contains("article-list_91"));
        assertTrue(s.checked.contains("live_91"));
        assertTrue(CloudHistory.path("",1,new CloudHistory.Cursor(0,0),true).contains("type=live&"));
    }

    @Test public void onlyRecognizedSeasonLinksOpenPicker() throws Exception {
        JSONObject item=row(1,13).put("uri","https://www.bilibili.com/bangumi/play/ss42");
        item.getJSONObject("history").put("business","pgc");
        CloudHistory data=CloudHistory.parse(new JSONObject().put("list",new org.json.JSONArray().put(item)),false,1);
        assertTrue(data.rows.get(0).seasonOnly);
        assertEquals(42,data.rows.get(0).destination);
        assertEquals(0,CloudHistory.fromUri("https://other.example/bangumi/play/ep22","ep"));
        assertEquals(0,CloudHistory.fromUri("https://www.bilibili.com/bangumi/play/ep9999999999999999999","ep"));
        assertEquals(55,CloudHistory.fromUri("bilibili://bangumi/play/ep55","ep"));
    }

    @Test public void partsProgressAndCursor() throws Exception {
        JSONObject data=new JSONObject().put("list",new org.json.JSONArray().put(row(1,15))
                .put(row(1,16)).put(row(2,-1)).put(row(3,Long.MAX_VALUE)).put(row(0,0)));
        CloudHistory page=CloudHistory.parse(data,false,1);
        assertEquals(3,page.rows.size());
        assertEquals("标题",page.rows.get(0).video.title);
        assertEquals(15000,page.rows.get(0).video.position);
        assertTrue(page.rows.get(1).finished);
        assertEquals(2,page.rows.get(1).video.page);
        assertEquals(0,page.rows.get(1).video.position);
        assertEquals(0,page.rows.get(2).video.position);
        assertEquals("6543210987/123",page.next.key());
        data.put("cursor",new JSONObject("{max:111,view_at:234}"));
        assertEquals("111/234",CloudHistory.parse(data,false,1).next.key());
    }
    @Test public void searchIsEncodedAndReadOnly() throws Exception {
        String query="A & + #中文";
        HttpUrl url=HttpUrl.get("https://api.bilibili.com/x/"+CloudHistory.path(query,2,null));
        assertEquals(query,url.queryParameter("keyword"));
        assertEquals("2",url.queryParameter("pn"));
        assertTrue(Account.accepts(url));
        assertFalse(Account.accepts(HttpUrl.get("https://api.bilibili.com/x/web-interface/history/delete")));
        assertFalse(Account.accepts(HttpUrl.get("https://other.bilibili.com/x/web-interface/history/search")));
        assertNull(CloudHistory.parse(new JSONObject("{list:[]}"),true,1).next);
    }
}
