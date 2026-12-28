package com.example.piliplus.tv.legacy;

import android.os.Handler;
import android.os.SystemClock;
import java.util.*;
import java.util.concurrent.*;
import okhttp3.*;
import okio.ByteString;
import org.json.*;

final class LiveChat extends WebSocketListener {
    private final long room;
    private final Comments overlay;
    private final Handler ui=new Handler(android.os.Looper.getMainLooper());
    private final Catalog api=new Catalog();
    private final Executor executor;
    private final LiveMessages messages=new LiveMessages();
    private final ArrayBlockingQueue<Comments.Row> queue=new ArrayBlockingQueue<>(24);
    private final LinkedHashMap<String,Long> repeats=new LinkedHashMap<>();
    private final CommentFilter filter;
    private volatile WebSocket socket;
    private volatile boolean fallback;
    private volatile long lastPacket;
    private int failures;
    private int received;
    private volatile String stage="接口";
    volatile String state="连接中";

    LiveChat(long room,Comments overlay,Preferences prefs,Executor executor) {
        this.room=room;
        this.overlay=overlay;
        this.executor=executor;
        filter=prefs.filter();
        executor.execute(this::connect);
        ui.post(display);
    }

    private void connect() {
        try {
            Map<String,String> p=new HashMap<>();
            p.put("id",String.valueOf(room));
            p.put("web_location","444.8");
            JSONObject data=Live.api(api,"web-room/v1/index/getDanmuInfo",p);
            stage="节点";
            String token=data.getString("token");
            JSONArray hosts=data.getJSONArray("host_list");
            for(int i=0;i<hosts.length();i++) {
                JSONObject node=hosts.getJSONObject(i);
                String host=node.optString("host");
                int port=node.optInt("wss_port");
                if(!LiveMessages.allowed(host,port)) continue;
                Request req=new Request.Builder().url("wss://"+host+":"+port+"/sub")
                        .header("Origin","https://live.bilibili.com").build();
                auth=LiveMessages.packet(7,new JSONObject().put("uid",0).put("roomid",room)
                        .put("protover",2).put("platform","web").put("type",2).put("key",token).toString());
                if(api.net.closed()) return;
                stage="连接";
                socket=Transport.client(false).newWebSocket(req,this);
                if(api.net.closed() || fallback) socket.cancel();
                return;
            }
        } catch(Transport.Failure failure) { stage=failure.getMessage(); } catch(Exception ignored) { }
        pollInstead();
    }

    private ByteString auth;
    @Override public void onOpen(WebSocket ws,Response response) {
        if(api.net.closed() || fallback) { ws.cancel(); return; }
        lastPacket=SystemClock.elapsedRealtime();
        stage="认证";
        ws.send(auth);
        ui.postDelayed(heartbeat,25000);
    }
    @Override public void onMessage(WebSocket ws,ByteString packet) {
        if(api.net.closed() || fallback) return;
        try {
            if(packet.size()>524288) { pollInstead(); return; }
            List<Comments.Row> rows=LiveMessages.parse(packet.toByteArray());
            lastPacket=SystemClock.elapsedRealtime();
            received+=rows.size();
            state="实时 · "+received+" 条";
            stage="收包";
            enqueue(rows);
        } catch(Exception ignored) { stage="解析"; pollInstead(); }
    }
    @Override public void onFailure(WebSocket ws,Throwable e,Response response) { pollInstead(); }
    @Override public void onClosed(WebSocket ws,int code,String reason) { pollInstead(); }
    @Override public void onClosing(WebSocket ws,int code,String reason) { ws.close(1000,null); pollInstead(); }

    private final Runnable heartbeat=new Runnable() {
        public void run() {
            if(api.net.closed() || fallback) return;
            try {
                if(SystemClock.elapsedRealtime()-lastPacket>60000 || socket==null ||
                        !socket.send(LiveMessages.packet(2,""))) { pollInstead(); return; }
                ui.postDelayed(this,25000);
            } catch(Exception ex) { pollInstead(); }
        }
    };

    private synchronized void pollInstead() {
        if(api.net.closed() || fallback) return;
        fallback=true;
        if(socket!=null) socket.cancel();
        ui.post(this::poll);
    }
    private void poll() {
        if(api.net.closed()) return;
        executor.execute(()->{
            try {
                String url="https://api.live.bilibili.com/xlive/web-room/v1/dM/gethistory?roomid="+room;
                JSONObject json=new JSONObject(new String(api.net.getPublic(url,524288,false),"UTF-8"));
                if(json.optInt("code",-1)!=0) throw new JSONException("Unavailable");
                enqueue(messages.history(json.getJSONObject("data").getJSONArray("room")));
                failures=0;
                state="近期弹幕 · "+stage+"未完成";
            } catch(Exception ignored) {
                failures++;
                state="暂不可用";
            }
            if(!api.net.closed()) ui.postDelayed(this::poll,failures==0 ? 8000 : 30000);
        });
    }
    private void enqueue(List<Comments.Row> rows) {
        for(Comments.Row row:filter.apply(rows)) {
            if(!queue.offer(row)) { queue.poll(); queue.offer(row); }
        }
    }
    private final Runnable display=new Runnable() {
        public void run() {
            if(api.net.closed()) return;
            overlay.liveTick();
            Comments.Row row=queue.poll();
            if(row!=null) {
                String body=row.body.toLowerCase(Locale.ROOT);
                long now=SystemClock.elapsedRealtime();
                Long last=repeats.get(body);
                if(!filter.duplicates || last==null || now-last>=10000) {
                    if(filter.duplicates) {
                        repeats.put(body,now);
                        if(repeats.size()>60) repeats.remove(repeats.keySet().iterator().next());
                    }
                    overlay.liveRow(row);
                }
            }
            ui.postDelayed(this,queue.isEmpty() ? 500 : 300);
        }
    };
    void close() {
        api.net.cancel();
        if(socket!=null) socket.cancel();
        ui.removeCallbacksAndMessages(null);
        queue.clear();
        repeats.clear();
        overlay.sync(0,false);
        overlay.show(Collections.emptyList(),0);
    }
}
