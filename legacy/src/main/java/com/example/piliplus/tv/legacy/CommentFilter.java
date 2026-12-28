package com.example.piliplus.tv.legacy;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

final class CommentFilter {
    static final int LIMIT = 40;
    final boolean colors, duplicates;
    final List<String> keywords;

    CommentFilter(boolean colors, boolean duplicates, List<String> keywords) {
        this.colors = colors;
        this.duplicates = duplicates;
        this.keywords = new ArrayList<>();
        for (String word : keywords) add(this.keywords,word);
    }

    static boolean add(List<String> words, String text) {
        String word = text.trim().toLowerCase(Locale.ROOT);
        if (word.isEmpty() || word.length() > 40 || words.size() >= LIMIT || words.contains(word))
            return false;
        words.add(word);
        return true;
    }

    List<Comments.Row> apply(List<Comments.Row> rows) {
        if (!colors && !duplicates && keywords.isEmpty()) return rows;
        List<Comments.Row> out = new ArrayList<>(rows.size());
        Map<String,Integer> times = new HashMap<>();
        next: for (Comments.Row row : rows) {
            if (colors && (row.color & 0xffffff) != 0xffffff) continue;
            String text = row.body.toLowerCase(Locale.ROOT);
            for (String word : keywords) if (text.contains(word)) continue next;
            if (duplicates) {
                Integer last = times.get(text);
                if (last != null && row.start - last < 10000) continue;
                times.put(text,row.start);
            }
            out.add(row);
        }
        return out;
    }
}
