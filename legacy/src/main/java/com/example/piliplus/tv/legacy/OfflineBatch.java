package com.example.piliplus.tv.legacy;

import java.util.ArrayList;
import java.util.List;

final class OfflineBatch {
    final LocalLibrary selection;
    Catalog.Detail source;
    final List<Offline> saved;

    OfflineBatch(List<Video> pages,List<Offline> saved) {
        this.saved=saved;
        List<Video> list=new ArrayList<>();
        if(saved!=null) for(Offline item:saved) list.add(item.video);
        else list.addAll(pages);
        selection=new LocalLibrary(list,false);
    }

    private final java.util.Set<String> expanded=new java.util.HashSet<>();
    boolean pending(Video v) {
        return saved==null && source!=null && source.albumId>0 &&
                !source.video.bvid.equals(v.bvid) && !expanded.contains(v.bvid);
    }

    interface Parts { List<Video> load(Video item) throws Exception; }
    int failures;
    OfflineBatch expand(java.util.Set<String> targets,Parts parts) throws Exception {
        // Build a separate selection. Cancelling the worker leaves the visible list intact.
        OfflineBatch next=new OfflineBatch(new ArrayList<Video>(),null);
        next.source=source;
        next.expanded.addAll(expanded);
        next.selection.checked.addAll(selection.checked);
        for(Video v:selection.rows) {
            if(pending(v) && targets.contains(v.bvid)) {
                try {
                    List<Video> pages=parts.load(v);
                    java.util.Set<String> keys=new java.util.HashSet<>();
                    for(Video page:pages)
                        if(!v.bvid.equals(page.bvid) || page.cid<=0 || !keys.add(page.key()))
                            throw new java.io.IOException();
                    if(!keys.contains(v.key())) throw new java.io.IOException();
                    next.selection.rows.addAll(pages);
                    next.expanded.add(v.bvid);
                    if(selection.checked.contains(v.key())) next.selection.checked.addAll(keys);
                    continue;
                } catch(InterruptedException cancel) { throw cancel; }
                catch(Exception unavailable) { next.failures++; }
            }
            next.selection.rows.add(v);
        }
        return next;
    }

    List<Video> chosen() {
        List<Video> videos=new ArrayList<>();
        for(Video v:selection.rows) if(selection.checked.contains(v.key())) videos.add(v);
        return videos;
    }

    List<Video> chosen(boolean partial) {
        List<Video> result=new ArrayList<>();
        for(Offline item:saved) if(item.partial()==partial && selection.checked.contains(item.video.key()))
            result.add(item.video);
        return result;
    }

    long bytes() {
        long count=0;
        if(saved!=null) for(Offline item:saved)
            if(selection.checked.contains(item.video.key())) count+=item.bytes+item.commentBytes+item.subtitleBytes;
        return count;
    }

    String[] rows() {
        String[] rows=selection.choices();
        rows[0]=(saved==null ? "缓存所选" : "管理所选")+"    "+selection.checked.size()+" / "+selection.rows.size();
        for(int i=0;i<selection.rows.size();i++) {
            Video v=selection.rows.get(i);
            if(pending(v)) rows[i+2]+=" · 长按展开分 P";
            if(!v.part.isEmpty()) rows[i+2]+=" · "+v.part;
            if(saved!=null && saved.get(i).partial()) rows[i+2]+="    未完成";
        }
        return rows;
    }

    interface Operation { void run(Video v,int index) throws Exception; }
    static final class Result {
        int success, failed;
        String error;
    }
    static Result execute(List<Video> list,Transport net,Operation op) {
        Result result=new Result();
        for(int i=0;i<list.size() && !net.closed();i++) {
            try {
                op.run(list.get(i),i);
                result.success++;
            } catch(Exception | OutOfMemoryError ex) {
                if(net.closed()) break;
                result.failed++;
                result.error=Transport.explain(ex);
                if(ex instanceof OutOfMemoryError) break;
            }
        }
        return result;
    }
}
