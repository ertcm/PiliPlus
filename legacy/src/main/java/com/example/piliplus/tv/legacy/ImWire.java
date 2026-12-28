package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.*;
import java.util.zip.GZIPInputStream;
import okio.Buffer;
import okio.ByteString;
import okhttp3.*;

/** Bounded protobuf fields used by lib/grpc/bilibili/app/im/v1.pb.dart. */
final class ImWire {
    static final int LIMIT=512*1024;
    private final Map<Integer,List<ByteString>> fields=new TreeMap<>();
    private static long read(Buffer in) throws IOException {
        long value=0;
        for(int shift=0;shift<=63;shift+=7) {
            if(in.exhausted()) throw new EOFException();
            int b=in.readByte()&255;
            if(shift==63 && b>1) throw new IOException();
            value|=(long)(b&127)<<shift;
            if(b<128) return value;
        }
        throw new IOException();
    }

    private static void write(Buffer out,long v) {
        while((v&~127L)!=0) { out.writeByte((int)v|128); v>>>=7; }
        out.writeByte((int)v);
    }

    static ImWire parse(ByteString bytes) throws IOException {
        if(bytes.size()>LIMIT) throw new IOException();
        Buffer in=new Buffer().write(bytes);
        ImWire result=new ImWire();
        int count=0;
        while(!in.exhausted()) {
            long tag=read(in);
            if(tag<8 || tag>Integer.MAX_VALUE || ++count>2048) throw new IOException();
            long size;
            switch((int)tag&7) {
                case 0: result.add((int)tag,new Buffer().writeLong(read(in)).readByteString()); continue;
                case 1: size=8; break;
                case 2: size=read(in); break;
                case 5: size=4; break;
                default: throw new IOException();
            }
            if(size<0 || size>in.size()) throw new IOException();
            result.add((int)tag,in.readByteString(size));
        }
        return result;
    }

    private ImWire add(int tag,ByteString value) {
        List<ByteString> values=fields.get(tag);
        if(values==null) fields.put(tag,values=new ArrayList<>());
        values.add(value);
        return this;
    }

    ByteString bytes() {
        Buffer out=new Buffer();
        for(Map.Entry<Integer,List<ByteString>> entry:fields.entrySet()) {
            int tag=entry.getKey();
            for(ByteString body:entry.getValue()) {
                write(out,tag);
                if((tag&7)==0) write(out,new Buffer().write(body).readLong());
                else {
                    if((tag&7)==2) write(out,body.size());
                    out.write(body);
                }
            }
        }
        return out.readByteString();
    }

    ImWire set(int id,long n) {
        fields.remove(id*8);
        return add(id*8,new Buffer().writeLong(n).readByteString());
    }
    ImWire put(int id,ImWire value) { return add(id*8+2,value.bytes()); }
    ImWire text(int id,String s) { fields.remove(id*8+2); return add(id*8+2,ByteString.encodeUtf8(s)); }
    ImWire clear(int id) { fields.remove(id*8+2); return this; }
    long num(int id) {
        List<ByteString> vs=fields.get(id*8);
        return vs==null?0:new Buffer().write(vs.get(vs.size()-1)).readLong();
    }
    List<ByteString> all(int id) {
        List<ByteString> vs=fields.get(id*8+2);
        return vs==null?Collections.emptyList():vs;
    }
    boolean has(int id) { return !all(id).isEmpty(); }
    ByteString last(int id) {
        List<ByteString> vs=all(id);
        return vs.isEmpty()?ByteString.EMPTY:vs.get(vs.size()-1);
    }
    ImWire child(int id) throws IOException { return parse(last(id)); }
    String str(int id) { return last(id).utf8(); }

    static ImWire frame(byte[] data) throws IOException {
        if(data.length<5 || data.length>LIMIT+5) throw new IOException();
        Buffer in=new Buffer().write(data);
        int flag=in.readByte();
        if(in.readInt()!=in.size() || (flag!=0 && flag!=1)) throw new IOException();
        if(flag==0) return parse(in.readByteString());
        try(GZIPInputStream gzip=new GZIPInputStream(in.inputStream())) {
            return parse(ByteString.of(Transport.bounded(gzip,LIMIT)));
        }
    }

    enum Method { SessionSecondary, GetImSettings, SetImSettings, KeywordBlockingList, KeywordBlockingAdd, KeywordBlockingDelete }

    static Request request(Account.Login owner,Method method,ImWire payload) throws IOException {
        if(owner==null || owner.access.isEmpty() || !owner.writable()) throw new Transport.Failure("请使用 TV 扫码登录");
        String app="android_hd",os="android";
        ImWire meta=new ImWire().text(1,owner.access).text(2,app).text(3,os).set(4,2001100).text(5,"master").text(7,os);
        ImWire device=new ImWire().set(1,5).set(2,2001100).text(4,app).text(5,os).text(7,"master").text(13,"2.0.1");
        ImWire fawkes=new ImWire().text(1,app).text(2,"prod").text(3,UUID.randomUUID().toString().substring(0,8));
        ByteString body=payload.bytes();
        return new Request.Builder().url("https://app.bilibili.com/bilibili.app.im.v1.im/"+method.name())
                .header("User-Agent",TvLogin.UA).header("Cache-Control","no-store")
                .header("authorization","identify_v1 "+owner.access)
                .header("grpc-accept-encoding","gzip,identity")
                .header("x-bili-metadata-bin",meta.bytes().base64())
                .header("x-bili-device-bin",device.bytes().base64())
                .header("x-bili-fawkes-req-bin",fawkes.bytes().base64())
                .post(RequestBody.create(MediaType.parse("application/grpc"),
                        new Buffer().writeByte(0).writeInt(body.size()).write(body).readByteArray())).build();
    }

    static ImWire call(Catalog c,Account.Login owner,Method method,ImWire payload) throws Exception {
        if(owner!=Account.currentLogin()) throw new Transport.Failure("账号已变化");
        Call call=c.net.start(request(owner,method,payload),15);
        try(Response res=call.execute()) {
            if(!res.isSuccessful() || res.body()==null || !res.header("Content-Type","").startsWith("application/grpc")
                    || !"0".equals(res.header("grpc-status"))) throw new Transport.Failure("消息服务未确认请求，请检查 TV 登录状态");
            ImWire result=frame(Transport.bounded(res.body().byteStream(),LIMIT+5));
            if(owner!=Account.currentLogin()) throw new Transport.Failure("账号已变化");
            return result;
        } finally { c.net.finished(call); }
    }
}
