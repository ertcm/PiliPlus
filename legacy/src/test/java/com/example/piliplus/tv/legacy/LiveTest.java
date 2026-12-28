package com.example.piliplus.tv.legacy;

import org.junit.Test;
import org.json.JSONArray;
import java.util.List;
import static org.junit.Assert.*;

public class LiveTest {
    @Test public void qualityFollowsValidatedRoute() throws Exception {
        String stream="[{protocol_name:'http_hls',format:[{format_name:'ts',codec:[{codec_name:'avc',"+
                "current_qn:400,accept_qn:[10000,400,250,150],base_url:'/live/test.m3u8',"+
                "url_info:[{host:'https://a.bilivideo.com'},{host:'https://b.bilivideo.cn'}]}]}]}]";
        Live.Routes result=Live.parseRoutes(new JSONArray(stream),42);
        assertEquals(2,result.urls.size());
        assertEquals(400,result.lowest());
        assertEquals(150,result.lower(400));
        assertEquals(250,result.lower(150));
        assertEquals("蓝光",Live.qualityName(result.actual.get(1)));
        result.below(400);
        assertTrue(result.urls.isEmpty());
        assertTrue(result.actual.isEmpty());
        assertEquals(0,result.lower(400));
    }

    @Test public void noRepeatedDowngradeOrUnknownTier() throws Exception {
        Live.Routes routes=new Live.Routes(123);
        routes.add("a",new org.json.JSONObject("{current_qn:250,accept_qn:[250,80]}"));
        routes.add("b",new org.json.JSONObject("{current_qn:150,accept_qn:[150,80]}"));
        assertEquals(0,routes.lower(80));
        assertEquals(80,routes.lower(250));
        assertEquals("当前线路可选  流畅、超清",routes.choices(0));
        assertEquals("当前线路可选  流畅、高清",routes.choices(1));
        routes.add("c",new org.json.JSONObject());
        assertEquals(0,routes.lower(250));
        routes.below(250);
        assertEquals(java.util.Collections.singletonList("b"),routes.urls);
        assertEquals(150,routes.lowest());
        assertEquals("当前线路可选  流畅、高清",routes.choices(0));
        assertEquals("未获取到可选档位",routes.choices(1));
    }

    @Test public void eachRouteTriedOnceEvenStartingAtLast() {
        LiveRouting routes=new LiveRouting();
        for(int size=1;size<=6;size++) for(int start=0;start<size;start++) {
            routes.begin(size,start);
            java.util.Set<Integer> seen=new java.util.HashSet<>();
            seen.add(start);
            for(int i=1;i<size;i++) {
                int next=routes.next();
                assertEquals((start+i)%size,next);
                assertTrue(seen.add(next));
            }
            assertEquals(-1,routes.next());
            assertEquals(-1,routes.next());
        }
        assertThrows(IllegalArgumentException.class,()->routes.begin(0,0));
    }

    @Test public void liveHostPreferenceCannotInjectOrPersistMediaTokens() {
        List<String> urls=java.util.Arrays.asList("https://a.bilivideo.com/a.m3u8",
                "https://b.bilivideo.com/b.m3u8?token=test");
        assertEquals("b.bilivideo.com",LiveRouting.host(urls.get(1)));
        assertEquals(1,LiveRouting.first(urls,"b.bilivideo.com"));
        assertEquals(0,LiveRouting.first(urls,"other.bilivideo.com"));
        assertEquals(0,LiveRouting.first(urls,"b.bilivideo.com/b.m3u8?token=test"));
        assertEquals(15,LiveRouting.SECONDS[LiveRouting.index(-1)]);
        assertEquals(15,LiveRouting.SECONDS[LiveRouting.index(99)]);
    }

    @Test public void areaOrderAndRoomBookmarksSurviveReopen() {
        LiveLibrary lib=new LiveLibrary("bad");
        lib.move(2,0);
        assertTrue(lib.toggleArea(1));
        assertTrue(lib.toggle(new Live(12345678901L,"标题")));
        LiveLibrary restored=new LiveLibrary(lib.encode());
        assertEquals(Integer.valueOf(2),restored.visible().get(0));
        assertFalse(restored.visible().contains(1));
        assertEquals("标题",restored.rooms.get(0).title);
        assertFalse(restored.toggle(new Live(12345678901L,"新标题")));
        assertTrue(restored.rooms.isEmpty());
    }
    @Test public void preserveAtLeastOneArea() {
        LiveLibrary lib=new LiveLibrary("{areas:[-2,2,999,3]}");
        assertEquals(Live.IDS.length,lib.order.size());
        for(int i=1;i<Live.IDS.length-1;i++) assertTrue(lib.toggleArea(i));
        assertFalse(lib.toggleArea(Live.IDS.length-1));
        assertEquals(1,lib.visible().size());
        assertTrue(lib.toggleArea(0));
    }
    @Test public void roomsSkipDuplicatesAndPlaceholders() throws Exception {
        List<Live> rows=Live.parseRooms(new JSONArray("[null,{}, {roomid:8,uname:'甲',title:'标题'}, {roomid:8}, {room_id:17}]"));
        assertEquals(2,rows.size());
        assertEquals(17,rows.get(1).id);
        assertTrue(rows.get(0).title.contains("甲"));
        assertEquals(Live.AREAS.length,Live.IDS.length);
        assertFalse(new Shelf(Shelf.LIVE).needData());
    }

    @Test public void onlySupportedHlsNodes() throws Exception {
        String json="[{protocol_name:'http_hls',format:[{format_name:'ts',codec:[{codec_name:'avc',"+
                "base_url:'/live/room.m3u8',url_info:[{host:'https://a.bilivideo.com',extra:'?a=1'},"+
                "{host:'http://b.bilivideo.cn'},{host:'https://a.bilivideo.com.bad.example'},"+
                "{host:'https://b.bilivideo.cn:8443'},{host:'https://user@c.bilivideo.com'}]}]}]}]";
        assertEquals(java.util.Collections.singletonList("https://a.bilivideo.com/live/room.m3u8?a=1"),
                Live.parse(new JSONArray(json)));
        assertTrue(Live.parse(new JSONArray(json.replace("avc","hevc"))).isEmpty());
        assertTrue(Live.parse(new JSONArray(json.replace("http_hls","http_stream"))).isEmpty());
        assertTrue(Live.parse(new JSONArray(json.replace("'ts'","'fmp4'"))).isEmpty());
    }
}
