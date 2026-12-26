package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;

import okhttp3.HttpUrl;

final class Catalog {
    final Transport net = new Transport();
    private String requestKey;

    private JSONObject data(String path) throws IOException, JSONException {
        JSONObject json = new JSONObject(net.api(path));
        int code = json.optInt("code", -1);
        if (code == -352 || code == -412) throw new Transport.Failure("需要验证，请稍后重试或使用完整版");
        if (code == -101) throw new Transport.Failure("需要登录，请在完整版中观看");
        if (code == -404) throw new Transport.Failure("视频暂不可用或已下架");
        if (code != 0) throw new Transport.Failure("接口返回 " + code + "，请稍后重试");
        JSONObject data = json.optJSONObject("data");
        if (data == null) throw new Transport.Failure("没有可用的数据");
        return data;
    }

    List<Video> popular(int page) throws IOException, JSONException {
        return videos(data("web-interface/popular?pn=" + page + "&ps=24").optJSONArray("list"));
    }

    List<Video> ranking() throws IOException, JSONException {
        Map<String, String> params = new HashMap<>();
        params.put("rid", "0");
        params.put("type", "all");
        return videos(signed("web-interface/ranking/v2", params).optJSONArray("list"));
    }

    private JSONObject signed(String path, Map<String, String> params) throws IOException, JSONException {
        if (requestKey == null) {
            JSONObject nav = new JSONObject(net.api("web-interface/nav")).optJSONObject("data");
            requestKey = Wbi.key(nav == null ? null : nav.optJSONObject("wbi_img"));
        }
        try {
            return data(path + "?" + Wbi.query(params, System.currentTimeMillis() / 1000, requestKey));
        } catch (IOException e) {
            requestKey = null;
            throw e;
        }
    }

    List<String> suggest(String term) throws IOException, JSONException {
        HttpUrl url = new HttpUrl.Builder().scheme("https").host("api.bilibili.com")
                .addPathSegments("x/web-interface/suggest").addQueryParameter("term", term)
                .addQueryParameter("highlight", "0").addQueryParameter("spmid", "333.1365")
                .addQueryParameter("web_location", "333.1365").build();
        byte[] bytes = net.read(url.toString(), 65536, 5, false);
        return SearchKeys.suggestions(new JSONObject(new String(bytes, "UTF-8")));
    }

    List<Video> search(String text, int page) throws IOException, JSONException {
        if (Video.validId(text)) return Collections.singletonList(view(text));
        Map<String, String> query = new HashMap<>();
        query.put("search_type", "video");
        query.put("keyword", text);
        query.put("page", String.valueOf(page));
        return videos(signed("web-interface/wbi/search/type", query).optJSONArray("result"));
    }

    private static List<Video> videos(JSONArray items) throws IOException {
        if (items == null) throw new Transport.Failure("未收到视频列表，请稍后重试");
        List<Video> result = new ArrayList<>();
        for (int i = 0; i < items.length(); i++) {
            JSONObject row = items.optJSONObject(i);
            if (row == null || row.optString("redirect_url").contains("/bangumi/")) continue;
            Video v = Video.parse(row);
            if (v != null) result.add(v);
        }
        return result;
    }

    private Video view(String bvid) throws IOException, JSONException {
        Video v = Video.parse(data("web-interface/view?bvid=" + bvid));
        if (v == null || !v.bvid.equals(bvid)) throw new Transport.Failure("未找到该视频");
        return v;
    }

    static final class Detail {
        final Video video;
        final List<Video> pages;
        final String description;
        Detail(Video v, List<Video> pages, String description) {
            this.video = v;
            this.pages = pages;
            this.description = description;
        }
    }

    Detail details(Video v) throws IOException, JSONException {
        JSONObject entry = data("web-interface/view?bvid=" + v.bvid);
        Video current = Video.parse(entry);
        if (current == null || !current.bvid.equals(v.bvid)) throw new Transport.Failure("无法读取视频详情");
        List<Video> pages = current.parts(entry.optJSONArray("pages"));
        if (pages.isEmpty()) throw new Transport.Failure("此视频暂时无法播放");
        return new Detail(current, pages, Video.clean(entry.optString("desc")));
    }

    static final class Stream {
        final List<HttpUrl> urls;
        final int quality;
        final long bytes;
        Stream(List<HttpUrl> urls, int quality, long bytes) {
            this.urls = urls;
            this.quality = quality;
            this.bytes = bytes;
        }
    }

    Stream stream(Video v, int quality) throws IOException, JSONException {
        if (v.cid <= 0 || !Video.validId(v.bvid)) throw new Transport.Failure("无法确定分 P，请刷新详情");
        String identity = v.aid > 0 ? "avid=" + v.aid : "bvid=" + v.bvid;
        JSONObject reply = data("player/playurl?" + identity + "&cid=" + v.cid +
                "&qn=" + quality + "&fnval=1&fnver=0&fourk=0&platform=html5");
        JSONArray streams = reply.optJSONArray("durl");
        if (streams == null || streams.length() != 1 || streams.optJSONObject(0) == null ||
                !reply.optString("format").startsWith("mp4")) {
            throw new Transport.Failure("该视频没有单文件 MP4 兼容流，请尝试完整版");
        }
        JSONObject file = streams.getJSONObject(0);
        LinkedHashSet<HttpUrl> urls = new LinkedHashSet<>();
        add(urls, file.optString("url"));
        JSONArray backups = file.optJSONArray("backup_url");
        if (backups != null) for (int i = 0; i < backups.length() && urls.size() < 3; i++)
            add(urls, backups.optString(i));
        if (urls.isEmpty()) throw new Transport.Failure("找不到可用的安全播放地址");
        return new Stream(new ArrayList<>(urls), reply.optInt("quality", quality), file.optLong("size"));
    }

    private static void add(LinkedHashSet<HttpUrl> urls, String raw) {
        try {
            HttpUrl url = Transport.checked(raw);
            String h = url.host();
            if (h.endsWith(".bilivideo.com") || h.endsWith(".bilivideo.cn") ||
                    h.endsWith(".bilivideo.net") || h.endsWith(".mountaintoys.cn")) urls.add(url);
        } catch (IOException ignored) { /* An unusable mirror must not discard the others. */ }
    }

    List<SponsorBlock.Segment> segments(Video v) throws IOException, JSONException {
        byte[] bytes = net.getPublic(SponsorBlock.SERVER + "/api/skipSegments?videoID=" + v.bvid +
                "&cid=" + v.cid, 512 * 1024, true);
        return bytes == null ? Collections.<SponsorBlock.Segment>emptyList() :
                SponsorBlock.parse(new JSONArray(new String(bytes, "UTF-8")), v.cid);
    }
}
