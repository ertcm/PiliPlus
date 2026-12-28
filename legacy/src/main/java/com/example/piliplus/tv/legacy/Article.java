package com.example.piliplus.tv.legacy;

import java.util.*;
import java.util.regex.*;
import org.json.*;
import okhttp3.*;

final class Article {
    private static final Pattern SOURCE=Pattern.compile("(?i)\\s(data-src|src)\\s*=\\s*([\"'])(.*?)\\2");
    private static final int LIMIT=64000;
    private final StringBuilder text=new StringBuilder();
    private final List<String> images=new ArrayList<>();

    static ReplyPage.Post read(Catalog c,SearchResults.Hit hit) throws Exception {
        if(hit.id<=0) throw new Transport.Failure("专栏编号无效");
        Map<String,String> query=new HashMap<>();
        query.put("id",Long.toString(hit.id));
        query.put("gaia_source","main_web");
        query.put("web_location","333.976");
        String mapped=null;
        try {
            mapped=redirect(c,hit.id);
        } catch(java.io.IOException optional) {
            // Older columns may be available only through article/view.
        }
        if(mapped!=null) {
            try { return opus(c,mapped,hit.title); }
            catch(java.io.IOException | JSONException missing) { /* Try the older document format. */ }
        }
        JSONObject data=c.signed("article/view",query);
        if(data.optLong("id",hit.id)!=hit.id) throw new Transport.Failure("专栏编号不匹配");
        String id=data.optString("dyn_id_str");
        if(!id.equals(mapped) && !hasBody(data) && id.matches("[1-9][0-9]{0,19}")) return opus(c,id,hit.title);
        return parse(data,hit.title);
    }

    private static boolean hasBody(JSONObject data) {
        return data.optJSONObject("opus")!=null || data.optJSONArray("ops")!=null ||
                (!data.isNull("content") && !data.optString("content").trim().isEmpty());
    }

    private static ReplyPage.Post opus(Catalog c,String id,String title) throws Exception {
        return SpaceFeed.article(c,new SpaceFeed.Entry(id,SpaceFeed.body(title,0,0,""),null,true));
    }

    private static String redirect(Catalog c,long cv) throws Exception {
        Request req=new Request.Builder().url("https://www.bilibili.com/read/cv"+cv+"/").header("User-Agent",Transport.DESKTOP).head().build();
        Call call=c.net.start(req,8);
        try(Response res=call.execute()) {
            return res.isRedirect()?opusId(req.url(),res.header("Location")):null;
        } finally { c.net.finished(call); }
    }

    static String opusId(HttpUrl origin,String location) {
        if(location==null || location.length()>2048) return null;
        HttpUrl url=origin.resolve(location);
        if(url==null || !url.isHttps() || url.port()!=443 || !url.username().isEmpty() ||
                !url.password().isEmpty() || !url.host().equals("www.bilibili.com")) return null;
        Matcher m=Pattern.compile("^/opus/([1-9][0-9]{0,19})/?$").matcher(url.encodedPath());
        return m.matches()?m.group(1):null;
    }

    static ReplyPage.Post parse(JSONObject data,String title) throws Exception {
        JSONObject owner=data.optJSONObject("author"),stats=data.optJSONObject("stats");
        String name=owner==null?"专栏":owner.optString("name","专栏");
        JSONObject opus=data.optJSONObject("opus");
        JSONObject content=opus==null?null:opus.optJSONObject("content");
        if(content!=null && content.optJSONArray("paragraphs")!=null && content.getJSONArray("paragraphs").length()>0) {
            JSONArray modules=new JSONArray().put(new JSONObject().put("module_title",new JSONObject().put("text",title))
                    .put("module_content",content).put("module_author",new JSONObject().put("pub_ts",data.optLong("publish_time"))));
            return SpaceFeed.paragraphs(modules,name);
        }
        Article article=new Article();
        JSONArray ops=data.optJSONArray("ops");
        if(ops!=null) for(int i=0;i<ops.length() && article.text.length()<LIMIT;i++) {
            JSONObject op=ops.optJSONObject(i);
            if(op==null) continue;
            Object insert=op.opt("insert");
            if(insert instanceof String) article.append((String)insert);
            else if(insert instanceof JSONObject) {
                JSONObject cards=(JSONObject)insert;
                Iterator<String> keys=cards.keys();
                while(keys.hasNext()) {
                    String key=keys.next();
                    JSONObject card=cards.optJSONObject(key);
                    if(card==null || !key.endsWith("-card")) continue;
                    article.picture(card.optString("url"));
                    if(!card.isNull("alt")) article.append(Video.clean(card.optString("alt")));
                }
            }
        }
        if(article.text.toString().trim().isEmpty() && article.images.isEmpty() && !data.isNull("content"))
            article.html(data.optString("content"));
        if(article.text.toString().trim().isEmpty() && article.images.isEmpty())
            throw new Transport.Failure("未取得专栏正文");
        ReplyPage.Post post=SpaceFeed.body(name,data.optLong("publish_time"),stats==null?0:stats.optInt("like"),
                title+"\n\n"+article.text);
        post.images.addAll(article.images);
        return post;
    }

    private void append(String value) {
        int count=Math.min(value.length(),LIMIT-text.length());
        if(count>0) text.append(value,0,count);
    }

    private void picture(String raw) {
        if(images.size()>=36) return;
        String url=ReplyPage.Post.image(raw);
        if(url==null || images.contains(url)) return;
        images.add(url);
        append("\n[图片 "+images.size()+"]\n");
    }

    @SuppressWarnings("deprecation")
    private void html(String source) throws Exception {
        if(source.length()>512000) throw new Transport.Failure("专栏内容超出兼容版阅读限制");
        String ignored=null;
        int start=0;
        while(start<source.length() && text.length()<LIMIT) {
            int tag=source.indexOf('<',start);
            if(tag<0) tag=source.length();
            if(ignored==null && tag>start) {
                String line=source.substring(start,tag);
                append(line.indexOf('&')<0?line:android.text.Html.fromHtml(line).toString());
            }
            if(tag==source.length()) break;
            int end=source.indexOf('>',tag+1);
            if(end<0) break;
            start=end+1;
            if(end-tag>8192) continue;
            String raw=source.substring(tag+1,end).trim();
            String key=raw.split("[\\s/ >]",2)[0].toLowerCase(Locale.US);
            if(ignored!=null) {
                if(raw.equalsIgnoreCase("/"+ignored)) ignored=null;
                continue;
            }
            if(Arrays.asList("iframe","script","style","video","audio","noscript").contains(key)) {
                ignored=key;
            } else if(key.equals("img")) {
                Matcher match=SOURCE.matcher(raw);
                String url="";
                while(match.find()) {
                    url=match.group(3);
                    if(match.group(1).equalsIgnoreCase("data-src")) break;
                }
                picture(url);
            } else if(Arrays.asList("br","p","div","li","h1","h2","h3","blockquote").contains(key)) append("\n");
        }
    }
}
