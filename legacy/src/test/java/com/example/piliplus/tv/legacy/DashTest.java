package com.example.piliplus.tv.legacy;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.Arrays;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;

public class DashTest {
    static byte[] join(byte[]... bytes) throws Exception {
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        for(byte[] part:bytes) out.write(part);
        return out.toByteArray();
    }
    static byte[] box(String type,byte[]... children) throws Exception {
        byte[] b=join(children);
        return ByteBuffer.allocate(b.length+8).putInt(b.length+8).put(type.getBytes("US-ASCII")).put(b).array();
    }
    static byte[] ints(int... values) {
        ByteBuffer b=ByteBuffer.allocate(4*values.length);
        for(int v:values) b.putInt(v);
        return b.array();
    }
    static byte[] fragment(int value) throws Exception {
        return join(box("moof",box("mfhd",ints(0,1)),box("traf",box("tfhd",ints(0x20000,1)))),
                box("mdat",ints(value)));
    }
    static byte[] prefix(boolean audio,int ms) throws Exception {
        int n=fragment(1).length;
        byte[] hdlr=box("hdlr",ints(0,0),(audio?"soun":"vide").getBytes("US-ASCII"));
        return join(box("ftyp",ints(0)),box("moov",box("mvhd",new byte[100]),
                box("trak",box("tkhd",ints(0,0,0,1,0,0,0)),box("mdia",hdlr)),
                box("mvex",box("trex",ints(0,1,0,0,0,0)))),
                box("sidx",ints(0,1,1000,0,0,2,n,ms,0,n,ms,0)));
    }
    static DashMux.Track track(boolean audio,int ms) throws Exception {
        byte[] p=prefix(audio,ms);
        return new DashMux.Track(p,p.length+2*fragment(1).length,audio);
    }
    static DashMux.Source source(boolean audio) throws Exception {
        byte[] file=join(prefix(audio,2000),fragment(audio?21:11),fragment(audio?22:12));
        return (p,b,o,n)->{
            n=Math.min(7,n);
            System.arraycopy(file,(int)p,b,o,n);
            return n;
        };
    }
    @Test public void fragmentedReadsAndBackwardSeek() throws Exception {
        DashMux mux=new DashMux(track(false,2000),track(true,2000));
        DashMux.Source v=source(false),a=source(true);
        byte[] out=new byte[(int)mux.length];
        for(int p=0;p<out.length;) {
            int n=mux.read(v,a,p,out,p,out.length-p);
            assertTrue(n>0);
            p+=n;
        }
        int size=fragment(1).length;
        ByteBuffer b=ByteBuffer.wrap(out);
        for(int i=0;i<4;i++) {
            int start=out.length-(4-i)*size;
            assertEquals(i+1,b.getInt(start+20));
            assertEquals(1+i%2,b.getInt(start+44));
            assertEquals(new int[]{11,21,12,22}[i],b.getInt(start+size-4));
        }
        for(int i=out.length-1;i>=0;i-=13) {
            byte[] byteRead=new byte[1];
            assertEquals(1,mux.read(v,a,i,byteRead,0,1));
            assertEquals(out[i],byteRead[0]);
        }
        assertEquals(-1,mux.read(v,a,out.length,out,0,1));
    }
    @Test public void rejectsTruncationAndDesync() throws Exception {
        byte[] v=prefix(false,2000);
        assertThrows(IOException.class,()->new DashMux.Track(v,v.length+1,false));
        assertThrows(IOException.class,()->new DashMux.Track(v,v.length+999,true));
        assertThrows(IOException.class,()->new DashMux(track(false,2000),track(true,5000)));
        for(int n=0;n<v.length;n++) {
            byte[] cut=Arrays.copyOf(v,n);
            assertThrows(IOException.class,()->new DashMux.Track(cut,9999,false));
        }
    }
    @Test public void filtersUnsupportedFormatsAndHighQuality() throws Exception {
        JSONArray records=new JSONArray("[{id:80,codecs:'avc1.6400'},{id:64,codecs:'hev1.1'},"+
                "{id:16,codecs:'avc1.4200'},{id:32,codecs:'avc1.4D00'}]");
        assertEquals(32,Dash.select(records,64,false).getInt("id"));
        assertEquals(16,Dash.select(records,16,false).getInt("id"));
        assertNull(Dash.select(records,64,true));
    }
    @Test public void loopbackPlayerSeeksAcrossJoinedTracks() throws Exception {
        DashMux mux=new DashMux(track(false,2000),track(true,2000));
        DashMux.Source v=source(false),a=source(true);
        Catalog.Stream stream=new Catalog.Stream(java.util.Collections.emptyList(),16,mux.length);
        try(MediaBridge bridge=new MediaBridge(stream,null,(p,b,o,n)->mux.read(v,a,p,b,o,n))) {
            for(int i:new int[]{0,3,1,2}) {
                long start=mux.length-i*fragment(1).length-4;
                java.net.HttpURLConnection http=(java.net.HttpURLConnection)new java.net.URL(bridge.address())
                        .openConnection(java.net.Proxy.NO_PROXY);
                http.setConnectTimeout(3000);
                http.setReadTimeout(3000);
                http.setRequestProperty("Range","bytes="+start+"-"+(start+3));
                try {
                    assertEquals(206,http.getResponseCode());
                    try(java.io.DataInputStream in=new java.io.DataInputStream(http.getInputStream())) {
                        assertEquals(new int[]{22,12,21,11}[i],in.readInt());
                        assertEquals(-1,in.read());
                    }
                } finally { http.disconnect(); }
            }
        }
    }

    @Test public void bridgeHeadAndBoundedSeek() throws Exception {
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        MediaBridge.serveJoined(new MediaBridge.Read(true,false,0,-1),out,120,(p,b,o,n)->{
            throw new AssertionError("HEAD read media");
        });
        assertTrue(out.toString("US-ASCII").endsWith("Content-Length: 120\r\n\r\n"));
        out.reset();
        MediaBridge.serveJoined(new MediaBridge.Read(false,true,116,500),out,120,(p,b,o,n)->{
            b[o]=(byte)p;
            return 1;
        });
        assertTrue(out.toString("US-ASCII").endsWith("Content-Range: bytes 116-119/120\r\n\r\ntuvw"));
        assertThrows(IOException.class,()->MediaBridge.serveJoined(
                new MediaBridge.Read(false,true,1,5),out,120,(p,b,o,n)->-1));
    }

    @Test public void limitsIndexMemory() throws Exception {
        assertEquals(902,Dash.prefix(new JSONObject("{segment_base:{index_range:'800-901'}}")));
        assertThrows(IOException.class,()->Dash.prefix(new JSONObject("{SegmentBase:{indexRange:'12-999999'}}")));
    }
}
