package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.*;
import org.json.JSONObject;

/** Private per-part directory, visible only after both metadata and payload are complete. */
final class Offline {
    final Video video;
    final Loudness level;
    final OfflineExtras.Album album;
    final File file;
    final int quality;
    final long bytes, commentBytes,subtitleBytes,total;
    boolean partial() { return file.getParentFile().getName().startsWith(".part-"); }
    static String strong(String tag) {
        return tag.matches("\"[a-zA-Z0-9._:-]{1,160}\"") ? tag : "";
    }

    private Offline(Video v,File file,int quality,long bytes,long total) {
        this.total=total;
        level=Loudness.read(file.getParentFile());
        album=OfflineExtras.album(file.getParentFile(),v);
        subtitleBytes=new File(file.getParentFile(),OfflineSubtitles.NAME).length();
        video=v; this.file=file; commentBytes=OfflineComments.size(file.getParentFile()); this.quality=quality; this.bytes=bytes;
    }

    static File folder(File root,Video v) throws IOException {
        if (!Video.validId(v.bvid) || v.cid <= 0 || v.episodeId != 0)
            throw new Transport.Failure("仅支持普通投稿的分 P 缓存");
        return new File(root,v.bvid+"-"+v.cid);
    }

    static Offline read(File dir) throws IOException {
        try (InputStream in=new FileInputStream(new File(dir,"info.json"))) {
            JSONObject meta=new JSONObject(new String(Transport.bounded(in,65536),"UTF-8"));
            Video v=Video.restore(meta.getString("video"));
            File file=new File(dir,"media.mp4");
            long bytes=meta.getLong("bytes");
            if(v==null || bytes<=0 || !file.isFile()) throw new IOException("Invalid media");
            File complete=folder(dir.getParentFile(),v);
            long length=file.length();
            if(complete.equals(dir)) {
                if(length!=bytes) throw new IOException("Incomplete media");
            } else if(!partialDir(complete).equals(dir) || length<=0 || length>bytes ||
                    strong(meta.optString("tag")).isEmpty()) throw new IOException("Invalid partial");
            return new Offline(v,file,meta.getInt("quality"),length,bytes);
        } catch (org.json.JSONException e) { throw new IOException(e); }
    }

    static List<Offline> list(File root) {
        List<Offline> items=new ArrayList<>();
        File[] dirs=root.listFiles();
        if(dirs!=null) for(File dir:dirs) {
            if(dir.getName().startsWith(".") && !dir.getName().startsWith(".part-")) continue;
            try { items.add(read(dir)); } catch(IOException ignored) { }
        }
        Map<String,OfflineExtras.Album> groups=OfflineExtras.groups(items);
        Collections.sort(items,(a,b)->{
            OfflineExtras.Album aa=groups.get(a.video.bvid),bb=groups.get(b.video.bvid);
            if(aa!=null && bb==null) return -1;
            if(aa==null && bb!=null) return 1;
            if(aa!=null) {
                if(aa.id!=bb.id) return aa.id<bb.id?-1:1;
                if(aa.order!=bb.order) return aa.order-bb.order;
            }
            int group=a.video.bvid.compareTo(b.video.bvid);
            return group!=0 ? group : a.video.page-b.video.page;
        });
        return items;
    }

    static int focus(List<Offline> items,String key,int fallback) {
        if(key!=null) for(int i=0;i<items.size();i++)
            if(items.get(i).video.key().equals(key)) return i;
        return Math.max(0,Math.min(fallback,items.size()-1));
    }

    static List<Offline> filter(List<Offline> items,String query) {
        String term=query.trim().toLowerCase(Locale.ROOT);
        if(term.isEmpty()) return items;
        List<Offline> result=new ArrayList<>();
        Map<String,OfflineExtras.Album> groups=OfflineExtras.groups(items);
        for(Offline item:items) {
            Video v=item.video;
            OfflineExtras.Album album=groups.get(v.bvid);
            if(v.title.toLowerCase(Locale.ROOT).contains(term) || v.part.toLowerCase(Locale.ROOT).contains(term)
                    || v.author.toLowerCase(Locale.ROOT).contains(term) || v.bvid.toLowerCase(Locale.ROOT).contains(term)
                    || (album!=null && album.title.toLowerCase(Locale.ROOT).contains(term))) result.add(item);
        }
        return result;
    }

    static boolean remove(File dir) {
        File media=new File(dir,"media.mp4");
        if(media.exists() && !media.delete()) return false;
        new File(dir,Loudness.NAME).delete();
        new File(dir,Loudness.NAME+".tmp").delete();
        new File(dir,Loudness.NAME+".bak").delete();
        OfflineExtras.clear(dir);
        OfflineComments.clear(dir);
        OfflineSubtitles.clear(dir);
        File meta=new File(dir,"info.json");
        if(meta.exists() && !meta.delete()) return false;
        return !dir.exists() || dir.delete();
    }

    private static long available(File root,long reusable) {
        return Math.min(Long.MAX_VALUE-reusable,root.getUsableSpace())+reusable;
    }

