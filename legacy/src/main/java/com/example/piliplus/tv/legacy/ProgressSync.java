package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.concurrent.*;
import okhttp3.*;
import org.json.JSONObject;

/** Only current, explicitly enabled accounts can send. Never replay after process death. */
final class ProgressSync {
    private static final ExecutorService worker=Executors.newSingleThreadExecutor();
    private static final LinkedHashMap<String,ProgressSync> pending=new LinkedHashMap<>();
    private static Transport active;
    private static boolean running;
    private static volatile String state="等待播放";
    private final Account.Login owner;
    private final Preferences prefs;
    private final Video video;
    private final int seconds;

    private ProgressSync(Account.Login owner,Preferences prefs,Video video,int seconds) {
        this.owner=owner;
        this.prefs=prefs;
        this.video=video;
        this.seconds=seconds;
    }

    static String status() { return state; }

    static int progress(int position,int duration,boolean ended,boolean shortened,boolean offline,
                        boolean preview,boolean seeking) {
        if(offline || preview || seeking || position<=0) return 0;
        if(ended && !shortened && duration>0 && Math.abs((long)duration-position)<=1000) return -1;
        return position/1000;
    }

    static Request request(Account.Login who,Video v,int elapsed) throws IOException {
        if(who==null || who.uid<=0 || !who.writable() || v==null || !Video.validId(v.bvid) ||
                v.cid<=0 || elapsed==0 || elapsed< -1 || (v.episodeId>0)!=(v.seasonId>0))
            throw new Transport.Failure("无法同步播放进度");
        boolean pgc=v.episodeId>0;
        FormBody.Builder form=new FormBody.Builder().add("bvid",v.bvid).add("cid",String.valueOf(v.cid))
                .add("type",pgc?"4":"3").add("played_time",String.valueOf(elapsed)).add("csrf",who.csrf);
        if(pgc) form.add("epid",String.valueOf(v.episodeId)).add("sid",String.valueOf(v.seasonId));
        return Transport.request("https://api.bilibili.com/x/click-interface/web/heartbeat")
                .header("Origin","https://www.bilibili.com")
                .header("Referer","https://www.bilibili.com/video/"+v.bvid)
                .header("Cookie","SESSDATA="+who.session.value()+"; bili_jct="+who.csrf)
                .post(form.build()).build();
    }

    static synchronized void reset() {
        pending.clear();
        if(active!=null) active.cancel();
        active=null;
        state="等待播放";
    }

    static synchronized void offer(Account.Login owner,Preferences prefs,Video v,int elapsed) {
        if(elapsed==0 || !prefs.syncEnabled(owner) || prefs.paused() || owner!=Account.currentLogin()) return;
        pending.remove(v.key());
        pending.put(v.key(),new ProgressSync(owner,prefs,v,elapsed));
        if(pending.size()>8) pending.remove(pending.keySet().iterator().next());
        if(!running) {
            running=true;
            worker.execute(ProgressSync::drain);
        }
    }

    private static void drain() {
        while(true) {
            ProgressSync item;
            Transport net;
            synchronized(ProgressSync.class) {
                if(pending.isEmpty()) { running=false; return; }
                item=pending.remove(pending.keySet().iterator().next());
                active=net=new Transport();
            }
            String result;
            try { result=item.send(net); }
            catch(Exception | OutOfMemoryError e) { result="上次同步未确认"; }
            synchronized(ProgressSync.class) {
                if(active==net) { state=result; active=null; }
            }
        }
    }

    private String send(Transport net) throws Exception {
        if(CloudHistory.status(net,owner)) return "账号已暂停记录";
        if(owner!=Account.currentLogin() || !prefs.syncEnabled(owner) || prefs.paused()) return "已停止";
        Call call=net.start(request(owner,video,seconds),10);
        try(Response response=call.execute()) {
            if(response.code()!=200 || response.body()==null) throw new IOException();
            JSONObject data=new JSONObject(new String(Transport.bounded(response.body().byteStream(),65536),"UTF-8"));
            if(!acknowledged(data)) throw new IOException();
            return "上次同步已确认";
        } finally { net.finished(call); }
    }

    static boolean acknowledged(JSONObject data) {
        Object code=data.opt("code");
        return code instanceof Number && ((Number)code).doubleValue()==0;
    }
}
