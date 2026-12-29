package com.example.piliplus.tv.legacy;

import java.util.*;
import java.io.IOException;
import org.json.*;

final class Bangumi {
    static final class Slot {
        final long season,episode;
        final String caption, title, image, badge, subtitle;
        Slot(JSONObject row) {
            season=row.optLong("season_id");
            episode=row.optLong("episode_id");
            title=Video.clean(row.optString("title"));
            badge=Video.clean(row.optString("pub_time"));
            subtitle=Video.clean(row.optString("pub_index"));
            image=row.optString("square_cover",row.optString("cover"));
            caption=Video.clean(badge+"    "+title+"    "+subtitle);
        }
    }
    static final class Day {
        final String name;
        final boolean today;
        final List<Slot> slots=new ArrayList<>();
        Day(JSONObject row) {
            today=row.optInt("is_today")==1;
            int weekday=row.optInt("day_of_week");
            name=(today?"今天    ":"")+row.optString("date")+
                    (weekday>=1 && weekday<=7?"    周"+"一二三四五六日".charAt(weekday-1):"");
            JSONArray episodes=row.optJSONArray("episodes");
            if(episodes!=null) for(int i=0;i<episodes.length();i++) {
                JSONObject e=episodes.optJSONObject(i);
                if(e!=null && e.optLong("season_id")>0) slots.add(new Slot(e));
            }
        }
    }

    static JSONObject request(Catalog c,String path) throws IOException,JSONException {
        String url="https://api.bilibili.com/pgc/"+path;
        JSONObject json=new JSONObject(new String(c.net.getPublic(url,4*1024*1024,false),"UTF-8"));
        int code=json.optInt("code",-1);
        if(code==-101) throw new Transport.Failure("请先到设置扫码登录");
        if(code==-352 || code==-412) throw new Transport.Failure("接口需要验证，请稍后重试");
        if(code!=0) throw new Transport.Failure(Video.clean(json.optString("message","番剧接口错误"))+" ("+code+")");
        return json;
    }

    static List<Day> timeline(Catalog c,int type) throws Exception {
        JSONArray days=request(c,"web/timeline?types="+type+"&before=3&after=3").getJSONArray("result");
        List<Day> result=new ArrayList<>();
        for(int i=0;i<days.length();i++) if(days.optJSONObject(i)!=null) result.add(new Day(days.getJSONObject(i)));
        return result;
    }

    final long id,mediaId;
    final String followLabel;
    final String title,description;
    final List<Video> episodes=new ArrayList<>();
    final List<Slot> related=new ArrayList<>();

    Bangumi(JSONObject data,long season) throws JSONException {
        id=season;
        mediaId=data.optLong("media_id");
        int type=data.optInt("type",1);
        followLabel=type==1 || type==4?"追番":"追剧";
        title=Video.clean(data.optString("title"));
        JSONObject rating=data.optJSONObject("rating");
        description=(rating==null?"":rating.optString("score")+" 分    ")+Video.clean(data.optString("evaluate"));
        JSONArray rows=data.optJSONArray("episodes");
        Set<Long> seen=new HashSet<>();
        if(rows!=null) for(int i=0;i<rows.length();i++) {
            JSONObject e=rows.optJSONObject(i);
            if(e==null || e.optLong("id")<=0 || e.optLong("cid")<=0 || !Video.validId(e.optString("bvid")) ||
                    !seen.add(e.optLong("id"))) continue;
            String badge=e.optString("badge");
            String part=Video.clean((badge.isEmpty()?"":"["+badge+"] ")+e.optString("title")+"    "+e.optString("long_title"));
            JSONObject row=new JSONObject().put("seasonId",season).put("episodeId",e.optLong("id"))
                    .put("bvid",e.getString("bvid")).put("aid",e.optLong("aid")).put("cid",e.optLong("cid"))
                    .put("title",title+" · "+part).put("author",title).put("part",part).put("page",i+1)
                    .put("duration",e.optLong("duration")/1000).put("pubdate",e.optLong("pub_time"))
                    .put("pic",e.optString("cover",data.optString("cover")));
            episodes.add(Video.parse(row));
        }
        JSONArray seasons=data.optJSONArray("seasons");
        if(seasons!=null) for(int i=0;i<seasons.length();i++) {
            JSONObject s=seasons.optJSONObject(i);
            if(s!=null && s.optLong("season_id")>0 && s.optLong("season_id")!=season)
                related.add(new Slot(new JSONObject().put("season_id",s.getLong("season_id"))
                        .put("cover",s.optString("cover")).put("title",s.optString("season_title",s.optString("title")))));
        }
    }

    static Bangumi byEpisode(Catalog c,long episode) throws IOException,JSONException {
        JSONObject result=request(c,"view/web/season?ep_id="+episode).getJSONObject("result");
        long id=result.optLong("season_id");
        if(id<=0) throw new Transport.Failure("未取得剧集所属的季度");
        return new Bangumi(result,id);
    }

    static Bangumi season(Catalog c,long id) throws IOException,JSONException {
        return new Bangumi(request(c,"view/web/season?season_id="+id).getJSONObject("result"),id);
    }

    Catalog.Detail detail(Video current) throws IOException {
        for(Video e:episodes) if(e.episodeId==current.episodeId)
            return new Catalog.Detail(e,Collections.singletonList(e),episodes,description,0);
        throw new Transport.Failure("本集已不在剧集列表中");
    }

    static JSONObject stream(Catalog c,Video v,int quality) throws IOException,JSONException {
        return stream(c,v,quality,false);
    }

    static JSONObject stream(Catalog c,Video v,int quality,boolean dual) throws IOException,JSONException {
        Map<String,String> args=new HashMap<>();
        args.put("ep_id",String.valueOf(v.episodeId));
        args.put("season_id",String.valueOf(v.seasonId));
        args.put("cid",String.valueOf(v.cid));
        args.put("bvid",v.bvid);
        args.put("qn",String.valueOf(quality));
        args.put("fnval",dual?"16":"1");
        args.put("fnver","0");
        args.put("fourk","0");
        args.put("biz_type","ogv");
        args.put("scene","normal");
        args.put("from_client","BROWSER");
        args.put("drm_tech_type","0");
        args.put("app_id","100");
        args.put("web_location","1315873");
        String url="https://api.bilibili.com/ogv/player/playview?"+c.signedQuery(args);
        JSONObject payload=new JSONObject(new String(c.net.getPublic(url,2*1024*1024,false),"UTF-8"));
        JSONObject data=payload.optJSONObject("data");
        if(payload.optInt("code")==0 && data!=null) {
            JSONObject arc=data.optJSONObject("arc");
            JSONObject stream=data.optJSONObject("video_info");
            if(protectedMedia(arc) || protectedMedia(stream))
                throw new Transport.Failure("本集需要受保护的播放环境");
            if(stream!=null && (dual ? stream.optJSONObject("dash")!=null : stream.optJSONArray("durl")!=null)) return stream;
        }
        JSONObject result=request(c,"player/web/v2/playurl?ep_id="+v.episodeId+"&cid="+v.cid+
                "&qn="+quality+"&fnval="+(dual?"16":"1")+"&fnver=0&fourk=0").optJSONObject("result");
        JSONObject info=result==null?null:result.optJSONObject("video_info");
        if(info==null || protectedMedia(info))
            throw new Transport.Failure("当前账号或设备无法播放本集，请检查观看权限和片源");
        return info;
    }

    static boolean protectedMedia(JSONObject data) {
        return data!=null && (data.optInt("is_drm")!=0 || data.optBoolean("is_drm"));
    }
}
