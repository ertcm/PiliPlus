package com.example.piliplus.tv.legacy;

import java.util.*;
import java.io.IOException;
import okhttp3.*;
import org.json.*;

final class Inbox {
    private static final String ROOT="https://api.vc.bilibili.com/";
    static final String SESSIONS="session_svr/v1/session_svr/get_sessions";
    static final String MESSAGES="svr_sync/v1/svr_sync/fetch_session_msgs";
    private static final String SETTINGS="link_setting/v1/link_setting/";
    final Account.Login owner;
    final long peer;
    final List<Item> items=new ArrayList<>();
    long next;
    final long before;

    static final class Item {
        final long uid;
        final String label;
        String body;
        String photo,recallKey,lastKey;
        boolean pinned;
        long ack,sequence;
        Item(long uid,String label,String body) { this.uid=uid; this.label=label; this.body=body; }
    }

    // Remember the identity of a row or command, never a message body or a page.
    static final class Focus {
        static final Focus FIRST=new Focus(0,0);
        static final Focus MORE=new Focus(-1,0);
        static final Focus REFRESH=new Focus(-2,0);
        private final long id;
        private final int index;

        private Focus(long id,int index) { this.id=id; this.index=index; }
        static Focus row(Item item,int index) { return new Focus(key(item),index); }
        private static long key(Item item) { return item.sequence>0?item.sequence:item.uid; }

        int position(List<Item> rows,boolean more) {
            if(this==REFRESH) return rows.size()+(more?1:0);
            if(this==MORE) return more?rows.size():Math.max(0,rows.size()-1);
            if(this==FIRST) return 0;
            for(int i=0;i<rows.size();i++) if(key(rows.get(i))==id) return i;
            return Math.max(0,Math.min(index,rows.size()-1));
        }
    }

    static boolean hidden(JSONObject row) {
        return row!=null && (row.optInt("msg_status")==1 || row.optBoolean("sys_cancel") || row.optInt("sys_cancel")==1);
    }

    static String photo(JSONObject row) {
        if(row.optInt("msg_type")!=2 || hidden(row)) return null;
        JSONObject data=row.optJSONObject("content");
        if(data==null) try { data=new JSONObject(row.optString("content")); }
        catch(JSONException malformed) { return null; }
        return ReplyPage.Post.image(data.optString("url"));
    }

    static String text(JSONObject message) {
        if(hidden(message)) return "[消息已撤回]";
        if(message==null) return "暂无消息";
        int type=message.optInt("msg_type");
        switch(type) {
            case 1:
                JSONObject data=message.optJSONObject("content");
                if(data==null) try { data=new JSONObject(message.optString("content")); }
                catch(JSONException malformed) { return "[无法显示的文本]"; }
                String body=data.optString("content","").trim();
                return body.isEmpty()?"[空消息]":body;
            case 2: return "[图片]";
            case 5: return "[撤回消息]";
            case 7: return "[分享]";
            default: return "[暂不支持的消息]";
        }
    }

    static long number(JSONObject json,String key) {
        try { return Long.parseLong(json.optString(key)); }
        catch(NumberFormatException bad) { return 0; }
    }

    Inbox(Account.Login login,long peer,long before,JSONObject data) throws IOException {
        this(login,peer,before,data,new HashSet<String>());
    }

