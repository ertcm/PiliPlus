package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.*;
import org.json.*;
import okhttp3.HttpUrl;

final class Live {
    static final String[] AREAS={"网游","手游","单机游戏","娱乐","电台","虚拟主播","生活","知识","聊天室","赛事","互动玩法","购物"};
    static final int[] IDS={2,3,6,1,5,9,10,11,14,13,15,16};
    static final int[] QUALITY={80,150,250,400,10000};
    static final String[] LABELS={"流畅","高清","超清","蓝光","原画"};
    final long id;
    final String title, cover, host, topic;
    Live(long id,String title) { this(id,title,"","",""); }
    private Live(long id,String title,String cover,String host,String topic) {
        this.id=id;
        this.title=title;
        this.cover=cover;
        this.host=host;
        this.topic=topic;
    }

    static JSONObject api(Catalog c,String path,Map<String,String> params) throws Exception {
        String url="https://api.live.bilibili.com/xlive/"+path+"?"+c.signedQuery(params);
        JSONObject reply=new JSONObject(new String(c.net.getPublic(url,2097152,false),"UTF-8"));
        if(reply.optInt("code",-1)!=0) throw new Transport.Failure("直播接口返回 "+reply.optInt("code",-1));
        return reply.getJSONObject("data");
    }

    static List<Live> rooms(Catalog c,int area,int page) throws Exception {
        return rooms(c,area,0,page);
    }

    static List<Live> rooms(Catalog c,int area,int child,int page) throws Exception {
        String url="https://api.live.bilibili.com/room/v3/area/getRoomList?parent_area_id="+area+
                "&area_id="+child+"&sort_type=online&page="+page+"&page_size=20&platform=web";
        JSONObject reply=new JSONObject(new String(c.net.getPublic(url,2097152,false),"UTF-8"));
        if(reply.optInt("code",-1)!=0) throw new Transport.Failure("直播列表返回 "+reply.optInt("code",-1));
        return parseRooms(reply.getJSONObject("data").optJSONArray("list"));
    }

    static List<Live> parseRooms(JSONArray list) {
        List<Live> result=new ArrayList<>();
        Set<Long> seen=new HashSet<>();
        if(list!=null) for(int i=0;i<list.length();i++) {
            JSONObject r=list.optJSONObject(i);
            if(r==null) continue;
            long id=r.optLong("roomid",r.optLong("room_id"));
            if(id<=0 || !seen.add(id)) continue;
            String host=Video.clean(r.optString("uname"));
            String topic=Video.clean(r.optString("title"));
            String art=r.optString("cover");
            if(art.isEmpty()) art=r.optString("user_cover",r.optString("keyframe"));
            result.add(new Live(id,host+"    "+topic,art,host,topic));
        }
        return result;
    }

    static String qualityName(int qn) {
        for(int i=0;i<QUALITY.length;i++) if(QUALITY[i]==qn) return LABELS[i];
        return qn>0?"QN "+qn:"未知";
    }

    static final class Routes {
        final List<String> urls=new ArrayList<>();
        final List<Integer> actual=new ArrayList<>();
        final List<Set<Integer>> accepted=new ArrayList<>();
        final long anchor;
        Routes(long anchor) { this.anchor=anchor; }

        String choices(int route) {
            if(route<0 || route>=actual.size() || route>=accepted.size()) return "未获取到可选档位";
            StringBuilder text=new StringBuilder();
            for(int value:QUALITY) if(accepted.get(route).contains(value)) {
                if(text.length()>0) text.append("、");
                text.append(qualityName(value));
            }
            return text.length()==0?"未获取到可选档位":"当前线路可选  "+text;
        }

        int lowest() {
            if(actual.isEmpty()) return 0;
            return Collections.min(actual);
        }

        int lower(int requested) {
            int min=lowest();
            for(int q:QUALITY) if(q<min && q!=requested)
                for(Set<Integer> values:accepted) if(values.contains(q)) return q;
            return 0;
        }

        void add(String url,JSONObject codec) {
            if(urls.contains(url)) return;
            urls.add(url);
            actual.add(Math.max(0,codec.optInt("current_qn")));
            Set<Integer> available=new TreeSet<>();
            accepted.add(available);
            JSONArray allowed=codec.optJSONArray("accept_qn");
            if(allowed!=null) for(int i=0;i<allowed.length();i++) {
                int q=allowed.optInt(i);
                if(q>0) available.add(q);
            }
        }

        void below(int ceiling) {
            for(int i=urls.size()-1;i>=0;i--) {
                if(actual.get(i)>0 && actual.get(i)<ceiling) continue;
                urls.remove(i);
                actual.remove(i);
                accepted.remove(i);
            }
        }
    }

    static Routes routes(Catalog c,long id,int qn) throws Exception {
        Map<String,String> p=new HashMap<>();
        p.put("room_id",String.valueOf(id));
        p.put("protocol","0,1");
        p.put("format","0,1,2");
        p.put("codec","0");
        p.put("qn",String.valueOf(qn));
        p.put("platform","web");
        p.put("ptype","8");
        p.put("web_location","444.8");
        JSONObject data=api(c,"web-room/v2/index/getRoomPlayInfo",p);
        if(data.optInt("live_status",1)!=1) throw new Transport.Failure("该直播间暂未开播");
        JSONObject info=data.optJSONObject("playurl_info");
        if(info==null) throw new Transport.Failure("未获取到直播播放信息");
        Routes result=parseRoutes(info.getJSONObject("playurl").getJSONArray("stream"),LiveMedal.number(data,"uid"));
        if(result.urls.isEmpty()) throw new Transport.Failure("当前直播间没有兼容的 HLS 视频流");
        return result;
    }

    static List<String> parse(JSONArray streams) {
        return parseRoutes(streams,0).urls;
    }

    static Routes parseRoutes(JSONArray streams,long anchor) {
        Routes result=new Routes(anchor);
        for(int i=0;i<streams.length();i++) {
            JSONObject stream=streams.optJSONObject(i);
            if(stream==null || !"http_hls".equals(stream.optString("protocol_name"))) continue;
            JSONArray formats=stream.optJSONArray("format");
            if(formats==null) continue;
            for(int j=0;j<formats.length();j++) {
                JSONObject format=formats.optJSONObject(j);
                if(format==null || !"ts".equals(format.optString("format_name"))) continue;
                JSONArray codecs=format.optJSONArray("codec");
                if(codecs==null) continue;
                for(int k=0;k<codecs.length();k++) {
                    JSONObject codec=codecs.optJSONObject(k);
                    if(codec==null || !"avc".equals(codec.optString("codec_name"))) continue;
                    String base=codec.optString("base_url");
                    JSONArray hosts=codec.optJSONArray("url_info");
                    if(hosts==null || !base.startsWith("/") || !base.contains(".m3u8")) continue;
                    for(int h=0;h<hosts.length() && result.urls.size()<6;h++) {
                        JSONObject node=hosts.optJSONObject(h);
                        if(node==null) continue;
                        HttpUrl u=HttpUrl.parse(node.optString("host")+base+node.optString("extra"));
                        if(u!=null && u.isHttps() && u.port()==443 && u.username().isEmpty() &&
                                u.password().isEmpty() && u.fragment()==null &&
                                (u.host().endsWith(".bilivideo.com") || u.host().endsWith(".bilivideo.cn")
                                || u.host().endsWith(".bilivideo.net"))) result.add(u.toString(),codec);
                    }
                }
            }
        }
        return result;
    }
}
