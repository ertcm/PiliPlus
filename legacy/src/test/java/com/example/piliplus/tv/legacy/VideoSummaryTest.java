package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.Map;
import okhttp3.HttpUrl;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class VideoSummaryTest {
    private JSONObject data(JSONArray points) throws Exception {
        JSONObject section=new JSONObject().put("title","章节").put("part_outline",points);
        JSONObject model=new JSONObject().put("summary","摘要").put("outline",new JSONArray().put(section));
        return new JSONObject().put("code",0).put("model_result",model);
    }

    @Test public void selectByActualPlaybackTime() throws Exception {
        JSONArray points=new JSONArray();
        for(Object value:new Object[]{30,0,5,5,-1,1.25,Long.MAX_VALUE,"9",JSONObject.NULL,31})
            points.put(new JSONObject().put("timestamp",value).put("content","point"));
        VideoSummary summary=new VideoSummary(data(points),30000);
        assertEquals(2,summary.points.size());
        assertEquals(0,summary.points.get(0).ms);
        assertEquals(5000,summary.points.get(1).ms);
        assertEquals(0,summary.current(4999));
        assertEquals(1,summary.current(5000));
        assertEquals(1,summary.current(35000));
        assertTrue(summary.text.contains("摘要"));
        assertTrue(summary.text.contains("章节"));
    }

    @Test public void absentAndProcessingResponsesAreNotCachedAsSuccess() throws Exception {
        assertThrows(IOException.class,()->new VideoSummary(new JSONObject("{code:1}"),200));
        assertThrows(IOException.class,()->new VideoSummary(new JSONObject("{code:0,model_result:{}}"),200));
        assertThrows(IOException.class,()->new VideoSummary(new JSONObject("{code:-1,model_result:{summary:'x'}}"),200));
        VideoSummary textOnly=new VideoSummary(new JSONObject("{code:0,model_result:{summary:'x'}}"),0);
        assertEquals("x",textOnly.text);
        assertTrue(textOnly.points.isEmpty());
    }

    @Test public void partAndOwnerMustMatchRequest() throws Exception {
        JSONObject raw=new JSONObject("{bvid:'BV1234567890',cid:12345678901}");
        Video v=Video.parse(raw);
        Map<String,String> args=VideoSummary.params(v,9123);
        assertEquals("12345678901",args.get("cid"));
        assertEquals(v.bvid,args.get("bvid"));
        assertEquals("9123",args.get("up_mid"));
        assertFalse(VideoSummary.params(v,0).containsKey("up_mid"));
        assertThrows(IOException.class,()->VideoSummary.params(Video.parse(raw.put("episodeId",1)),9123));
        assertTrue(Account.accepts(HttpUrl.get("https://api.bilibili.com/x/web-interface/view/conclusion/get")));
        assertFalse(Account.accepts(HttpUrl.get("https://other.bilibili.com/x/web-interface/view/conclusion/get")));
    }

    @Test public void capSegmentsOnOldDevices() throws Exception {
        JSONArray points=new JSONArray();
        for(int i=0;i<500;i++) points.put(new JSONObject().put("timestamp",i));
        assertEquals(300,new VideoSummary(data(points),0).points.size());
    }
}
