package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.*;
import okhttp3.*;
import org.json.*;

final class People {
    enum Kind {
        FOLLOW("我的关注","followings",20,"取消关注",2),
        FANS("我的粉丝","fans",20,"移除粉丝",7),
        BLOCKED("黑名单管理","blacks",50,"解除拉黑",6);
        final String label,path,action;
        final int size,act;
        Kind(String label,String path,int size,String action,int act) {
            this.label=label; this.path=path; this.size=size; this.action=action; this.act=act;
        }
    }

    final List<Catalog.Creator> users=new ArrayList<>();
    final Kind kind;
    final int page,total;
    final boolean frequent,more;

    People(Kind kind,int page,boolean frequent,JSONObject data) throws Exception {
        this.kind=kind; this.page=page; this.frequent=frequent;
        if(data==null || !data.has("list")) throw new IOException();
        total=data.optInt("total",-1);
        JSONArray list=data.isNull("list")?new JSONArray():data.getJSONArray("list");
        Set<Long> seen=new HashSet<>();
        for(int i=0;i<list.length();i++) {
            JSONObject row=list.optJSONObject(i);
            if(row==null) continue;
            long uid=row.optLong("mid");
            if(uid<=0 || !seen.add(uid)) continue;
            String name=row.isNull("uname")?"":row.optString("uname").trim();
            users.add(new Catalog.Creator(uid,name.isEmpty()?"用户":name));
        }
        more=!users.isEmpty() && (total>=0?(long)page*kind.size<total:list.length()>=kind.size);
    }

    static Request query(Account.Login who,Kind kind,int page,boolean frequent) throws IOException {
        if(page<1 || who==null || who.uid<=0) throw new IOException();
        String path=kind.path+"?pn="+page+"&ps="+kind.size;
        if(kind==Kind.BLOCKED) {
            if(!who.writable()) throw new Transport.Failure("请重新扫码登录");
            path+="&re_version=0&jsonp=jsonp&csrf="+who.csrf;
        } else path+="&vmid="+who.uid+"&order=desc&order_type="+(kind==Kind.FANS || frequent?"attention":"");
        return FollowGroups.request(who,path).build();
    }

    static People load(Transport net,Account.Login who,Kind kind,int page,boolean frequent) throws Exception {
        Object data=FollowGroups.call(net,who,query(who,kind,page,frequent));
        if(!(data instanceof JSONObject)) throw new IOException();
        return new People(kind,page,frequent,(JSONObject)data);
    }

    boolean contains(Catalog.Creator target) {
        for(Catalog.Creator user:users)
            if(user.mid==target.mid && user.author.equals(target.author)) return true;
        return false;
    }

    Request mutation(Account.Login who,Catalog.Creator target) throws Exception {
        if(who==null || who.uid<=0 || !who.writable() || who.uid==target.mid || !contains(target))
            throw new Transport.Failure("请核对当前账号与目标用户");
        String uid=String.valueOf(target.mid);
        HttpUrl url=HttpUrl.get(FollowGroups.BASE+"modify").newBuilder()
                .addQueryParameter("statistics","{\"appId\":100,\"platform\":5}")
                .addQueryParameter("x-bili-device-req-json","{\"platform\":\"web\",\"device\":\"pc\",\"spmid\":\"333.1387\"}").build();
        String extra=new JSONObject().put("entity","user").put("entity_id",target.mid)
                .put("fp",Transport.DESKTOP).toString();
        return Transport.request(url.toString()).header("User-Agent",Transport.DESKTOP)
                .header("Origin","https://space.bilibili.com").header("Referer","https://space.bilibili.com/"+uid+"/dynamic")
                .header("Cookie","SESSDATA="+who.session.value()+"; bili_jct="+who.csrf)
                .post(new FormBody.Builder().add("fid",uid).add("act",String.valueOf(kind.act))
                        .add("re_src","11").add("gaia_source","web_main").add("spmid","333.1387")
                        .add("extend_content",extra).add("csrf",who.csrf).build()).build();
    }

    void remove(Transport net,Account.Login who,Catalog.Creator target) throws Exception {
        Request req=mutation(who,target);
        if(!load(net,who,kind,page,frequent).contains(target))
            throw new Transport.Failure("列表已变化，未提交，请重新选择");
        FollowGroups.call(net,who,req);
    }
}
