package com.example.piliplus.tv.legacy;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** A seekable fragmented MP4. Only the initialization boxes and index live in memory. */
final class DashMux {
    interface Source {
        int read(long position, byte[] bytes, int offset, int count) throws IOException;
    }
    private static void require(boolean ok) throws IOException {
        if (!ok) throw new IOException("Unsupported fragmented MP4");
    }
    private static int get(byte[] b,int p) throws IOException {
        require(p>=0 && p<=b.length-4);
        return (b[p]<<24)|((b[p+1]&255)<<16)|((b[p+2]&255)<<8)|(b[p+3]&255);
    }
    private static long unsigned(byte[] b,int p) throws IOException { return get(b,p)&0xffffffffL; }
    private static void put(byte[] b,int p,int v) throws IOException {
        require(p>=0 && p<=b.length-4);
        for(int i=3;i>=0;i--) { b[p+i]=(byte)v; v>>>=8; }
    }
    private static int id(String s) {
        return s.charAt(0)<<24|s.charAt(1)<<16|s.charAt(2)<<8|s.charAt(3);
    }
    private static byte[] box(String name,byte[]... boxes) throws IOException {
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        out.write(new byte[8]);
        for(byte[] b:boxes) out.write(b);
        byte[] b=out.toByteArray();
        put(b,0,b.length);
        put(b,4,id(name));
        return b;
    }
    private static int find(byte[] b,int start,int end,String name) throws IOException {
        int found=-1;
        for(int p=start;p<end;) {
            int n=get(b,p);
            require(n>=8 && n<=end-p);
            if(get(b,p+4)==id(name)) {
                require(found<0);
                found=p;
            }
            p+=n;
        }
        require(found>=0);
        return found;
    }
    private static byte[] child(byte[] b,int p,String name) throws IOException {
        int i=find(b,p,b.length,name);
        return Arrays.copyOfRange(b,i,i+get(b,i));
    }
    static final class Track {
        final byte[] trak,trex,mvhd,ftyp,index;
        final int oldId,number,scale,count,ms;
        final long[] offsets,time;
        Track(byte[] prefix,long total,boolean audio) throws IOException {
            require(prefix.length<=256*1024 && total>prefix.length);
            number=audio?2:1;
            ftyp=child(prefix,0,"ftyp");
            byte[] moov=child(prefix,0,"moov");
            mvhd=child(moov,8,"mvhd");
            require(mvhd.length>=108);
            trak=child(moov,8,"trak");
            byte[] mdia=child(trak,8,"mdia");
            require(get(child(mdia,8,"hdlr"),16)==id(audio?"soun":"vide"));
            int tk=find(trak,8,trak.length,"tkhd");
            require(get(trak,tk)>=36);
            int tid=tk+(trak[tk+8]==1?28:20);
            oldId=get(trak,tid);
            put(trak,tid,number);
            trex=child(child(moov,8,"mvex"),8,"trex");
            require(get(trex,12)==oldId);
            put(trex,12,number);
            index=child(prefix,0,"sidx");
            require(index.length>=32 && (index[8]==0 || index[8]==1));
            put(index,12,number);
            scale=get(index,16);
            int p=index[8]==0?32:40;
            require(scale>0 && index.length>=p && get(index,p-8)==0 &&
                    (p==32 || get(index,p-12)==0));
            count=get(index,p-4)&65535;
            require(count>0 && count<=8192 && index.length==p+12*count);
            offsets=new long[count+1];
            time=new long[count+1];
            offsets[0]=prefix.length;
            for(int i=0;i<count;i++,p+=12) {
                int n=get(index,p);
                long ticks=unsigned(index,p+4);
                require(n>=24 && n<=128*1024*1024 && ticks>0);
                offsets[i+1]=offsets[i]+n;
                time[i+1]=time[i]+ticks;
            }
            require(offsets[count]<=total && time[count]<=Integer.MAX_VALUE*(long)scale/1000);
            ms=(int)(time[count]*1000/scale);
        }
    }
    private final byte[] header;
    private final List<Part> parts=new ArrayList<>();
    final long length;
    private static final class Part {
        final long start,source;
        final int size,number,oldId;
        Part(long start,Track t,int i) {
            this.start=start;
            source=t.offsets[i];
            size=(int)(t.offsets[i+1]-source);
            number=t.number;
            oldId=t.oldId;
        }
    }
    DashMux(Track v,Track a) throws IOException {
        require(v.number==1 && a.number==2 && Math.abs(v.ms-a.ms)<3000);
        byte[] mvhd=v.mvhd.clone();
        put(mvhd,mvhd.length-4,3);
        byte[] moov=box("moov",mvhd,v.trak,a.trak,box("mvex",v.trex,a.trex));
        byte[] index=v.index.clone();
        long offset=v.ftyp.length+moov.length+index.length;
        int pos=index.length-v.count*12;
        int j=0;
        for(int i=0;i<v.count;i++) {
            long start=offset;
            Part video=new Part(offset,v,i);
            parts.add(video);
            offset+=video.size;
            while(j<a.count && (i==v.count-1 ||
                    a.time[j]*1000/a.scale<v.time[i+1]*1000/v.scale)) {
                Part audio=new Part(offset,a,j++);
                parts.add(audio);
                offset+=audio.size;
            }
            require(offset-start<=Integer.MAX_VALUE);
            put(index,pos+i*12,(int)(offset-start));
        }
        ByteArrayOutputStream init=new ByteArrayOutputStream();
        init.write(v.ftyp);
        init.write(moov);
        init.write(index);
        header=init.toByteArray();
        length=offset;
    }
    private Part cached;
    private byte[] patch;
    private static void fill(Source s,long p,byte[] b,int from) throws IOException {
        while(from<b.length) {
            int n=s.read(p+from,b,from,b.length-from);
            require(n>0 && n<=b.length-from);
            from+=n;
        }
    }
    private static byte[] fragment(Source s,Part part,int seq) throws IOException {
        byte[] head=new byte[8];
        fill(s,part.source,head,0);
        int size=get(head,0);
        require(get(head,4)==id("moof") && size>=32 && size<=256*1024 && size<=part.size-8);
        byte[] b=Arrays.copyOf(head,size);
        fill(s,part.source,b,8);
        int mf=find(b,8,size,"mfhd");
        require(get(b,mf)>=16);
        put(b,mf+12,seq);
        int traf=find(b,8,size,"traf");
        int tf=find(b,traf+8,traf+get(b,traf),"tfhd");
        require(get(b,tf)>=16 && (get(b,tf+8)&1)==0 && get(b,tf+12)==part.oldId);
        put(b,tf+12,part.number);
        return b;
    }
    synchronized int read(Source video,Source audio,long p,byte[] b,int off,int n) throws IOException {
        require(p>=0 && off>=0 && n>=0 && off<=b.length-n);
        if(n==0) return 0;
        if(p>=length) return -1;
        if(p<header.length) {
            n=Math.min(n,header.length-(int)p);
            System.arraycopy(header,(int)p,b,off,n);
            return n;
        }
        int lo=0,hi=parts.size();
        while(lo+1<hi) {
            int mid=(lo+hi)/2;
            if(parts.get(mid).start<=p) lo=mid;
            else hi=mid;
        }
        Part part=parts.get(lo);
        Source source=part.number==1?video:audio;
        if(cached!=part) {
            patch=fragment(source,part,lo+1);
            cached=part;
        }
        int delta=(int)(p-part.start);
        if(delta<patch.length) {
            n=Math.min(n,patch.length-delta);
            System.arraycopy(patch,delta,b,off,n);
            return n;
        }
        int result=source.read(part.source+delta,b,off,Math.min(n,part.size-delta));
        require(result>0);
        return result;
    }
}
