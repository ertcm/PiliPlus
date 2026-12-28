package com.example.piliplus.tv.legacy;

import java.util.*;
import org.json.*;
import okhttp3.*;
import java.io.IOException;

final class CloudHistory {
    static final class Cursor {
        final long max,time;
        Cursor(long max,long time) { this.max=max; this.time=time; }
        String key() { return max+"/"+time; }
    }
    private static final java.util.regex.Pattern TARGET=java.util.regex.Pattern.compile(
            "^(?:https?://(?:www|m)[.]bilibili[.]com/bangumi/play/|bilibili://bangumi/(?:play/)?)"+
            "(ep|ss)([1-9][0-9]{0,18})/?(?:[?#].*)?$");
    static long fromUri(String uri,String prefix) {
        if(uri.length()>2048) return 0;
        java.util.regex.Matcher m=TARGET.matcher(uri);
        if(!m.matches() || !prefix.equals(m.group(1))) return 0;
        try { return Long.parseLong(m.group(2)); } catch(NumberFormatException bad) { return 0; }
    }

    static final class Entry {
        final Video video;
        final String kind,title,key;
        final long destination;
        final int position;
        final boolean finished,live,seasonOnly;
        Entry(Video v,String kind,long destination,int position,JSONObject item,boolean seasonOnly) {
            this.seasonOnly=seasonOnly;
            video=v;
            this.kind=kind;
            this.destination=destination;
            this.position=position;
            finished=item.optLong("progress")==-1;
            live=item.optInt("live_status")==1;
            String text=Video.clean(item.optString("title"));
            if(text.isEmpty()) text=Video.clean(item.optString("author_name"));
            title=text.isEmpty()?"编号 "+destination:text;
            Object raw=item.opt("kid");
            long kid=raw instanceof Long || raw instanceof Integer ? ((Number)raw).longValue():0;
            key=kid>0?kind+"_"+kid:null;
        }
        String label() {
            if(seasonOnly) return "[选集] "+title;
            if(kind.equals("live")) return (live?"[直播中] ":"[未开播] ")+title;
            if(kind.startsWith("article")) return "[专栏] "+title;
            return (finished ? "已看完" : Video.time(position/1000))+"    "+
                    (video==null?"[剧集] ":video.page>1?"P"+video.page+"    ":"")+title;
        }
        Video resolve(Bangumi season) throws IOException {
            for(Video v:season.episodes) if(v.episodeId==destination)
                return v.progress(v.duration>0 && position/1000>=v.duration?0:position);
            throw new Transport.Failure("未找到记录对应的剧集");
        }
    }
    final List<Entry> rows=new ArrayList<>();
    Cursor next;

    enum Action {
        PAUSE("暂停云端观看记录","shadow/set"), RESUME("恢复云端观看记录","shadow/set"),
        REMOVE("删除所选云端记录","delete"), CLEAR("清空全部云端观看记录","clear");
        final String label,path;
        Action(String label,String path) { this.label=label; this.path=path; }
    }

    static final class Selection {
        final List<Entry> entries=new ArrayList<>();
        final Set<String> checked=new LinkedHashSet<>();
        Selection(CloudHistory history) {
            Set<String> seen=new HashSet<>();
            for(Entry entry:history.rows) if(entry.key!=null && seen.add(entry.key)) entries.add(entry);
        }
        void toggle(int index) {
            if(index==1) {
                if(checked.size()==entries.size()) checked.clear();
                else for(Entry row:entries) checked.add(row.key);
            } else {
                String id=entries.get(index-2).key;
                if(!checked.remove(id)) checked.add(id);
            }
        }
        String[] labels() {
            String[] result=new String[entries.size()+2];
            result[0]="删除所选    "+checked.size()+" / "+entries.size();
            result[1]=checked.size()==entries.size()?"取消全选":"全选本页可删除记录";
            for(int i=0;i<entries.size();i++) {
                Entry row=entries.get(i);
                result[i+2]=(checked.contains(row.key)?"☑  ":"□  ")+row.label();
            }
            return result;
        }
    }

    static boolean paused(Object value) throws IOException {
        if(value instanceof Boolean) return (Boolean)value;
        if(value instanceof Number) {
            double n=((Number)value).doubleValue();
            if(n==0 || n==1) return n==1;
        }
        throw new Transport.Failure("无法识别云端观看记录状态");
    }

    private static final String BASE="https://api.bilibili.com/x/v2/history/";