    static void check(Video v,Catalog.Stream stream,long free) throws IOException {
        if(stream.bytes<=0 || stream.length<=0 || Catalog.needsAlternative(v.duration,stream))
            throw new Transport.Failure("无法确认完整文件，已停止缓存");
        if(stream.bytes>free-32L*1024*1024) throw new Transport.Failure("可用空间不足，需预留 32 MB");
    }

    static File partialDir(File dest) { return new File(dest.getParentFile(),".part-"+dest.getName()); }

    interface Source {
        int read(long pos,byte[] buffer,int offset,int count) throws IOException;
        default String validator() { return ""; }
        default OfflineExtras.Album album() { return null; }
    }

    static long resume(File dir,Catalog.Stream stream,String tag) {
        if(tag.isEmpty()) return 0;
        try(InputStream in=new FileInputStream(new File(dir,"info.json"))) {
            JSONObject info=new JSONObject(new String(Transport.bounded(in,65536),"UTF-8"));
            long offset=new File(dir,"media.mp4").length();
            if(offset>0 && offset<=stream.bytes && tag.equals(info.optString("tag")) &&
                    stream.bytes==info.optLong("bytes") && stream.quality==info.optInt("quality") &&
                    stream.length==info.optInt("length")) return offset;
        } catch(IOException | org.json.JSONException ignored) { }
        return 0;
    }

    static boolean samePrefix(File dir,byte[] fresh,int count,long saved) throws IOException {
        int size=(int)Math.min(count,saved);
        byte[] old=new byte[size];
        try(DataInputStream input=new DataInputStream(new FileInputStream(new File(dir,"media.mp4")))) {
            input.readFully(old);
        }
        for(int i=0;i<size;i++) if(old[i]!=fresh[i]) return false;
        return true;
    }

    static final class Restart extends IOException {}

    static synchronized Offline save(File root,Video v,Catalog.Stream stream,Source reader,
                                     LegacyRelease.Progress progress) throws Exception {
        try { return transfer(root,v,stream,reader,progress,true); }
        catch(Restart rejected) {
            // Read a fresh response before discarding an otherwise reusable prefix.
            return transfer(root,v,stream,reader,progress,false);
        }
    }

    private static Offline transfer(File root,Video v,Catalog.Stream stream,Source reader,
                                    LegacyRelease.Progress progress,boolean allowResume) throws Exception {
        File dest=folder(root,v);
        if(!root.isDirectory() && !root.mkdirs()) throw new IOException();
        if(dest.exists()) {
            try { return read(dest); }
            catch(IOException damaged) { if(!remove(dest)) throw damaged; }
        }
        check(v,stream,Long.MAX_VALUE);
        File tmp=partialDir(dest);
        byte[] buf=new byte[65536];
        int first=0;
        int target=(int)Math.min(buf.length,stream.bytes);
        while(first<target) {
            int n=reader.read(first,buf,first,target-first);
            if(n<=0 || n>target-first) throw new IOException("Incomplete");
            first+=n;
        }
        String tag=strong(reader.validator());
        long pos=allowResume ? resume(tmp,stream,tag) : 0;
        if(pos>0 && !samePrefix(tmp,buf,first,pos)) pos=0;
        if(pos==0 && tmp.exists()) {
            long reclaim=Math.min(stream.bytes,new File(tmp,"media.mp4").length());
            check(v,stream,available(root,reclaim));
        }
        OfflineExtras.Album album=reader.album();
        if(album==null && pos==0 && tmp.exists()) album=OfflineExtras.album(tmp,v);
        if(pos==0 && (!remove(tmp) || !tmp.mkdir())) throw new IOException();
        boolean keep=pos>0;
        try {
            check(v,stream,available(root,pos));
            if(pos==0) {
                JSONObject meta=new JSONObject().put("video",v.json().toString()).put("tag",tag)
                        .put("length",stream.length).put("bytes",stream.bytes).put("quality",stream.quality);
                try(FileOutputStream out=new FileOutputStream(new File(tmp,"info.json"))) {
                    out.write(meta.toString().getBytes("UTF-8"));
                    out.getFD().sync();
                }
            }
            OfflineExtras.stageAlbum(tmp,v,album);
            try(FileOutputStream out=new FileOutputStream(new File(tmp,"media.mp4"),pos>0)) {
                if(pos==0) {
                    out.write(buf,0,first);
                    pos=first;
                    keep=!tag.isEmpty();
                }
                progress.update(pos);
                while(pos<stream.bytes) {
                    int count=(int)Math.min(buf.length,stream.bytes-pos);
                    int n=reader.read(pos,buf,0,count);
                    if(n<=0 || n>count) throw new IOException("Incomplete");
                    out.write(buf,0,n);
                    pos+=n;
                    progress.update(pos);
                }
                out.getFD().sync();
            }
            if(!tmp.renameTo(dest)) throw new IOException();
            return read(dest);
        } finally { if(!keep) remove(tmp); }
    }
}