    Inbox(Account.Login login,long peer,long before,JSONObject data,Set<String> withdrawn) throws IOException {
        owner=login; this.peer=peer; this.before=before;
        boolean list=peer==0;
        String key=list?"session_list":"messages";
        JSONArray rows=data.optJSONArray(key);
        if(rows==null && !data.has(key)) throw new Transport.Failure("未取得私信列表");
        if(rows==null || rows.length()==0) return;
        if(!list) for(int i=0;i<rows.length();i++) {
            JSONObject row=rows.optJSONObject(i);
            if(row==null || row.optInt("msg_type")!=5) continue;
            String keyValue=row.optString("content");
            if(keyValue.matches("[1-9][0-9]{0,19}")) withdrawn.add(keyValue);
        }
        long cursor=Long.MAX_VALUE;
        Set<Long> seen=new HashSet<>();
        for(int i=0;i<rows.length();i++) {
            JSONObject row=rows.optJSONObject(i);
            if(row==null) continue;
            long pos=number(row,list?"session_ts":"msg_seqno");
            if(pos>0 && (before==0 || pos<before)) cursor=Math.min(cursor,pos);
            long uid=number(row,list?"talker_id":"sender_uid");
            if(uid<=0) continue;
            if(list) {
                if(row.optInt("session_type")!=1 || !seen.add(uid)) continue;
                int unread=row.optInt("unread_count");
                String name=row.optString("name","").trim();
                String label=(number(row,"top_ts")>0?"[置顶] ":"")+(unread>0?"["+unread+" 未读] ":"")+
                        (name.isEmpty()?"UID "+uid:name+" · "+uid);
                Item conversation=new Item(uid,label,text(row.optJSONObject("last_msg")));
                JSONObject last=row.optJSONObject("last_msg");
                conversation.lastKey=last==null?"":last.optString("msg_key");
                conversation.pinned=number(row,"top_ts")>0;
                conversation.ack=unread>0?number(row,"max_seqno"):0;
                items.add(conversation);
            } else {
                long receiver=number(row,"receiver_id");
                if(!((uid==peer && receiver==login.uid) || (uid==login.uid && receiver==peer))
                        || row.optInt("receiver_type",1)!=1 || pos<=0 || (before>0 && pos>=before) || !seen.add(pos)) continue;
                long time=number(row,"timestamp");
                String date=time>0 && time<10000000000L?new java.text.SimpleDateFormat("yyyy-MM-dd HH:mm",Locale.CHINA)
                        .format(new Date(time*1000)):"";
                if(row.optInt("msg_type")==5) continue;
                boolean removed=withdrawn.contains(row.optString("msg_key"));
                Item item=new Item(uid,(uid==login.uid?"我":"对方")+"    "+date,removed?"[消息已撤回]":text(row));
                item.sequence=pos;
                if(!removed) item.photo=photo(row);
                String keyValue=row.optString("msg_key");
                if(!removed && uid==login.uid && !hidden(row) && keyValue.matches("[1-9][0-9]{0,19}"))
                    item.recallKey=keyValue;
                items.add(item);
            }
        }
        if(cursor!=Long.MAX_VALUE && (data.optInt("has_more")==1 || data.optBoolean("has_more"))) next=cursor;
    }

    static Request.Builder base(Account.Login login,String path) throws IOException {
        if(login==null || login.uid<=0) throw new Transport.Failure("请先扫码登录");
        if(!path.equals(SESSIONS) && !path.equals(MESSAGES) && !path.equals("web_im/v1/web_im/send_msg") &&
                !path.matches("session_svr/v1/session_svr/(set_top|remove_session|update_ack)") &&
                !path.matches("link_setting/v1/link_setting/(get_msg_dnd|get_session_ss|set_msg_dnd|set_push_ss)"))
            throw new IOException();
        if(!login.session.matches(HttpUrl.get(ROOT+path))) throw new Transport.Failure("当前登录不支持私信");
        return new Request.Builder().url(ROOT+path).header("Referer","https://message.bilibili.com/")
                .header("Origin","https://message.bilibili.com")
                .header("Cookie","SESSDATA="+login.session.value()+(login.writable()?"; bili_jct="+login.csrf:""));
    }

    static JSONObject call(Catalog c,Account.Login login,Request request) throws Exception {
        if(login==null || login!=Account.currentLogin()) throw new Transport.Failure("账号已变化");
        Call call=c.net.start(request,15);
        try(Response res=call.execute()) {
            if(!res.isSuccessful() || res.body()==null) throw new Transport.Failure("私信请求失败（HTTP "+res.code()+"）");
            JSONObject json=new JSONObject(new String(Transport.bounded(res.body().byteStream(),524288),"UTF-8"));
            int code=json.getInt("code");
            if(code!=0) throw new Transport.Failure(code==-101?"请重新扫码登录":"私信请求失败（"+code+"）");
            if(login!=Account.currentLogin()) throw new Transport.Failure("账号已变化");
            JSONObject data=json.optJSONObject("data");
            return data==null?new JSONObject():data;
        } finally { c.net.finished(call); }
    }

