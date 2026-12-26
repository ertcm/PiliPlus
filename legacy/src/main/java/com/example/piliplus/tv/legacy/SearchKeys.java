package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** Six keys per row, with one right-hand column for actions and completions. */
final class SearchKeys {
    static final int ROWS = 7, COLUMNS = 7, LIMIT = 80;
    static final int SHIFT = 36, DELETE = 37, CLEAR = 38, SPACE = 39, BV = 40, SYSTEM = 41;
    private static final String LETTERS = "abcdefghijklmnopqrstuvwxyz1234567890";
    private static final String[] ACTIONS = {"大写", "删除", "清空", "空格", "BV", "输入法"};
    private boolean upper;
    private String value;
    int x, y;

    SearchKeys(String initial) {
        value = initial;
        if (!initial.isEmpty()) x = 6;
    }

    String value() { return value; }

    String label(int index) {
        if (index == SHIFT && upper) return "小写";
        if (index >= SHIFT) return ACTIONS[index - SHIFT];
        char c = LETTERS.charAt(index);
        return String.valueOf(upper ? Character.toUpperCase(c) : c);
    }

    boolean append(String s) {
        if (value.length() + s.length() > LIMIT || (value.isEmpty() && s.equals(" "))) return false;
        value += s;
        return true;
    }

    void edit(int index) {
        switch (index) {
            case SHIFT: upper = !upper; break;
            case DELETE:
                if (!value.isEmpty()) value = value.substring(0, value.offsetByCodePoints(value.length(), -1));
                break;
            case CLEAR: value = ""; break;
            case SPACE: append(" "); break;
            case BV: append("BV"); break;
            case SYSTEM: break;
            default: append(label(index));
        }
    }

    void move(int dx, int dy, int count) {
        x = Math.max(0, Math.min(COLUMNS - 1, x + dx));
        y = Math.max(0, Math.min(x == COLUMNS - 1 ? count : ROWS - 1, y + dy));
    }

    boolean canSuggest() {
        String term = value.trim();
        return term.length() >= 2 && term.length() <= 32 &&
                !term.toUpperCase(Locale.US).startsWith("BV");
    }

    static List<String> suggestions(JSONObject json) {
        List<String> out = new ArrayList<>();
        if (json.optInt("code", -1) != 0) return out;
        JSONObject data = json.optJSONObject("data");
        JSONObject result = data == null ? null : data.optJSONObject("result");
        JSONArray tags = result == null ? null : result.optJSONArray("tag");
        if (tags != null) for (int i = 0; i < tags.length() && out.size() < ROWS - 1; i++) {
            JSONObject tag = tags.optJSONObject(i);
            if (tag == null || tag.isNull("term")) continue;
            String term = Video.clean(tag.optString("term"));
            if (!term.isEmpty() && term.length() <= LIMIT && !out.contains(term)) out.add(term);
        }
        return out;
    }
}
