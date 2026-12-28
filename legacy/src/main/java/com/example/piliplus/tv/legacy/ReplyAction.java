package com.example.piliplus.tv.legacy;

import java.io.IOException;
import okhttp3.*;
import org.json.JSONObject;

final class ReplyAction {
    enum Kind { ADD, LIKE, UNLIKE, DELETE }

    static Request build(Account.Login who,Kind kind,long aid,long root,ReplyPage.Post post,String message)
            throws IOException {
        return build(who,kind,aid,root,post,message,java.util.Collections.emptyMap());
    }

    static Request build(Account.Login who,Kind kind,long aid,long root,ReplyPage.Post post,String message,
                         java.util.Map<String,Long> mentions) throws IOException {
        if(who==null || !who.writable()) throw new Transport.Failure("请在设置中重新扫码登录");
        if(aid<=0 || root<0 || (post==null && (kind!=Kind.ADD || root!=0))) throw new IOException();
        FormBody.Builder body=new FormBody.Builder().add("type","1").add("oid",String.valueOf(aid))
                .add("csrf",who.csrf);
        String target;
        if(post!=null && post.id<=0) throw new IOException();
        if(kind==Kind.ADD) {
            target="add";
            if(message==null || message.trim().isEmpty() || message.length()>1000) throw new IOException();
            body.add("message",message.trim());
            if(!mentions.isEmpty()) {
                for(java.util.Map.Entry<String,Long> entry:mentions.entrySet()) {
                    if(entry.getValue()<=0 || entry.getKey().isEmpty() ||
                            !message.contains("@"+entry.getKey())) throw new IOException();
                }
                body.add("at_name_to_mid",new JSONObject(mentions).toString());
            }
            if(post!=null) body.add("root",String.valueOf(root>0?root:post.id))
                    .add("parent",String.valueOf(post.id));
        } else {
            body.add("rpid",String.valueOf(post.id));
            if(kind==Kind.DELETE) {
                if(who.uid<=0 || post.uid!=who.uid) throw new IOException();
                target="del";
            } else {
                target="action";
                body.add("action",kind==Kind.LIKE?"1":"0");
            }
        }
        return Transport.request("https://api.bilibili.com/x/v2/reply/"+target)
                .header("Cookie","SESSDATA="+who.session.value()+"; bili_jct="+who.csrf)
                .header("Origin","https://www.bilibili.com").post(body.build()).build();
    }

    static long sentId(JSONObject result,long aid,long uid) {
        JSONObject data=result.optJSONObject("data");
        if(data==null) return 0;
        JSONObject reply=data.optJSONObject("reply");
        if(reply!=null && (reply.optLong("oid",aid)!=aid || reply.optLong("mid",uid)!=uid ||
                reply.optInt("type",1)!=1)) return 0;
        for(JSONObject source:new JSONObject[]{reply,data}) {
            if(source==null) continue;
            for(String field:new String[]{"rpid_str","rpid"}) {
                String raw=source.optString(field,"");
                if(!raw.matches("[1-9][0-9]{0,18}")) continue;
                try { return Long.parseLong(raw); } catch(NumberFormatException ignored) {}
            }
        }
        return 0;
    }

    static long send(Transport net,Account.Login who,Kind kind,long aid,long root,ReplyPage.Post post,
                     String message,java.util.Map<String,Long> mentions) throws Exception {
        if(who!=Account.currentLogin()) throw new Transport.Failure("账号已变化，请重新进入评论区");
        Call call=net.start(build(who,kind,aid,root,post,message,mentions),15);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            JSONObject result=new JSONObject(new String(Transport.bounded(response.body().byteStream(),512*1024),"UTF-8"));
            int code=result.getInt("code");
            if(code!=0) throw new Transport.Failure(code==-101 || code==-111?"登录已失效，请重新扫码":
                    "提交未成功（"+code+"）");
            return kind==Kind.ADD?sentId(result,aid,who.uid):0;
        } finally { net.finished(call); }
    }
}