    static Inbox load(Catalog c,Account.Login login,long peer,long before,Set<String> withdrawn) throws Exception {
        Map<String,String> p=new TreeMap<>();
        p.put("build","0"); p.put("mobi_app","web"); p.put("session_type","1");
        if(peer==0) {
            p.put("group_fold","1"); p.put("unfollow_fold","0"); p.put("sort_rule","2");
            if(before>0) p.put("end_ts",Long.toString(before));
        } else {
            p.put("talker_id",Long.toString(peer)); p.put("size","20");
            p.put("sender_device_id","1"); p.put("web_location","333.1296");
            if(before>0) p.put("end_seqno",Long.toString(before));
        }
        String path=peer==0?SESSIONS:MESSAGES;
        Request req=base(login,path).url(ROOT+path+"?"+c.signedQuery(p)).build();
        return new Inbox(login,peer,before,call(c,login,req),withdrawn);
    }

    static Request setting(Account.Login who,long peer,boolean push,int value) throws IOException {
        if(peer<=0 || who==null || peer==who.uid || !who.writable() || value< -1 || value>1)
            throw new Transport.Failure("请核对聊天对象并重新登录");
        String path=SETTINGS+(push?(value<0?"get_session_ss":"set_push_ss"):(value<0?"get_msg_dnd":"set_msg_dnd"));
        Request.Builder b=base(who,path);
        if(value<0) return b.url(ROOT+path+"?build=0&mobi_app=web&"+
                (push?"talker_uid=":"own_uid="+who.uid+"&uids_str=")+peer).build();
        FormBody.Builder form=new FormBody.Builder().add("build","0").add("mobi_app","web")
                .add("csrf_token",who.csrf).add("csrf",who.csrf).add("setting",Integer.toString(value));
        if(push) form.add("talker_uid",Long.toString(peer));
        else form.add("uid",Long.toString(who.uid)).add("dnd_uid",Long.toString(peer));
        return b.post(form.build()).build();
    }

    static int state(JSONObject data,boolean push,long peer) throws IOException {
        if(!push) {
            JSONArray values=data.optJSONArray("uid_settings");
            data=values!=null && values.length()==1?values.optJSONObject(0):null;
            if(data==null || (data.has("uid") && number(data,"uid")!=peer)) throw new Transport.Failure("无法确认免打扰状态");
        }
        long value=number(data,push?"push_setting":"setting");
        String raw=data.optString(push?"push_setting":"setting");
        if(!raw.equals("0") && !raw.equals("1")) throw new Transport.Failure("未取得聊天设置");
        return (int)value;
    }

    static void redact(Item conversation,Set<String> withdrawn) {
        if(withdrawn.isEmpty()) return;
        if(conversation.lastKey==null || conversation.lastKey.isEmpty()) conversation.body="[请刷新查看摘要]";
        else if(withdrawn.contains(conversation.lastKey)) conversation.body="[消息已撤回]";
    }

    enum Action {
        PIN("置顶私信","set_top"), UNPIN("取消置顶","set_top"),
        REMOVE("删除会话","remove_session"), READ("标为已读","update_ack"), RECALL("撤回私信","send_msg");
        final String label,path;
        Action(String label,String method) {
            this.label=label;
            path=method.equals("send_msg")?"web_im/v1/web_im/send_msg":"session_svr/v1/session_svr/"+method;
        }
    }

