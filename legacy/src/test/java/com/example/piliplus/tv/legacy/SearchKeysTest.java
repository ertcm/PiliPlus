package com.example.piliplus.tv.legacy;

import org.junit.Test;

import static org.junit.Assert.*;

import java.util.Arrays;
import org.json.JSONObject;
import org.json.JSONArray;

public final class SearchKeysTest {
    @Test public void remoteCanEnterACaseSensitiveVideoId() {
        SearchKeys keys = new SearchKeys("");
        keys.edit(SearchKeys.BV);
        keys.edit(26);
        keys.edit(4);
        keys.edit(8);
        keys.edit(SearchKeys.SHIFT);
        keys.edit(18);
        keys.edit(12);
        keys.edit(SearchKeys.SHIFT);
        keys.edit(25);
        keys.edit(18);
        keys.edit(SearchKeys.SHIFT);
        keys.edit(4);
        keys.edit(6);
        keys.edit(33);
        assertEquals("BV1eiSMzsEG8", keys.value());
        assertTrue(Video.validId(keys.value()));
        assertFalse(keys.canSuggest());
        keys.edit(SearchKeys.DELETE);
        assertFalse(Video.validId(keys.value()));
        keys.edit(SearchKeys.CLEAR);
        assertEquals("", keys.value());
        assertFalse(keys.canSuggest());
    }

    @Test public void cursorNeverEntersAnEmptySuggestion() {
        SearchKeys keys = new SearchKeys("xx");
        assertTrue(keys.canSuggest());
        keys.move(0, 1, 0);
        assertEquals(0, keys.y);
        keys.move(0, 8, 3);
        assertEquals(3, keys.y);
        keys.move(-1, 8, 0);
        assertEquals(6, keys.y);
        keys.move(1, 0, 0);
        assertEquals(0, keys.y);
    }

    @Test public void inputWorksWithChineseAndSupplementaryCharacters() {
        SearchKeys keys = new SearchKeys("推荐📺");
        keys.edit(SearchKeys.DELETE);
        assertEquals("推荐", keys.value());
        assertTrue(keys.canSuggest());
        for (int i = 0; i < 100; i++) keys.append("a");
        assertEquals(80, keys.value().length());
        assertFalse(keys.canSuggest());
    }

    @Test public void suggestionsAreUniqueBoundedAndPlainText() throws Exception {
        JSONArray tags = new JSONArray();
        for (String item : new String[]{"", "小约翰可汗", "小约翰可汗", "<em>小岳</em>",
                "小月", "其他", "预告", "内容", "节目", "不显示"})
            tags.put(new JSONObject().put("term", item));
        JSONObject json = new JSONObject().put("code", 0).put("data",
                new JSONObject().put("result", new JSONObject().put("tag", tags)));
        assertEquals(Arrays.asList("小约翰可汗", "小岳", "小月", "其他", "预告", "内容"),
                SearchKeys.suggestions(json));
        assertTrue(SearchKeys.suggestions(json.put("code", -412)).isEmpty());
    }
}
