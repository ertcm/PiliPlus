package com.example.piliplus.tv.legacy;

import java.util.*;
import java.io.IOException;
import org.json.*;

final class VideoSummary {
    static final class Point {
        final int ms;
        final String label;
        Point(int ms,String title) { this.ms=ms; label=Video.time(ms/1000)+"    "+title; }
    }
    final String text;
    final List<Point> points=new ArrayList<>();

    static Map<String,String> params(Video video,long mid) throws IOException {
        if(video==null || !Video.validId(video.bvid) || video.cid<=0 || video.episodeId!=0)
            throw new Transport.Failure("仅普通投稿支持 AI 总结");
        Map<String,String> args=new HashMap<>();
        args.put("bvid",video.bvid);
        args.put("cid",String.valueOf(video.cid));
        if(mid>0) args.put("up_mid",String.valueOf(mid));
        return args;
    }

    static VideoSummary load(Catalog c,Video v,long mid,int duration) throws Exception {
        return new VideoSummary(c.signed("web-interface/view/conclusion/get",params(v,mid)),duration);
    }

    VideoSummary(JSONObject data,int duration) throws IOException {
        int code=data.optInt("code",-1);
        if(code==1) throw new Transport.Failure("AI 总结生成中，请稍后重试");
        JSONObject model=data.optJSONObject("model_result");
        if(code!=0 || model==null) throw new Transport.Failure("当前视频暂无 AI 总结");
        String summary=model.isNull("summary")?"":model.optString("summary").trim();
        StringBuilder body=new StringBuilder(summary.length()>16000?summary.substring(0,16000)+"…":summary);
        JSONArray outline=model.optJSONArray("outline");
        TreeMap<Integer,Point> sorted=new TreeMap<>();
        if(outline!=null) for(int i=0;i<Math.min(100,outline.length());i++) {
            JSONObject section=outline.optJSONObject(i);
            if(section==null) continue;
            String heading=section.isNull("title")?"":Video.clean(section.optString("title"));
            if(!heading.isEmpty()) body.append("\n\n· ").append(heading);
            JSONArray parts=section.optJSONArray("part_outline");
            if(parts==null) continue;
            for(int j=0;j<parts.length() && sorted.size()<300;j++) {
                JSONObject p=parts.optJSONObject(j);
                if(p==null || !(p.opt("timestamp") instanceof Number)) continue;
                double seconds=p.optDouble("timestamp");
                if(seconds<0 || seconds>Integer.MAX_VALUE/1000 || seconds!=(int)seconds) continue;
                int ms=(int)seconds*1000;
                if((duration>0 && ms>=duration) || sorted.containsKey(ms)) continue;
                String line=p.isNull("content")?"":Video.clean(p.optString("content"));
                String title=(heading+"    "+line).trim();
                if(!title.isEmpty()) sorted.put(ms,new Point(ms,title));
            }
        }
        points.addAll(sorted.values());
        if(body.length()==0 && points.isEmpty()) throw new Transport.Failure("当前视频暂无 AI 总结");
        text=body.length()==0?"暂无摘要，可查看分段内容。":body.toString().trim();
    }

    int current(int position) {
        int index=0;
        while(index+1<points.size() && points.get(index+1).ms<=position) index++;
        return index;
    }
}
