package com.example.piliplus.tv.legacy;

import org.json.*;
import java.util.List;
import org.junit.Test;
import static org.junit.Assert.*;

public class EmotePickerTest {
    @Test public void validIconsOnly() throws Exception {
        JSONObject good=new JSONObject().put("text","[笑]").put("url","//i0.hdslb.com/icon.png");
        JSONObject bad=new JSONObject().put("text","[其他]").put("url","https://api.bilibili.com/private");
        JSONArray icons=new JSONArray().put(good).put(good).put(bad).put(JSONObject.NULL);
        JSONObject group=new JSONObject().put("text","默认").put("emote",icons);
        List<EmotePicker> packs=EmotePicker.parse(new JSONObject().put("packages",
                new JSONArray().put(new JSONObject()).put(group)));
        assertEquals(1,packs.size());
        assertEquals("默认",packs.get(0).name);
        assertEquals(1,packs.get(0).icons.size());
        assertEquals("https://i0.hdslb.com/icon.png",packs.get(0).icons.get(0).url);
    }

    @Test public void selectionAndLimit() {
        assertTrue(EmotePicker.fits(1000,90,95,5));
        assertTrue(EmotePicker.fits(997,12,12,3));
        assertFalse(EmotePicker.fits(998,12,12,3));
        assertFalse(EmotePicker.fits(4,-1,-1,3));
    }
}
