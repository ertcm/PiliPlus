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
