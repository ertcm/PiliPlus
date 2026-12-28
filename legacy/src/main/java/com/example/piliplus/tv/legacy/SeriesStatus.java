package com.example.piliplus.tv.legacy;

import java.io.IOException;
import okhttp3.*;
import org.json.JSONObject;

final class SeriesStatus {
    static final String[] LABELS={"已追","想看","在看","看过"};
    final boolean followed;
    final int status;

    private static int flag(Object raw) {
        if(raw instanceof String && ((String)raw).matches("[0-3]")) return Integer.parseInt((String)raw);
        if(raw instanceof Number) {
            double n=((Number)raw).doubleValue();
            if(n>=0 && n<=3 && n==(int)n) return (int)n;
        }
        return -1;
    }

    SeriesStatus(JSONObject data) throws IOException {
        int follow=data==null?-1:flag(data.opt("follow"));
        if(follow!=0 && follow!=1) throw new Transport.Failure("暂时无法读取追番状态");
        followed=follow==1;
        status=followed?Math.max(0,flag(data.opt("follow_status"))):0;
    }

    static final class Page {
        final java.util.List<Bangumi.Slot> slots=new java.util.ArrayList<>();
        final boolean more;
        Page(JSONObject data,int page) throws Exception {
            org.json.JSONArray list=data.optJSONArray("list");
            int size=list==null?0:list.length();
            more=size>0 && (data.has("total")?data.optLong("total")>15L*page:size>=15);
            java.util.Set<Long> seen=new java.util.HashSet<>();
            for(int i=0;i<size;i++) {
                JSONObject row=list.optJSONObject(i);
                if(row==null) continue;
                long id=row.optLong("season_id");
                if(id<=0 || !seen.add(id)) continue;
                String progress=row.optString("progress","");
                if(progress.isEmpty() || "null".equals(progress)) progress=row.optString("renewal_time","");
                slots.add(new Bangumi.Slot(new JSONObject().put("season_id",id)
                        .put("title",row.optString("title")).put("pub_index",progress)));
            }
        }
    }

    static Page library(Catalog c,Account.Login who,int type,int filter,int page) throws Exception {
        CloudFavorites.check(who);
        if(type<1 || type>2 || filter<0 || filter>3 || page<1) throw new Transport.Failure("筛选参数无效");
        JSONObject data=c.data("space/bangumi/follow/list?vmid="+who.uid+"&type="+type+"&pn="+page+
                "&ps=15"+(filter==0?"":"&follow_status="+filter));
        CloudFavorites.check(who);
        return new Page(data,page);
    }

    static SeriesStatus read(Catalog c,Account.Login who,long season) throws Exception {
        CloudFavorites.check(who);
        if(season<=0) throw new Transport.Failure("剧集编号无效");
        Request request=Transport.request("https://api.bilibili.com/pgc/view/web/season/user/status?season_id="+season)
                .header("Cookie","SESSDATA="+who.session.value()).build();
        Call call=c.net.start(request,15);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            JSONObject json=new JSONObject(new String(Transport.bounded(response.body().byteStream(),262144),"UTF-8"));
            CloudFavorites.check(who);
            int code=json.getInt("code");
            if(code!=0) throw new Transport.Failure(code==-101?"登录失效，请重新扫码":"追番状态读取失败（"+code+"）");
            return new SeriesStatus(json.optJSONObject("result"));
        } finally { c.net.finished(call); }
    }

    Request change(Account.Login who,long season,int action) throws IOException {
        if(who==null || who.uid<=0 || !who.writable()) throw new Transport.Failure("请重新扫码登录");
        if(season<=0 || (followed ? action<1 || action>4 || action==status : action!=0))
            throw new Transport.Failure("请重新核对追番状态");
        String path=action==0?"add":action==4?"del":"status/update";
        FormBody.Builder body=new FormBody.Builder().add("season_id",String.valueOf(season)).add("csrf",who.csrf);
        if(action>=1 && action<=3) body.add("status",String.valueOf(action));
        return Transport.request("https://api.bilibili.com/pgc/web/follow/"+path)
                .header("Origin","https://www.bilibili.com")
                .header("Referer","https://www.bilibili.com/bangumi/play/ss"+season)
                .header("Cookie","SESSDATA="+who.session.value()+"; bili_jct="+who.csrf)
                .post(body.build()).build();
    }
}
