package com.example.piliplus.tv.legacy;

import java.io.DataInputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.Map;
import okhttp3.Call;
import okhttp3.HttpUrl;
import okhttp3.Response;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

final class Dash {
    final Catalog.Stream video,audio,fallback;
    final DashMux mux;
    private Dash(Catalog.Stream video,Catalog.Stream audio,DashMux mux,Catalog.Stream fallback) {
        this.video=video;
        this.audio=audio;
        this.mux=mux;
        this.fallback=fallback;
    }
    static JSONObject select(JSONArray tracks,int quality,boolean audio) {
        JSONObject best=null;
        int score=-1;
        for(int i=0;tracks!=null && i<tracks.length();i++) {
            JSONObject t=tracks.optJSONObject(i);
            if(t==null || !t.optString("codecs").startsWith(audio?"mp4a.40.2":"avc1.") ||
                    t.has("ContentProtection") || t.has("content_protection")) continue;
            int id=t.optInt("id");
            if(!audio && (id<=0 || id>quality || t.optInt("height")>1280 ||
                    Math.max(t.optInt("width"),t.optInt("height"))>1280)) continue;
            int rank=audio ? t.optInt("bandwidth") : id;
            if(rank>score && (!audio || rank<=192000)) { best=t; score=rank; }
        }
        return best;
    }
    static int prefix(JSONObject track) throws IOException {
        JSONObject info=track.optJSONObject("SegmentBase");
        if(info==null) info=track.optJSONObject("segment_base");
        if(info==null) throw new IOException();
        String range=info.optString("indexRange",info.optString("index_range"));
        if(!range.matches("[0-9]{1,6}-[0-9]{1,6}")) throw new IOException();
        int start=Integer.parseInt(range.substring(0,range.indexOf('-')));
        int end=Integer.parseInt(range.substring(range.indexOf('-')+1));
        if(start<8 || end<start+31 || end>=256*1024) throw new IOException();
        return end+1;
    }
    private static final class Input {
        Catalog.Stream stream;
        DashMux.Track index;
        Input(Transport net,JSONObject t,boolean audio) throws IOException {
            int n=prefix(t);
            LinkedHashSet<HttpUrl> urls=new LinkedHashSet<>();
            Catalog.add(urls,t.optString("baseUrl",t.optString("base_url")));
            JSONArray mirrors=t.optJSONArray("backupUrl");
            if(mirrors==null) mirrors=t.optJSONArray("backup_url");
            for(int i=0;mirrors!=null && i<mirrors.length() && urls.size()<3;i++)
                Catalog.add(urls,mirrors.optString(i));
            IOException last=new IOException();
            for(HttpUrl url:urls) {
                if(net.closed()) break;
                Call call=net.start(Transport.request(url.toString()).header("Accept-Encoding","identity")
                        .header("Range","bytes=0-"+(n-1)).build(),8);
                try(Response response=call.execute()) {
                    long size=MediaBridge.sizeOf(response,0);
                    byte[] bytes=new byte[n];
                    new DataInputStream(response.body().byteStream()).readFully(bytes);
                    index=new DashMux.Track(bytes,size,audio);
                    ArrayList<HttpUrl> list=new ArrayList<>(urls);
                    list.remove(url);
                    list.add(0,url);
                    stream=new Catalog.Stream(list,t.optInt("id"),size);
                    return;
                } catch(IOException ex) { last=ex; }
                finally { net.finished(call); }
            }
            throw last;
        }
    }
    static Catalog.Stream resolve(Catalog request,Video v,int quality,Catalog.Stream fallback)
            throws IOException,JSONException {
        Map<String,String> args=new HashMap<>();
        args.put("bvid",v.bvid);
        args.put("cid",Long.toString(v.cid));
        args.put("qn",Integer.toString(quality));
        args.put("fnval","16");
        args.put("fnver","0");
        JSONObject reply=v.episodeId>0 ? Bangumi.stream(request,v,quality,true)
                : request.signed("player/wbi/playurl",args);
        if(Bangumi.protectedMedia(reply) || reply.optBoolean("is_preview") || reply.optInt("is_preview")!=0)
            throw new Transport.Failure("当前片源未提供完整的兼容播放权限");
        if(reply.has("v_voucher")) throw new Transport.Failure("播放接口需要验证，请稍后重试或使用完整版");
        JSONObject dash=reply.optJSONObject("dash");
        if(dash==null) throw new Transport.Failure("未提供兼容的双轨播放地址");
        JSONObject picture=select(dash.optJSONArray("video"),quality,false);
        JSONObject sound=select(dash.optJSONArray("audio"),quality,true);
        if(picture==null || sound==null || reply.optInt("is_preview")!=0) throw new IOException();
        Input vi=new Input(request.net,picture,false);
        int duration=vi.index.ms;
        if(duration<=0 || (long)duration+15000<Math.max(v.duration*1000L,reply.optInt("timelength"))
                || (fallback!=null && duration<=fallback.length)) throw new IOException();
        Input au=new Input(request.net,sound,true);
        Dash pair=new Dash(vi.stream,au.stream,new DashMux(vi.index,au.index),fallback);
        return new Catalog.Stream(vi.stream.urls,vi.stream.quality,pair.mux.length,duration,duration,pair,Loudness.parse(reply.optJSONObject("volume")));
    }
}
