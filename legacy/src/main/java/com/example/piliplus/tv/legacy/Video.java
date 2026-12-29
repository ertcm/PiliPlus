package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.regex.Pattern;

/** Small, persistable record. No cookies, signed media URLs or expiring tokens. */
final class Video {
    private static final Pattern BV = Pattern.compile("BV[0-9A-Za-z]{10}");
    private static final Pattern EMPHASIS = Pattern.compile("(?i)</?em\\b[^>]*>");
    final String bvid, title, author, image, part;
    final long aid, cid, published, seasonId, episodeId, views;
    final int duration, page, position, watchUntil;

    Video(String bvid, long aid, long cid, String title, String author, String image,
          long published, int duration, int page, String part, int position) {
        this(bvid, aid, cid, title, author, image, published, duration, page, part, position, 0,0,0,-1);
    }

    private Video(String bvid, long aid, long cid, String title, String author, String image,
                  long published, int duration, int page, String part, int position, int watchUntil,
                  long seasonId, long episodeId, long views) {
        this.views = views;
        this.seasonId=seasonId;
        this.episodeId=episodeId;
        this.watchUntil = position > 0 && watchUntil > position ? watchUntil : 0;
        this.bvid = bvid;
        this.aid = aid;
        this.cid = cid;
        this.title = title;
        this.author = author;
        this.image = image;
        this.published = published;
        this.duration = duration;
        this.page = page;
        this.part = part;
        this.position = position;
    }

    static boolean validId(String id) { return id != null && BV.matcher(id).matches(); }

    static String clean(String text) {
        if (text == null) return "";
        String value = EMPHASIS.matcher(text).replaceAll("").replace("&lt;", "<")
                .replace("&gt;", ">").replace("&quot;", "\"").replace("&#39;", "'")
                .replace("&amp;", "&").replace('\n', ' ').replace('\r', ' ').trim();
        if (value.length() <= 256) return value;
        return value.substring(0, Character.isHighSurrogate(value.charAt(255)) ? 255 : 256);
    }

    static Video parse(JSONObject j) {
        if (j == null) return null;
        String bv = j.optString("bvid");
        if (!validId(bv)) return null;
        String title = clean(j.optString("title"));
        JSONObject owner = j.optJSONObject("owner");
        String image = j.optString("pic");
        int suffix = image.indexOf('?');
        if (suffix >= 0) image = image.substring(0, suffix);
        suffix = image.indexOf('#');
        if (suffix >= 0) image = image.substring(0, suffix);
        return new Video(bv, j.optLong("aid"), j.optLong("cid"),
                title.length() == 0 ? bv : title,
                clean(owner == null ? j.optString("author") : owner.optString("name")),
                image.length() <= 2048 ? image : "", j.optLong("pubdate", j.optLong("created")),
                seconds(j.optString("duration",j.optString("length"))), j.optInt("page", 1),
                clean(j.optString("part")), Math.max(0, j.optInt("position")), j.optInt("watchUntil"),
                j.optLong("seasonId"), j.optLong("episodeId"), readViews(j));
    }

    // Feed/ranking, space/search, favorites and local cache have different shapes.
    // A missing or hidden count must stay distinct from a confirmed zero.
    private static long readViews(JSONObject j) {
        JSONObject stat = j.optJSONObject("stat");
        long count = stat == null ? -1 : stat.optLong("view", stat.optLong("play", -1));
        if (count < 0) count = j.optLong("play", j.optLong("view", -1));
        JSONObject counters = j.optJSONObject("cnt_info");
        if (count < 0 && counters != null) count = counters.optLong("play", -1);
        return Math.max(-1L, count);
    }

    String viewCount() {
        if (views < 0) return "";
        if (views < 10000) return Long.toString(views);
        long unit = views >= 100000000 ? 100000000 : 10000;
        long tenth = views % unit * 10 / unit;
        return views / unit + (tenth == 0 ? "" : "." + tenth) + (unit == 10000 ? "万" : "亿");
    }

    static int seconds(String value) {
        if (value == null || value.isEmpty() || value.length() > 16) return 0;
        long result = 0;
        String[] fields = value.split(":", -1);
        if (fields.length > 3) return 0;
        try {
            for (int i = 0; i < fields.length; i++) {
                String part = fields[i];
                int number = Integer.parseInt(part);
                if (number < 0 || (i > 0 && number >= 60)) return 0;
                result = result * 60 + number;
                if (result > Integer.MAX_VALUE / 1000) return 0;
            }
            return (int) result;
        } catch (NumberFormatException ex) {
            return 0;
        }
    }

    static String time(int seconds) {
        return seconds >= 3600
                ? String.format(Locale.US, "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
                : String.format(Locale.US, "%d:%02d", seconds / 60, seconds % 60);
    }

    List<Video> parts(JSONArray pages) {
        List<Video> result = new ArrayList<>();
        if (pages != null) for (int i = 0; i < pages.length(); i++) {
            JSONObject p = pages.optJSONObject(i);
            if (p == null || p.optLong("cid") <= 0) continue;
            result.add(new Video(bvid, aid, p.optLong("cid"), title, author, image, published,
                    seconds(p.optString("duration")), Math.max(1, p.optInt("page", i + 1)),
                    pages.length() > 1 ? clean(p.optString("part")) : "", 0, 0, seasonId, episodeId, views));
        }
        if (result.isEmpty() && cid > 0) result.add(this);
        return result;
    }

    String label() { return episodeId>0 ? part : part.isEmpty() ? title : "P" + page + "  " + part; }
    String key() { return bvid + "/" + cid; }

    Video progress(int ms) { return progress(ms, 0); }

    Video progress(int ms, int through) {
        return new Video(bvid, aid, cid, title, author, image, published, duration, page, part,
                ms, through, seasonId, episodeId, views);
    }

    Video resumeFrom(Video previous) {
        return previous != null && previous.cid == cid && previous.bvid.equals(bvid)
                ? progress(previous.position, previous.watchUntil) : progress(0);
    }

    JSONObject json() {
        try {
            JSONObject result = new JSONObject().put("bvid", bvid).put("aid", aid).put("cid", cid)
                    .put("title", title).put("author", author).put("pic", image)
                    .put("pubdate", published).put("duration", duration).put("page", page)
                    .put("seasonId",seasonId).put("episodeId",episodeId).put("part", part).put("position", position).put("watchUntil", watchUntil);
            if (views >= 0) result.put("play", views);
            return result;
        } catch (JSONException impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    static Video restore(String text) {
        if (text == null) return null;
        try { return parse(new JSONObject(text)); }
        catch (JSONException e) { return null; }
    }
}
