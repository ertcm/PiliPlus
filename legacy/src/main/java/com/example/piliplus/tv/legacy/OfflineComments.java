package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.*;

/** Store sampled rows before applying the viewer's current display filters. */
final class OfflineComments {
    private static final int VERSION = 1, MAX = 5400;
    private static final String NAME = "comments.bin";

    static int refresh(Offline item,Transport net,boolean light) throws IOException {
        List<Comments.Row> rows=Comments.load(net,item.video.cid,light);
        if(net.closed()) throw new IOException("Cancelled");
        store(item.file.getParentFile(),item.video.cid,rows,net);
        return rows.size();
    }

    static synchronized void store(File dir,long cid,List<Comments.Row> rows,Transport net) throws IOException {
        if(rows.isEmpty()) throw new Transport.Failure("未获取到弹幕，已保留原缓存");
        if(rows.size()>MAX) throw new IOException("Too many rows");
        File tmp=new File(dir,NAME+".tmp");
        try {
            try(FileOutputStream file=new FileOutputStream(tmp);
                DataOutputStream out=new DataOutputStream(new BufferedOutputStream(file))) {
                out.writeInt(VERSION);
                out.writeLong(cid);
                out.writeInt(rows.size());
                for(Comments.Row row:rows) {
                    out.writeInt(row.start);
                    out.writeInt(row.color);
                    out.writeByte(row.mode);
                    out.writeUTF(row.body);
                }
                out.flush();
                file.getFD().sync();
            }
            if(net.closed()) throw new IOException("Cancelled");
            File target=new File(dir,NAME), backup=new File(dir,NAME+".bak");
            // Some filesystems reject a rename over an existing destination.
            if(!tmp.renameTo(target)) {
                if(!target.isFile() || (backup.exists() && !backup.delete()) || !target.renameTo(backup))
                    throw new IOException("Not saved");
                if(!tmp.renameTo(target)) {
                    backup.renameTo(target);
                    throw new IOException("Not saved");
                }
            }
            if(backup.exists()) backup.delete();
        } finally { if(tmp.exists()) tmp.delete(); }
    }

    private static File current(File dir) {
        File file=new File(dir,NAME);
        return file.isFile() ? file : new File(dir,NAME+".bak");
    }

    static synchronized List<Comments.Row> read(File dir,long cid) throws IOException {
        File file=current(dir);
        if(!file.isFile()) return Collections.emptyList();
        if(file.length()>2*1024*1024) throw new IOException("Oversize");
        try(DataInputStream in=new DataInputStream(new BufferedInputStream(new FileInputStream(file)))) {
            if(in.readInt()!=VERSION || in.readLong()!=cid) throw new IOException("Wrong part");
            int count=in.readInt();
            if(count<1 || count>MAX) throw new IOException("Invalid count");
            List<Comments.Row> rows=new ArrayList<>(count);
            int last=0;
            for(int i=0;i<count;i++) {
                int start=in.readInt(),color=in.readInt(),mode=in.readUnsignedByte();
                String text=in.readUTF();
                if(start<last || mode<1 || mode>5 || text.isEmpty() || text.length()>80)
                    throw new IOException("Invalid row");
                rows.add(new Comments.Row(start,color,mode,text));
                last=start;
            }
            if(in.read()!=-1) throw new IOException("Trailing data");
            return rows;
        }
    }

    static long size(File dir) { return current(dir).length(); }

    static synchronized void clear(File dir) {
        for(String name:new String[]{NAME,NAME+".tmp",NAME+".bak"}) {
            File f=new File(dir,name);
            if(f.exists()) f.delete();
        }
    }
}
