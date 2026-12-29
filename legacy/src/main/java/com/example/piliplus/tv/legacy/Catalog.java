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

    private JSONObject response(String path) throws IOException, JSONException {
        JSONObject json = new JSONObject(net.api(path));
        int code = json.optInt("code", -1);
        if (code == -352 || code == -412) throw new Transport.Failure("需要验证，请稍后重试或使用完整版");
        if (code == -101) throw new Transport.Failure("需要登录，请在设置中扫码登录");
        if (code == 12002) throw new Transport.Failure("评论区已关闭");
        if (code == -404) throw new Transport.Failure("视频暂不可用或已下架");
        if (code != 0) throw new Transport.Failure("接口返回 " + code + "，请稍后重试");
        return json;
    }

    JSONObject data(String path) throws IOException, JSONException {
        JSONObject data = response(path).optJSONObject("data");
        if (data == null) throw new Transport.Failure("没有可用的数据");
        return data;
    }

    List<Video> popular(int page) throws IOException, JSONException {
        return videos(data("web-interface/popular?pn=" + page + "&ps=24").optJSONArray("list"));
    }

    List<Video> recommend(int page) throws IOException, JSONException {
        Map<String,String> params = new HashMap<>();
        params.put("plat", "1");
        params.put("feed_version", "V1");
        params.put("ps", "24");
        params.put("fresh_idx", String.valueOf(page - 1));
        params.put("fresh_type", page == 1 ? "0" : "4");
        params.put("x_num", "4");
        params.put("y_num", "3");
        return recommendations(signed("web-interface/wbi/index/top/feed/rcmd", params).optJSONArray("item"));
    }

    static List<Video> recommendations(JSONArray feed) throws IOException {
        if (feed == null) throw new Transport.Failure("未收到推荐列表");
        JSONArray items = new JSONArray();
        for (int i = 0; i < feed.length(); i++) {
            JSONObject row = feed.optJSONObject(i);
            if (row != null && "av".equals(row.optString("goto")) && row.isNull("ad_info"))
                items.put(row);
        }
        return videos(items);
    }

    List<Weekly> weeks() throws IOException, JSONException {
        Map<String,String> params = new HashMap<>();
        params.put("web_location","333.934");
        JSONArray series = signed("web-interface/popular/series/list",params).optJSONArray("list");
        List<Weekly> issues=Weekly.parse(series);
        if(issues.isEmpty()) throw new Transport.Failure("暂未获取到每周必看期数");
        return issues;
    }

    List<Video> weekly(int number) throws IOException, JSONException {
        if(number==0) number=weeks().get(0).number;
        Map<String,String> params=new HashMap<>();
        params.put("web_location","333.934");
        params.put("number",String.valueOf(number));
        return videos(signed("web-interface/popular/series/one",params).optJSONArray("list"));
    }

    List<Video> precious() throws IOException, JSONException {
        return videos(data("web-interface/popular/precious").optJSONArray("list"));
    }

    List<String> trending() throws IOException, JSONException {
        return trends(data("v2/search/trending/ranking?limit=50"));
    }

    static List<String> trends(JSONObject data) {
        LinkedHashSet<String> words = new LinkedHashSet<>();
        for (String group : new String[]{"top_list", "list"}) {
            JSONArray list = data.optJSONArray(group);
            if (list == null) continue;
            for (int i = 0; i < list.length() && words.size() < 100; i++) {
                JSONObject item = list.optJSONObject(i);
                if (item == null) continue;
                String word = Video.clean(item.optString("keyword", item.optString("show_name",""))).trim();
                if (!word.isEmpty() && word.length() <= 80) words.add(word);
            }
        }
        return new ArrayList<>(words);
    }

    List<Video> ranking() throws IOException, JSONException {
        Map<String, String> params = new HashMap<>();
        params.put("rid", "0");
        params.put("type", "all");
        return videos(signed("web-interface/ranking/v2", params).optJSONArray("list"));
    }

    JSONObject signed(String path, Map<String, String> params) throws IOException, JSONException {
        return data(path+"?"+signedQuery(params));
    }

    String signedQuery(Map<String,String> params) throws IOException,JSONException {
        if (requestKey == null) {
            JSONObject nav = new JSONObject(net.api("web-interface/nav")).optJSONObject("data");
            requestKey = Wbi.key(nav == null ? null : nav.optJSONObject("wbi_img"));
        }
        try {
            return Wbi.query(params, System.currentTimeMillis() / 1000, requestKey);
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

    List<Subtitles.Track> subtitles(Video video) throws IOException, JSONException {
        Map<String,String> params = new HashMap<>();
        params.put("cid",String.valueOf(video.cid));
        params.put("bvid",video.bvid);
        return Subtitles.tracks(signed("player/wbi/v2",params));
    }

    String online(Video video) throws IOException, JSONException {
        JSONObject result = data("player/online/total?bvid=" + video.bvid + "&cid=" + video.cid +
                (video.aid > 0 ? "&aid=" + video.aid : ""));
        return result.isNull("total") ? "" : Video.clean(result.optString("total"));
    }

    List<String> tags(Video part) throws IOException, JSONException {
        return tagNames(response("web-interface/view/detail/tag?bvid=" + part.bvid +
                "&cid=" + part.cid).optJSONArray("data"));
    }

    static List<String> tagNames(JSONArray list) throws IOException {
        if (list == null) throw new Transport.Failure("未收到视频标签");
        LinkedHashSet<String> names = new LinkedHashSet<>();
        for (int i = 0; i < list.length(); i++) {
            JSONObject row = list.optJSONObject(i);
            if (row == null || row.isNull("tag_name")) continue;
            String name = Video.clean(row.optString("tag_name"));
            if (!name.isEmpty()) names.add(name);
        }
        return new ArrayList<>(names);
    }

    List<Video> related(Video video) throws IOException, JSONException {
        return videos(response("web-interface/archive/related?bvid=" + video.bvid).optJSONArray("data"));
    }

    List<Video> authorSearch(Creator info, int page) throws IOException, JSONException {
        Map<String,String> query = new HashMap<>();
        query.put("search_type","video");
        query.put("keyword",info.author);
        query.put("page",String.valueOf(page));
        JSONObject response = signed("web-interface/wbi/search/type",query);
        return matchingAuthor(response.optJSONArray("result"), info.mid);
    }

    static List<Video> matchingAuthor(JSONArray rows, long mid) throws IOException {
        JSONArray matches = new JSONArray();
        if (rows != null && mid > 0) {
            for (int i = 0; i < rows.length(); i++) {
                JSONObject row = rows.optJSONObject(i);
                if (row != null && row.optLong("mid") == mid) matches.put(row);
            }
        }
        return videos(matches);
    }

    boolean moreUploads;
    List<Video> uploads(long mid, int page, String order) throws IOException, JSONException {
        Map<String,String> params = new HashMap<>();
        params.put("mid",String.valueOf(mid));
        params.put("ps","30");
        params.put("pn",String.valueOf(page));
        params.put("tid","0");
        params.put("order",order);
        params.put("platform","web");
        params.put("web_location","333.1387");
        JSONObject data=signed("space/wbi/arc/search",params);
        JSONObject list=data.optJSONObject("list"), meta=data.optJSONObject("page");
        JSONArray rows=list==null?null:list.optJSONArray("vlist");
        long total=meta==null?-1:meta.optLong("count",-1);
        moreUploads=total>=0?total>page*30L:rows!=null && rows.length()>=30;
        return videos(rows);
    }

    private Video view(String bvid) throws IOException, JSONException {
        Video v = Video.parse(data("web-interface/view?bvid=" + bvid));
        if (v == null || !v.bvid.equals(bvid)) throw new Transport.Failure("未找到该视频");
        return v;
    }

    static class Creator {
        final long mid;
        final String author;
        Creator(long mid,String author) { this.mid=mid; this.author=author; }
    }

    static final class Detail extends Creator {
        final Video video;
        final List<Video> pages, episodes;
        final String description;
        int coinLimit;
        long views=-1,danmaku=-1,replies=-1,likes=-1,favorites=-1;
        String face="";
        List<Video> relatedPreview;
        List<String> tagPreview;
        long albumId;
        String albumTitle;
        Detail(Video v, List<Video> pages, List<Video> episodes, String description, long mid) {
            super(mid,v.author);
            this.video = v;
            this.pages = pages;
            this.episodes = episodes;
            this.description = description;
        }
    }

    Detail details(Video v) throws IOException, JSONException {
        if(v.episodeId>0 && v.seasonId>0) return Bangumi.season(this,v.seasonId).detail(v);
        JSONObject entry = data("web-interface/view?bvid=" + v.bvid);
        Video current = Video.parse(entry);
        if (current == null || !current.bvid.equals(v.bvid)) throw new Transport.Failure("无法读取视频详情");
        List<Video> pages = current.parts(entry.optJSONArray("pages"));
        if (pages.isEmpty()) throw new Transport.Failure("此视频暂时无法播放");
        JSONObject owner = entry.optJSONObject("owner");
        Detail detail=new Detail(current, pages, Episodes.flatten(current, pages, entry.optJSONObject("ugc_season")),
                Video.clean(entry.optString("desc")), owner == null ? 0 : owner.optLong("mid"));
        JSONObject album=entry.optJSONObject("ugc_season");
        detail.albumId=Subscriptions.seasonId(entry);
        detail.albumTitle=album==null?current.title:Video.clean(album.optString("title",current.title));
        detail.coinLimit=entry.optInt("copyright")==1?2:1;
        JSONObject stats=entry.optJSONObject("stat");
        if(stats!=null) {
            detail.views=stats.optLong("view",-1);
            detail.danmaku=stats.optLong("danmaku",-1);
            detail.replies=stats.optLong("reply",-1);
            detail.likes=stats.optLong("like",-1);
            detail.favorites=stats.optLong("favorite",-1);
        }
        if(owner!=null) {
            String face=owner.optString("face");
            if(!face.isEmpty() && face.length()<=2048) detail.face=face.startsWith("//")?"https:"+face:face;
        }
        return detail;
    }

    static final class MissingMp4 extends Transport.Failure {
        MissingMp4(String message) { super(message); }
    }

    static final class Stream {
        final List<HttpUrl> urls;
        final int quality;
        final long bytes;
        final int length, partMs;
        final Dash dash;
        final Loudness level;
        Stream(List<HttpUrl> urls, int quality, long bytes) { this(urls,quality,bytes,0,0); }
        Stream(List<HttpUrl> urls, int quality, long bytes,int length,int partMs) {
            this(urls,quality,bytes,length,partMs,null);
        }
        Stream(List<HttpUrl> urls,int quality,long bytes,int length,int partMs,Dash dash) {
            this(urls,quality,bytes,length,partMs,dash,null);
        }
        Stream(List<HttpUrl> urls,int quality,long bytes,int length,int partMs,Dash dash,Loudness level) {
            this.level=level;
            this.dash=dash;
            this.partMs = partMs;
            this.length = length;
            this.urls = urls;
            this.quality = quality;
            this.bytes = bytes;
        }
    }

    Stream stream(Video v, int quality) throws IOException, JSONException {
        if (v.cid <= 0 || !Video.validId(v.bvid)) throw new Transport.Failure("无法确定分 P，请刷新详情");
        String identity = v.aid > 0 ? "avid=" + v.aid : "bvid=" + v.bvid;
        if (v.episodeId>0) return mp4(Bangumi.stream(this,v,quality),quality);
        String path="player/playurl?" + identity + "&cid=" + v.cid +
                "&qn=" + quality + "&fnval=1&fnver=0&fourk=0";
        JSONObject html=data(path+"&platform=html5");
        Stream primary;
        try { primary=mp4(html,quality); }
        catch (Transport.Failure unavailable) {
            if(net.closed()) throw unavailable;
            return mp4(data(path+"&platform=pc"),quality);
        }
        if (!needsAlternative(v.duration,primary) || net.closed()) return primary;
        try {
            Stream other=mp4(data(path+"&platform=pc"),quality);
            if (other.length>primary.length && !needsAlternative(v.duration,other)
                    && (long)other.length+15000>=Math.max(primary.partMs,v.duration*1000L))
                return other;
        } catch (IOException | JSONException failure) {
            if(net.closed() || Thread.currentThread().isInterrupted()) throw failure;
        }
        return primary;
    }

    static boolean needsAlternative(int seconds,Stream stream) {
        return StreamRoutes.shortened(seconds,stream,stream.length)
                || StreamRoutes.shortened(seconds,stream.length,stream.length);
    }

    static Stream mp4(JSONObject reply,int quality) throws IOException, JSONException {
        JSONArray streams = reply.optJSONArray("durl");
        if (streams == null || streams.length() != 1 || streams.optJSONObject(0) == null ||
                !reply.optString("format").startsWith("mp4")) {
            throw new MissingMp4("该视频没有单文件 MP4 兼容流，请尝试完整版");
        }
        JSONObject file = streams.getJSONObject(0);
        LinkedHashSet<HttpUrl> urls = new LinkedHashSet<>();
        add(urls, file.optString("url"));
        JSONArray backups = file.optJSONArray("backup_url");
        if (backups != null) for (int i = 0; i < backups.length() && urls.size() < 3; i++)
            add(urls, backups.optString(i));
        if (urls.isEmpty()) throw new MissingMp4("找不到可用的安全播放地址");
        return new Stream(new ArrayList<>(urls), reply.optInt("quality", quality), file.optLong("size"),
                file.optInt("length"),reply.optInt("timelength"),null,Loudness.parse(reply.optJSONObject("volume")));
    }

    Loudness loudness(Video v,int quality) throws IOException,JSONException {
        if(v.cid<=0 || !Video.validId(v.bvid)) throw new IOException();
        Map<String,String> params=new HashMap<>();
        params.put("bvid",v.bvid);
        params.put("cid",String.valueOf(v.cid));
        params.put("fnval","4048");
        params.put("qn",String.valueOf(quality));
        params.put("fourk","1");
        params.put("fnver","0");
        return Loudness.parse(signed("player/wbi/playurl",params).optJSONObject("volume"));
    }

    Stream playback(Video v,int quality) throws IOException,JSONException {
        if(v.cid<=0 || !Video.validId(v.bvid)) return stream(v,quality);
        Stream file=null;
        try { file=stream(v,quality); }
        catch(MissingMp4 ex) {
            if(net.closed()) throw ex;
        }
        if(file!=null && !needsAlternative(v.duration,file)) return file;
        try { return Dash.resolve(this,v,quality,file); }
        catch(IOException | JSONException ex) {
            if(net.closed() || file==null) throw ex;
            return file;
        }
    }

    static void add(LinkedHashSet<HttpUrl> urls, String raw) {
        try {
            HttpUrl url = Transport.checked(raw);
            if (Transport.mediaHost(url)) urls.add(url);
        } catch (IOException ignored) { /* An unusable mirror must not discard the others. */ }
    }

    List<SponsorBlock.Segment> segments(Video v,CommunityEndpoint server) throws IOException, JSONException {
        byte[] bytes = CommunityRoutes.fetch(net, server.segments(v.bvid,v.cid));
        return bytes == null ? Collections.<SponsorBlock.Segment>emptyList() :
                SponsorBlock.parse(new JSONArray(new String(bytes, "UTF-8")), v.cid);
    }
}
