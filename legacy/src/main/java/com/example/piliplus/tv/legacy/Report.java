package com.example.piliplus.tv.legacy;

import java.io.IOException;
import okhttp3.*;
import org.json.JSONObject;

final class Report {
    enum Kind { COMMENT, DYNAMIC, MEMBER }
    static final String[] FIELDS={"头像违规","昵称违规","签名违规"};
    static final String[] MEMBER={"色情低俗","不实信息","违禁","人身攻击","赌博诈骗","违规引流外链"};
    static final String[] COMMENT={"违法违规","色情","低俗","赌博诈骗","违法信息外链","涉政谣言","虚假不实信息*",
            "涉社会事件谣言","人身攻击","侵犯隐私","垃圾广告","引战","剧透","刷屏","视频不相关","违规抽奖","青少年不良信息","其他*"};
    static final String[] DYNAMIC={"垃圾广告","引战","色情","人身攻击","违法信息","涉政谣言","涉社会事件谣言","虚假不实信息","违法信息外链","其他*"};
    static final int[] COMMENT_IDS={9,2,10,12,23,19,22,20,7,15,1,4,5,3,8,18,17,0};
    static final int[] DYNAMIC_IDS={4,8,1,5,3,9,10,12,13,0};
    final Kind kind;
    final long uid,aid;
    final String id,title,subject;
    Report(Kind kind,long uid,long aid,String id,String subject) {
        this.kind=kind; this.uid=uid; this.aid=aid; this.id=id; this.subject=subject;
        title=kind==Kind.COMMENT?"举报评论":kind==Kind.DYNAMIC?"举报动态":"举报用户";
    }
    String[] reasons() { return kind==Kind.COMMENT?COMMENT:kind==Kind.DYNAMIC?DYNAMIC:MEMBER; }

    static String appeal(long aid) {
        if(aid<=0) throw new IllegalArgumentException();
        return "https://www.bilibili.com/appeal/?avid="+aid;
    }

    Request build(Account.Login who,int field,int index,String note) throws IOException {
        if(who==null || !who.writable() || who.uid<=0 || uid<=0 || who.uid==uid ||
                index<0 || index>=reasons().length || note.length()>200 ||
                (reasons()[index].endsWith("*") && note.trim().isEmpty())) throw new IOException();
        FormBody.Builder body=new FormBody.Builder();
        Request.Builder request;
        String origin="https://www.bilibili.com";
        if(kind==Kind.MEMBER) {
            if(field<0 || field>=FIELDS.length) throw new IOException();
            origin="https://space.bilibili.com";
            request=new Request.Builder().url("https://space.bilibili.com/ajax/report/add");
            body.add("mid",String.valueOf(uid)).add("reason",String.valueOf(field+1))
                    .add("reason_v2",String.valueOf(index+1)).add("csrf",who.csrf);
        } else {
            if(id==null || !id.matches("[1-9][0-9]{0,23}")) throw new IOException();
            if(kind==Kind.COMMENT) {
                if(aid<=0) throw new IOException();
                request=Transport.request("https://api.bilibili.com/x/v2/reply/report");
                body.add("add_blacklist","false").add("csrf",who.csrf).add("gaia_source","main_h5")
                        .add("oid",String.valueOf(aid)).add("platform","android")
                        .add("reason",String.valueOf(COMMENT_IDS[index])).add("rpid",id)
                        .add("scene","main").add("type","1");
                if(!note.isEmpty()) body.add("content",note);
            } else {
                request=Transport.request("https://api.bilibili.com/x/dynamic/feed/dynamic_report/add?csrf="+who.csrf);
                body.add("accused_uid",String.valueOf(uid)).add("dynamic_id",id)
                        .add("reason_type",String.valueOf(DYNAMIC_IDS[index]));
                if(!note.isEmpty()) body.add("reason_desc",note);
            }
        }
        return request.header("Cookie","SESSDATA="+who.session.value()+"; bili_jct="+who.csrf)
                .header("Origin",origin).header("Referer",origin+"/").header("User-Agent",Transport.DESKTOP)
                .post(body.build()).build();
    }

    boolean accepted(JSONObject json) {
        return kind==Kind.MEMBER?Boolean.TRUE.equals(json.opt("status")):
                json.opt("code") instanceof Number && json.optDouble("code")==0;
    }

    boolean send(Transport net,Account.Login who,int field,int index,String note) throws Exception {
        if(who!=Account.currentLogin()) throw new IOException();
        Call call=net.start(build(who,field,index,note),15);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            return accepted(new JSONObject(new String(Transport.bounded(response.body().byteStream(),65536),"UTF-8")));
        } finally { net.finished(call); }
    }
}
