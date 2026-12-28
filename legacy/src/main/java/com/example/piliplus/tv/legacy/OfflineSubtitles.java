package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.*;

/** Per-part subtitle bundle. Store labels and validated cue files, never signed URLs. */
final class OfflineSubtitles {
    static final String NAME="subtitles.bin";
    private static final int MAX=3, VERSION=1;
    interface Fetch { byte[] get(Subtitles.Track t) throws IOException; }

    static int refresh(Offline item,Catalog task) throws Exception {
        List<Subtitles.Track> tracks=task.subtitles(item.video);
        return store(item.file.getParentFile(),item.video.cid,tracks,task.net,
                t->task.net.read(t.url,Subtitles.BYTES,15,false));
    }

    static int store(File dir,long cid,List<Subtitles.Track> tracks,Transport net,Fetch fetch) throws Exception {
        if(tracks.isEmpty()) return 0;
        File temp=File.createTempFile("subs-",".tmp",dir);
        int count=Math.min(MAX,tracks.size());
        try {
            try(FileOutputStream file=new FileOutputStream(temp);
                DataOutputStream out=new DataOutputStream(file)) {
                out.writeInt(VERSION);
                out.writeLong(cid);
                out.writeInt(count);
                for(int i=0;i<count;i++) {
                    if(net.closed()) throw new IOException("Cancelled");
                    Subtitles.Track track=tracks.get(i);
                    byte[] bytes=fetch.get(track);
                    if(bytes.length>Subtitles.BYTES || track.label.length()>256) throw new IOException();
                    Subtitles.parse(new String(bytes,"UTF-8"));
                    out.writeUTF(track.label);
                    out.writeInt(bytes.length);
                    out.write(bytes);
                }
                file.getFD().sync();
            }
            synchronized(OfflineSubtitles.class) {
                if(net.closed() || !temp.renameTo(new File(dir,NAME))) throw new IOException();
            }
            return count;
        } finally { if(temp.exists()) temp.delete(); }
    }

    static synchronized List<String> labels(File dir,long cid) throws IOException {
        List<String> labels=new ArrayList<>();
        if(new File(dir,NAME).isFile()) read(dir,cid,-1,labels);
        return labels;
    }

    static synchronized Subtitles load(File dir,long cid,int index,String expected) throws Exception {
        List<String> labels=new ArrayList<>();
        byte[] bytes=read(dir,cid,index,labels);
        if(bytes==null || !expected.equals(labels.get(index))) throw new IOException();
        return Subtitles.parse(new String(bytes,"UTF-8"));
    }

    private static byte[] read(File dir,long cid,int index,List<String> labels) throws IOException {
        try(RandomAccessFile file=new RandomAccessFile(new File(dir,NAME),"r")) {
            if(file.readInt()!=VERSION || file.readLong()!=cid) throw new IOException();
            int count=file.readInt();
            if(count<1 || count>MAX) throw new IOException();
            byte[] selected=null;
            for(int i=0;i<count;i++) {
                String label=file.readUTF();
                labels.add(label);
                int n=file.readInt();
                if(n<=0 || n>Subtitles.BYTES || file.length()-file.getFilePointer()<n) throw new IOException();
                if(index==i) {
                    selected=new byte[n];
                    file.readFully(selected);
                } else file.seek(file.getFilePointer()+n);
            }
            if(file.getFilePointer()!=file.length()) throw new IOException();
            return selected;
        }
    }

    static synchronized void clear(File dir) {
        File[] files=dir.listFiles();
        if(files!=null) for(File f:files) {
            String name=f.getName();
            if(name.equals(NAME) || (name.startsWith("subs-") && name.endsWith(".tmp"))) f.delete();
        }
    }
}