    List<Action> actions(Item item) {
        List<Action> result=new ArrayList<>();
        if(owner==null || !owner.writable() || item==null || !items.contains(item)) return result;
        if(peer==0 && item.uid!=owner.uid && item.uid>0) {
            result.add(item.pinned?Action.UNPIN:Action.PIN);
            if(item.ack>0) result.add(Action.READ);
            result.add(Action.REMOVE);
        } else if(peer>0 && peer!=owner.uid && item.uid==owner.uid && item.recallKey!=null) {
            result.add(Action.RECALL);
        }
        return result;
    }

    Map<String,String> fields(Item item,Action action) throws IOException {
        if(!actions(item).contains(action)) throw new Transport.Failure("当前消息不支持该操作");
        Map<String,String> fields=new TreeMap<>();
        fields.put("build","0"); fields.put("mobi_app","web");
        fields.put("csrf",owner.csrf); fields.put("csrf_token",owner.csrf);
        if(action==Action.RECALL) {
            messageFields(fields,owner,peer,5,item.recallKey);
        } else {
            fields.put("talker_id",Long.toString(item.uid));
            fields.put("session_type","1");
            if(action==Action.READ) fields.put("ack_seqno",Long.toString(item.ack));
            if(action==Action.PIN || action==Action.UNPIN) fields.put("op_type",action==Action.PIN?"0":"1");
        }
        return fields;
    }

    Request mutation(Catalog c,Item item,Action action) throws Exception {
        Map<String,String> params=fields(item,action);
        if(action==Action.RECALL) return messageRequest(c,owner,peer,params);
        Request.Builder request=base(owner,action.path);
        return request.post(RequestBody.create(MediaType.parse("application/x-www-form-urlencoded"),
                c.signedQuery(params))).build();
    }

    static String validateText(String draft) throws IOException {
        if(draft==null || draft.trim().isEmpty()) throw new Transport.Failure("请输入消息内容");
        String text=draft.trim();
        if(text.codePointCount(0,text.length())>500) throw new Transport.Failure("消息不能超过 500 字");
        return text;
    }

    static Request send(Catalog c,Account.Login owner,long peer,String draft) throws Exception {
        if(owner==null || !owner.writable() || owner.uid<=0 || peer<=0 || peer==owner.uid)
            throw new Transport.Failure("无法向该账号发送私信");
        String content=new JSONObject().put("content",validateText(draft)).toString();
        Map<String,String> params=new TreeMap<>();
        params.put("build","0"); params.put("mobi_app","web");
        params.put("csrf",owner.csrf); params.put("csrf_token",owner.csrf);
        messageFields(params,owner,peer,1,content);
        return messageRequest(c,owner,peer,params);
    }

    private static void messageFields(Map<String,String> fields,Account.Login owner,long peer,int type,String content) {
        fields.put("msg[sender_uid]",Long.toString(owner.uid));
        fields.put("msg[receiver_id]",Long.toString(peer));
        fields.put("msg[receiver_type]","1");
        fields.put("msg[msg_type]",String.valueOf(type));
        fields.put("msg[msg_status]","0");
        fields.put("msg[timestamp]",Long.toString(System.currentTimeMillis()/1000));
        fields.put("msg[dev_id]",UUID.randomUUID().toString().toUpperCase(Locale.US));
        fields.put("msg[new_face_version]","1");
        fields.put("msg[content]",content);
        fields.put("from_firework","0");
    }

    private static Request messageRequest(Catalog c,Account.Login owner,long peer,Map<String,String> params) throws Exception {
        String path=Action.RECALL.path;
        Request.Builder request=base(owner,path);
        Map<String,String> query=new TreeMap<>();
        query.put("w_sender_uid",Long.toString(owner.uid));
        query.put("w_receiver_id",Long.toString(peer));
        query.put("w_dev_id",params.get("msg[dev_id]"));
        request.url(ROOT+path+"?"+c.signedQuery(query));
        FormBody.Builder body=new FormBody.Builder();
        for(Map.Entry<String,String> field:params.entrySet()) body.add(field.getKey(),field.getValue());
        return request.post(body.build()).build();
    }
}
