package com.example.piliplus.tv.legacy;

import java.util.List;
import org.json.JSONArray;
import org.junit.Test;
import static org.junit.Assert.*;

public class WeeklyTest {
    @Test public void newestFirstAndIgnoreInvalidRows() throws Exception {
        List<Weekly> list=Weekly.parse(new JSONArray("[{number:3},null,{}, {number:-1},{number:5,name:'第5期'}, {number:3}]"));
        assertEquals(2,list.size());
        assertEquals("第5期",list.get(0).label);
        assertEquals(1,Weekly.index(list,3));
        assertEquals(0,Weekly.index(list,99));
        assertTrue(Weekly.parse(null).isEmpty());
    }
}
