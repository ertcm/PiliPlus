package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import okhttp3.HttpUrl;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

final class Subtitles {
    static final int BYTES = 1024 * 1024;
    private static final int LIMIT = 12000;
    static final class Track {
        final String label, url;
        Track(String label, String url) { this.label = label; this.url = url; }
    }

    static List<Track> tracks(JSONObject data) {
        List<Track> result = new ArrayList<>();
        JSONObject subtitle = data.optJSONObject("subtitle");
        JSONArray rows = subtitle == null ? null : subtitle.optJSONArray("subtitles");
        if (rows == null) return result;
        for (int i = 0; i < rows.length() && result.size() < 50; i++) {
            JSONObject row = rows.optJSONObject(i);
            if (row == null) continue;
            try {
                HttpUrl url = Transport.checked(row.optString("subtitle_url").trim());
                if (!url.host().endsWith(".hdslb.com") && !url.host().endsWith(".bilivideo.com")
                        && !url.host().endsWith(".biliimg.com")) continue;
                String name = Video.clean(row.optString("lan_doc",row.optString("lan","")));
                result.add(new Track(name.isEmpty() ? "字幕 " + (i+1) : name,url.toString()));
            } catch (IOException ignored) {}
        }
        return result;
    }

    private static final class Cue {
        int start, end, maxEnd;
        String text;
    }
    private final List<Cue> items = new ArrayList<>();

    private void add(long start,long end,String raw) {
        if (start < 0 || end <= start || end > Integer.MAX_VALUE || raw.trim().isEmpty()) return;
        Cue cue = new Cue();
        cue.start = (int)start;
        cue.end = (int)end;
        cue.text = Video.clean(raw);
        items.add(cue);
    }

    static Subtitles parse(String raw) throws IOException, JSONException {
        String text = raw.replace("\ufeff","").trim();
        Subtitles result = new Subtitles();
        if (text.startsWith("{")) {
            JSONArray rows = new JSONObject(text).getJSONArray("body");
            if (rows.length() > LIMIT) throw new Transport.Failure("字幕条数过多");
            for (int i=0; i<rows.length(); i++) {
                JSONObject row = rows.optJSONObject(i);
                if (row == null || row.isNull("content")) continue;
                double from = row.optDouble("from",-1), to = row.optDouble("to",-1);
                if (from >= 0 && to > from)
                    result.add(Math.round(from*1000), Math.round(to*1000),row.optString("content"));
            }
        } else {
            StringBuilder body = new StringBuilder();
            long start = -1, end = -1;
            java.io.BufferedReader reader = new java.io.BufferedReader(new java.io.StringReader(text));
            for (String line; (line=reader.readLine()) != null;) {
                line = line.trim();
                if (line.isEmpty()) {
                    if (start >= 0) result.add(start,end,body.toString());
                    start = -1;
                    body.setLength(0);
                    if (result.items.size() > LIMIT) throw new Transport.Failure("字幕条数过多");
                } else if (line.contains("-->")) {
                    Matcher m = RANGE.matcher(line);
                    if (m.matches()) {
                        start = millis(m,1);
                        end = millis(m,5);
                        body.setLength(0);
                    }
                } else if (start >= 0 && body.length() < 256) {
                    body.append(' ').append(line.replaceAll("<[^>]{1,80}>",""));
                }
            }
            if (start >= 0) result.add(start,end,body.toString());
        }
        if (result.items.size() > LIMIT) throw new Transport.Failure("字幕条数过多");
        if (result.items.isEmpty()) throw new Transport.Failure("未找到可用字幕，请检查格式和编码");
        Collections.sort(result.items,(a,b) -> a.start-b.start);
        int max = 0;
        for (Cue cue : result.items) cue.maxEnd = max = Math.max(max,cue.end);
        return result;
    }

    private static final String TIME = "(?:(\\d{1,3}):)?([0-5]\\d):([0-5]\\d)[,.](\\d{3})";
    private static final Pattern RANGE = Pattern.compile(TIME+"\\s*-->\\s*"+TIME+"(?:\\s+.*)?");
    private static long millis(Matcher matcher,int group) {
        long hours = matcher.group(group) == null ? 0 : Long.parseLong(matcher.group(group));
        return ((hours*60+Integer.parseInt(matcher.group(group+1)))*60+
                Integer.parseInt(matcher.group(group+2)))*1000+Integer.parseInt(matcher.group(group+3));
    }

    String at(long time) {
        int low=0, high=items.size();
        while (low<high) {
            int mid=(low+high)>>>1;
            if (items.get(mid).start<=time) low=mid+1; else high=mid;
        }
        String last = "";
        for (int i=low-1; i>=0 && items.get(i).maxEnd>time; i--) {
            Cue cue = items.get(i);
            if (cue.end<=time) continue;
            if (!last.isEmpty()) return cue.text + "\n" + last;
            last = cue.text;
        }
        return last;
    }
}
