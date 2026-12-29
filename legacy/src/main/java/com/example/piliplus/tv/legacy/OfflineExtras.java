package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.*;
import org.json.*;

final class OfflineExtras {
    static final String MARKS="segments.json", ALBUM="album.json";

    static synchronized void clear(File dir) {
        for(String name:new String[]{MARKS,ALBUM}) for(String suffix:new String[]{"",".tmp",".bak"})
            new File(dir,name+suffix).delete();
    }

    private static synchronized void write(Offline item,String name,JSONObject data) throws Exception {
        File dir=item.file.getParentFile();
        if(item.partial() || !item.file.isFile() || item.file.length()!=item.bytes) throw new IOException();
        write(dir,item.video,name,data);
    }

    private static synchronized void write(File dir,Video video,String name,JSONObject data) throws Exception {
        byte[] bytes=data.put("key",video.key()).toString().getBytes("UTF-8");
        if(bytes.length>512*1024) throw new IOException();
        File dst=new File(dir,name),tmp=new File(dir,name+".tmp"),bak=new File(dir,name+".bak");
        try {
            try(FileOutputStream out=new FileOutputStream(tmp)) { out.write(bytes); }
            if(!tmp.renameTo(dst)) {
                if(!dst.isFile() || (bak.exists() && !bak.delete()) || !dst.renameTo(bak)) throw new IOException();
                if(!tmp.renameTo(dst)) { bak.renameTo(dst); throw new IOException(); }
            }
            if(bak.exists()) bak.delete();
        } finally { if(tmp.exists()) tmp.delete(); }
    }

    private static synchronized JSONObject read(File dir,Video v,String name) throws Exception {
        File file=new File(dir,name);
        if(!file.exists()) file=new File(dir,name+".bak");
        if(!file.isFile()) return null;
        try(InputStream in=new FileInputStream(file)) {
            JSONObject data=new JSONObject(new String(Transport.bounded(in,512*1024),"UTF-8"));
            if(!v.key().equals(data.getString("key"))) throw new IOException();
            return data;
        }
    }

    static void saveMarks(Offline item,CommunityEndpoint server,List<SponsorBlock.Segment> marks) throws Exception {
        JSONArray list=new JSONArray();
        for(SponsorBlock.Segment s:marks)
            list.put(new JSONObject().put("cid",item.video.cid).put("category",SponsorBlock.KEYS[s.category])
                .put("actionType",s.action).put("UUID",s.id)
                .put("segment",new JSONArray().put(s.start/1000.0).put(s.end/1000.0)));
        write(item,MARKS,new JSONObject().put("server",server.base).put("marks",list));
    }

    static List<SponsorBlock.Segment> marks(File dir,Video v,CommunityEndpoint server) throws IOException {
        try {
            JSONObject data=read(dir,v,MARKS);
            if(data==null) return Collections.emptyList();
            if(!server.base.equals(data.optString("server",SponsorBlock.SERVER)))
                throw new Transport.Failure("片段来自其他服务器，请联网更新片段");
            return SponsorBlock.parse(data.getJSONArray("marks"),v.cid);
        } catch(Transport.Failure error) { throw error; }
        catch(Exception invalid) { throw new Transport.Failure("离线片段损坏，请更新片段"); }
    }

    static List<SponsorBlock.Segment> refresh(Catalog task,Offline item,CommunityEndpoint server) throws Exception {
        List<SponsorBlock.Segment> result=task.segments(item.video,server);
        if(task.net.closed()) throw new IOException();
        saveMarks(item,server,result);
        return result;
    }

    static final class Album {
        final long id;
        final String title;
        final int order;
        Album(long id,String title,int order) { this.id=id; this.title=title; this.order=order; }
    }

    static Album membership(Video video,Catalog.Detail detail) {
        if(detail==null || detail.albumId<=0) return null;
        int order=0;
        Set<String> seen=new HashSet<>();
        for(Video part:detail.episodes) {
            if(part.bvid.equals(video.bvid)) { order=seen.size()+1; break; }
            seen.add(part.bvid);
        }
        return order==0?null:new Album(detail.albumId,detail.albumTitle,order);
    }

    private static JSONObject json(Album album) throws JSONException {
        return new JSONObject().put("id",album.id).put("order",album.order).put("title",album.title);
    }

    static void saveAlbum(Offline item,Catalog.Detail detail) throws Exception {
        Album found=membership(item.video,detail);
        if(found==null) throw new Transport.Failure("未获取到合集信息，保留原有数据");
        write(item,ALBUM,json(found));
    }

    static void stageAlbum(File dir,Video video,Album album) {
        if(album==null) return;
        // This directory moves with the payload even across a resumed transfer.
        try { write(dir,video,ALBUM,json(album)); }
        catch(Exception ignored) { /* The caller retries after saving the video. */ }
    }

    static Album album(File dir,Video v) {
        try {
            JSONObject data=read(dir,v,ALBUM);
            if(data==null || data.getLong("id")<=0 || data.getInt("order")<=0) return null;
            return new Album(data.getLong("id"),data.optString("title"),data.getInt("order"));
        } catch(Exception invalid) { return null; }
    }

    static Map<String,Album> groups(List<Offline> all) {
        Map<String,Album> groups=new HashMap<>();
        for(Offline item:all) if(!item.partial() && item.album!=null && !groups.containsKey(item.video.bvid))
            groups.put(item.video.bvid,item.album);
        for(Offline item:all) if(item.partial() && item.album!=null && !groups.containsKey(item.video.bvid))
            groups.put(item.video.bvid,item.album);
        return groups;
    }

    static List<Video> queue(List<Offline> all,Video current) {
        Map<String,Album> groups=groups(all);
        Album group=groups.get(current.bvid);
        List<Video> result=new ArrayList<>();
        for(Offline item:all) {
            if(item.partial()) continue;
            Album other=groups.get(item.video.bvid);
            if(item.video.bvid.equals(current.bvid) || (group!=null && other!=null && group.id==other.id))
                result.add(item.video);
        }
        Collections.sort(result,(a,b)->{
            if(group!=null) {
                int diff=groups.get(a.bvid).order-groups.get(b.bvid).order;
                if(diff!=0) return diff;
            }
            int diff=a.bvid.compareTo(b.bvid);
            return diff!=0?diff:a.page-b.page;
        });
        return result;
    }
}
