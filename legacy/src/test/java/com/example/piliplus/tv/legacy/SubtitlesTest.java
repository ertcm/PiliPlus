package com.example.piliplus.tv.legacy;

import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class SubtitlesTest {
    @Test public void srtOverlapAndBackwardSeek() throws Exception {
        Subtitles cues = Subtitles.parse("\ufeff1\r\n00:00:01,500 --> 00:00:06,000\r\n<i>Hello</i>\r\nthere\r\n\r\n2\n00:00:02,000 --> 00:00:03,000\nWorld");
        assertEquals("",cues.at(1499));
        assertEquals("Hello there",cues.at(1500));
        assertEquals("Hello there\nWorld",cues.at(2000));
        assertEquals("Hello there",cues.at(3000));
        assertEquals("",cues.at(6000));
        assertEquals("Hello there",cues.at(1550));
    }

    @Test public void vttAndInvalidRanges() throws Exception {
        Subtitles cues = Subtitles.parse("WEBVTT\n\n01:12.001 --> 01:13.510 align:start\n字幕");
        assertEquals("字幕",cues.at(72001));
        assertThrows(java.io.IOException.class,() -> Subtitles.parse("00:03.000 --> 00:01.000\ninvalid"));
    }

    @Test public void jsonSortAndTiming() throws Exception {
        JSONArray rows = new JSONArray().put(new JSONObject().put("from",10).put("to",11).put("content","B"))
                .put(new JSONObject().put("from",1.25).put("to",2).put("content","A"));
        Subtitles cues = Subtitles.parse(new JSONObject().put("body",rows).toString());
        assertEquals("A",cues.at(1250));
        assertEquals("B",cues.at(10200));
    }

    @Test public void restrictTrackHosts() throws Exception {
        JSONArray tracks = new JSONArray();
        for (String host : new String[]{"i0.hdslb.com","bsb.prts.cc","localhost","i0.hdslb.com.bad.example"})
            tracks.put(new JSONObject().put("subtitle_url","//"+host+"/subtitle.json"));
        JSONObject data = new JSONObject().put("subtitle",new JSONObject().put("subtitles",tracks));
        assertEquals(1,Subtitles.tracks(data).size());
        assertTrue(Subtitles.tracks(data).get(0).url.startsWith("https://"));
    }
}