    static boolean status(Transport net,Account.Login who) throws Exception {
        CloudFavorites.check(who);
        Request req=Transport.request(BASE+"shadow?jsonp=jsonp")
                .header("Cookie","SESSDATA="+who.session.value()).build();
        Call call=net.start(req,15);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            JSONObject json=new JSONObject(new String(Transport.bounded(response.body().byteStream(),65536),"UTF-8"));
            CloudFavorites.check(who);
            int code=json.getInt("code");
            if(code!=0) throw new Transport.Failure(code==-101?"登录失效，请重新扫码":"查询失败（"+code+"）");
            return paused(json.opt("data"));
        } finally { net.finished(call); }
    }

    static Request write(Account.Login who,Action action,Set<String> ids) throws IOException {
        if(who==null || who.uid<=0 || !who.writable()) throw new Transport.Failure("请重新扫码登录");
        if(action==null || ids==null || (action==Action.REMOVE)==ids.isEmpty())
            throw new Transport.Failure("请重新选择观看记录");
        FormBody.Builder form=new FormBody.Builder().add("jsonp","jsonp").add("csrf",who.csrf);
        if(action==Action.REMOVE) {
            StringBuilder value=new StringBuilder();
            for(String id:ids) {
                if(id==null || !id.matches("(archive|pgc|live|article|article-list)_[1-9][0-9]{0,18}")) throw new Transport.Failure("无效的记录编号");
                if(value.length()>0) value.append(',');
                value.append(id);
            }
            form.add("kid",value.toString());
        } else if(action!=Action.CLEAR) form.add("switch",String.valueOf(action==Action.PAUSE));
        return Transport.request(BASE+action.path).header("Origin","https://www.bilibili.com")
                .header("Referer","https://www.bilibili.com/history")
                .header("Cookie","SESSDATA="+who.session.value()+"; bili_jct="+who.csrf)
                .post(form.build()).build();
    }

    static String path(String query,int page,Cursor cursor) {
        return path(query,page,cursor,false);
    }

    static String path(String query,int page,Cursor cursor,boolean live) {
        if(query.isEmpty()) return "web-interface/history/cursor?type="+(live?"live":"archive")+"&ps=20&max="+cursor.max+
                "&view_at="+cursor.time;
        String params=new HttpUrl.Builder().scheme("https").host("api.bilibili.com")
                .addQueryParameter("pn",String.valueOf(page)).addQueryParameter("keyword",query)
                .addQueryParameter("business","all").build().encodedQuery();
        return "web-interface/history/search?"+params;
    }

    static CloudHistory fetch(Catalog c,Account.Login who,String query,int page,Cursor cursor,boolean live) throws Exception {
        if(who==null || Account.currentLogin()!=who) throw new Transport.Failure("请重新登录");
        JSONObject data=c.data(path(query,page,cursor,live));
        if(Account.currentLogin()!=who) throw new Transport.Failure("登录状态已变化");
        CloudHistory result=parse(data,!query.isEmpty(),page);
        if(query.isEmpty()) for(Iterator<Entry> it=result.rows.iterator();it.hasNext();)
            if(it.next().kind.equals("live")!=live) it.remove();
        return result;
    }

    static CloudHistory parse(JSONObject data,boolean search,int page) throws Exception {
        CloudHistory result=new CloudHistory();
        JSONArray list=data.optJSONArray("list");
        if(list==null) return result;
        Set<String> seen=new HashSet<>();
        long max=0,time=0;
        for(int i=0;i<list.length();i++) {
            JSONObject item=list.optJSONObject(i);
            JSONObject h=item==null ? null : item.optJSONObject("history");
            if(h==null) continue;
            max=h.optLong("oid");
            time=item.optLong("view_at");
            String bv=h.optString("bvid");
            long cid=h.optLong("cid");
            String kind=h.optString("business");
            long ep=h.optLong("epid");
            String uri=item.optString("uri");
            if(ep<=0 && (kind.equals("pgc") || kind.equals("archive"))) ep=fromUri(uri,"ep");
            boolean seasonOnly=kind.equals("pgc") && ep<=0;
            boolean archive=kind.equals("archive") && ep<=0;
            long target;
            if(archive) {
                if(!Video.validId(bv) || cid<=0 || !seen.add(bv+"/"+cid)) continue;
                target=cid;
            } else {
                if(kind.equals("live") || kind.equals("article")) target=max;
                else if(kind.equals("article-list")) target=cid;
                else if(kind.equals("pgc") || kind.equals("archive")) target=seasonOnly?fromUri(uri,"ss"):ep;
                else continue;
                if(target<=0 || !seen.add(kind+(seasonOnly?"/ss":"/")+target)) continue;
            }
            long seconds=item.optLong("progress");
            int duration=Video.seconds(item.optString("duration"));
            int position=seconds>0 && seconds<=Integer.MAX_VALUE/1000 &&
                    (duration==0 || seconds<duration) ? (int)seconds*1000 : 0;
            String title=Video.clean(item.optString("title"));
            Video v=archive?new Video(bv,max,cid,title.isEmpty()?bv:title,Video.clean(item.optString("author_name")),
                    "",0,duration,Math.max(1,h.optInt("page",1)),Video.clean(item.optString("show_title")),position):null;
            result.rows.add(new Entry(v,kind,target,position,item,seasonOnly));
        }
        JSONObject cursor=data.optJSONObject("cursor");
        if(cursor!=null && !search) {
            max=cursor.optLong("max",max);
            time=cursor.optLong("view_at",time);
        }
        if(search) {
            if(list.length()>0 && data.optBoolean("has_more",true)) result.next=new Cursor(page,0);
        } else if(list.length()>0 && max>0 && time>0) result.next=new Cursor(max,time);
        return result;
    }
}
