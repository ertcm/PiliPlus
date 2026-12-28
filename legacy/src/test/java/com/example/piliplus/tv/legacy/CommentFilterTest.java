package com.example.piliplus.tv.legacy;

import java.util.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class CommentFilterTest {
    private Comments.Row row(int ms, String text) { return new Comments.Row(ms,-1,1,text); }

    @Test public void duplicateWindowStartsAtLastVisibleRow() {
        List<Comments.Row> rows = Arrays.asList(row(0,"Hi"),row(9999,"HI"),row(10000,"hi"));
        CommentFilter rules = new CommentFilter(false,true,Collections.emptyList());
        assertEquals(Arrays.asList(rows.get(0),rows.get(2)),rules.apply(rows));
        assertEquals(3,rows.size());
    }

    @Test public void literalKeywordsAndColor() {
        List<Comments.Row> rows = Arrays.asList(row(0,"a.b"),row(1,"aXb"),
                new Comments.Row(2,0xffff0000,5,"彩色"),row(3,"测试内容"));
        CommentFilter rules = new CommentFilter(true,false,Arrays.asList(" A.B ","测试"));
        assertEquals(Collections.singletonList(rows.get(1)),rules.apply(rows));
        assertSame(rows,new CommentFilter(false,false,Collections.emptyList()).apply(rows));
    }

    @Test public void limitsAndDuplicates() {
        List<String> words = new ArrayList<>();
        assertFalse(CommentFilter.add(words,"  "));
        assertTrue(CommentFilter.add(words,"TEST"));
        assertFalse(CommentFilter.add(words," test "));
        for (int i=1; i<CommentFilter.LIMIT; i++) assertTrue(CommentFilter.add(words,"word"+i));
        assertFalse(CommentFilter.add(words,"overflow"));
    }
}
