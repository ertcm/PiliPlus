package com.example.piliplus.tv.legacy;

import java.util.*;
import java.nio.ByteBuffer;
import java.io.*;
import org.json.*;
import okio.ByteString;

final class LiveMessages {
    static boolean allowed(String host,int port) {
        return (port==443 || port==2245) && host.matches("[a-zA-Z0-9-]+[.]chat[.]bilibili[.]com");
    }

    static ByteString packet(int op,String data) throws IOException {
        byte[] body=data.getBytes("UTF-8");
        return ByteString.of(ByteBuffer.allocate(16+body.length).putInt(16+body.length)
                .putShort((short)16).putShort((short)1).putInt(op).putInt(1).put(body).array());
    }

    static List<Comments.Row> parse(byte[] bytes) throws IOException,JSONException {
        return parse(bytes,false);
    }

    private static List<Comments.Row> parse(byte[] bytes,boolean nested) throws IOException,JSONException {
        List<Comments.Row> rows=new ArrayList<>();
        ByteBuffer input=ByteBuffer.wrap(bytes);
        while(input.hasRemaining() && rows.size()<30) {
            if(input.remaining()<16) throw new IOException("Incomplete header");
            int start=input.position(), size=input.getInt(), header=input.getShort()&65535;
            int version=input.getShort()&65535, op=input.getInt();
            if(header<16 || size<header || size>bytes.length-start || size>524288 || version>2 || (nested && version>1))
                throw new IOException("Unsupported packet");
            input.position(start+size);
            if(op!=5 && op!=8) continue;
            if(version==2) {
                try(InputStream zipped=new java.util.zip.InflaterInputStream(
                        new ByteArrayInputStream(bytes,start+header,size-header))) {
                    List<Comments.Row> batch=parse(Transport.bounded(zipped,524288),true);
                    rows.addAll(batch.subList(0,Math.min(30-rows.size(),batch.size())));
                }
                continue;
            }
            JSONObject json=new JSONObject(new String(bytes,start+header,size-header,"UTF-8"));
            if(op==8 && json.optInt("code",-1)!=0) throw new IOException("Denied");
            if(!json.optString("cmd").startsWith("DANMU_MSG")) continue;
            JSONArray info=json.optJSONArray("info");
            if(info==null) continue;
            JSONArray meta=info.optJSONArray(0);
            add(rows,info.optString(1),meta==null ? -1 : meta.optInt(3,-1),meta==null ? 1 : meta.optInt(1,1));
        }
        return rows;
    }

    static void add(List<Comments.Row> rows,String raw,int color,int mode) {
        String text=raw.replace('\n',' ').replace('\r',' ').trim();
        if(!text.isEmpty() && text.length()<=80)
            rows.add(new Comments.Row(0,color|0xff000000,mode==4 || mode==5 ? mode : 1,text));
    }

    final LinkedHashSet<String> seen=new LinkedHashSet<>();
    List<Comments.Row> history(JSONArray list) {
        List<Comments.Row> rows=new ArrayList<>();
        if(list==null) return rows;
        for(int i=Math.max(0,list.length()-30);i<list.length();i++) {
            JSONObject entry=list.optJSONObject(i);
            if(entry==null) continue;
            String body=entry.optString("text");
            String id=entry.optString("id_str","");
            if(id.isEmpty()) id=entry.optString("timeline")+":"+entry.optLong("uid")+":"+body;
            if(!seen.add(id)) continue;
            if(seen.size()>120) seen.remove(seen.iterator().next());
            add(rows,body,entry.optInt("color",-1),entry.optInt("mode",1));
        }
        return rows;
    }
}
