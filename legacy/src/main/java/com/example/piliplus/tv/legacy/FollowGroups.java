package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.*;
import okhttp3.*;
import org.json.*;

final class FollowGroups {
    enum Action { CREATE, RENAME, DELETE, ASSIGN }
    static final String BASE="https://api.bilibili.com/x/relation/";
    final Map<Integer,String> names=new LinkedHashMap<>();
    final Map<Integer,Integer> counts=new HashMap<>();
    final Set<Integer> original=new LinkedHashSet<>();
    final Account.Login who;
    final long mid;

    static int integer(Object value) throws IOException {
        if(!(value instanceof Number) || ((Number)value).intValue()!=((Number)value).doubleValue())
            throw new Transport.Failure("无法核对分组编号");
        return ((Number)value).intValue();
    }

    FollowGroups(Account.Login who,long mid,JSONArray groups,JSONObject relation) throws Exception {
        this.who=who;
        this.mid=mid;
        if(groups==null || mid<0) throw new IOException();
        for(int i=0;i<groups.length();i++) {
            JSONObject group=groups.getJSONObject(i);
            int id=integer(group.get("tagid"));
            String name=group.getString("name").trim();
            if(name.isEmpty() || names.put(id,name)!=null) throw new IOException();
            counts.put(id,Math.max(0,group.optInt("count")));
        }
        if(mid==0) return;
        Relation state=Relation.parse(relation);
        if(state!=Relation.FOLLOWING && state!=Relation.MUTUAL)
            throw new Transport.Failure("请先关注该用户");
        if(!relation.has("tag")) throw new Transport.Failure("无法确认已选分组");
        if(relation.isNull("tag")) return;
        JSONArray selected=relation.getJSONArray("tag");
        for(int i=0;i<selected.length();i++) {
            int id=integer(selected.get(i));
            if(id==0) continue;
            if(!names.containsKey(id)) throw new Transport.Failure("分组已变化，请刷新");
            original.add(id);
        }
    }

    static Request.Builder request(Account.Login who,String path) throws IOException {
        if(who==null || who.uid<=0) throw new Transport.Failure("请先扫码登录");
        return Transport.request(BASE+path).header("Cookie","SESSDATA="+who.session.value())
                .header("Referer","https://space.bilibili.com/"+who.uid+"/fans/follow")
                .header("Origin","https://space.bilibili.com");
    }

    static Object call(Transport net,Account.Login who,Request req) throws Exception {
        if(who!=Account.currentLogin()) throw new Transport.Failure("账号已变化，请重新进入");
        Call call=net.start(req,15);
        try(Response response=call.execute()) {
            if(!response.isSuccessful() || response.body()==null) throw new IOException();
            JSONObject json=new JSONObject(new String(Transport.bounded(response.body().byteStream(),512*1024),"UTF-8"));
            int code=json.getInt("code");
            if(code!=0) throw new Transport.Failure(code==-101 || code==-111?"请重新扫码登录":"账号操作未完成（"+code+"）");
            if(who!=Account.currentLogin()) throw new Transport.Failure("账号已变化，请重新核对");
            return json.opt("data");
        } finally { net.finished(call); }
    }

    static FollowGroups read(Transport net,Account.Login who,long mid) throws Exception {
        JSONArray groups=(JSONArray)call(net,who,request(who,"tags").build());
        JSONObject relation=mid==0?null:(JSONObject)call(net,who,Relation.build(who,mid,null));
        return new FollowGroups(who,mid,groups,relation);
    }

    List<Catalog.Creator> members(Transport net,int id,int page) throws Exception {
        if(!names.containsKey(id) || page<1) throw new IOException();
        Object data=call(net,who,request(who,"tag?mid="+who.uid+"&tagid="+id+"&pn="+page+"&ps=20&order_type=").build());
        List<Catalog.Creator> list=new ArrayList<>();
        if(data==JSONObject.NULL) return list;
        if(!(data instanceof JSONArray)) throw new IOException();
        JSONArray rows=(JSONArray)data;
        for(int i=0;i<rows.length();i++) {
            JSONObject row=rows.getJSONObject(i);
            long uid=row.getLong("mid");
            if(uid<=0) throw new IOException();
            list.add(new Catalog.Creator(uid,row.getString("uname")));
        }
        return list;
    }

    boolean unchanged(FollowGroups current) {
        return who==current.who && mid==current.mid && names.equals(current.names) && original.equals(current.original);
    }

    boolean canRestore(FollowGroups current,Set<Integer> pending) {
        if(mid==0 || who!=current.who || mid!=current.mid || !original.equals(current.original)) return false;
        for(int id:pending)
            if(!names.containsKey(id) || !names.get(id).equals(current.names.get(id))) return false;
        for(int id:original)
            if(!names.get(id).equals(current.names.get(id))) return false;
        return true;
    }

    Request mutation(Action action,int group,String name,Set<Integer> selected) throws IOException {
        if(who==null || !who.writable()) throw new Transport.Failure("请重新扫码登录");
        FormBody.Builder body=new FormBody.Builder().add("csrf",who.csrf);
        String path;
        if(action==Action.ASSIGN) {
            if(mid<=0 || mid==who.uid || selected.contains(0) || !names.keySet().containsAll(selected) ||
                    selected.equals(original)) throw new IOException();
            StringBuilder ids=new StringBuilder();
            for(int id:names.keySet()) if(selected.contains(id)) {
                if(ids.length()>0) ids.append(',');
                ids.append(id);
            }
            path="tags/addUsers";
            body.add("fids",String.valueOf(mid)).add("tagids",ids.length()==0?"0":ids.toString());
        } else {
            if(action!=Action.CREATE) {
                if(mid!=0 || group<=0 || !names.containsKey(group)) throw new IOException();
                body.add("tagid",String.valueOf(group));
            }
            if(action!=Action.DELETE) {
                name=name.trim();
                if(name.isEmpty() || name.length()>16 || names.containsValue(name))
                    throw new Transport.Failure("分组名称为空、过长或已存在");
                body.add(action==Action.CREATE?"tag":"name",name);
            }
            path=action==Action.CREATE?"tag/create":action==Action.DELETE?"tag/del":"tag/update";
        }
        String url=HttpUrl.get(BASE+path).newBuilder().addQueryParameter("x-bili-device-req-json",
                "{\"platform\":\"web\",\"device\":\"pc\",\"spmid\":\"333.1387\"}").build().toString();
        return request(who,url.substring(BASE.length())).header("Cookie","SESSDATA="+who.session.value()+
                "; bili_jct="+who.csrf).post(body.build()).build();
    }

    void save(Transport net,Action action,int group,String name,Set<Integer> selected) throws Exception {
        Request write=mutation(action,group,name,selected);
        if(!unchanged(read(net,who,mid))) throw new Transport.Failure("分组已变化，未提交，请刷新后重试");
        call(net,who,write);
    }
}
