package com.example.piliplus.tv.legacy;

import org.junit.Test;
import java.io.*;
import java.util.zip.GZIPOutputStream;
import okio.*;
import static org.junit.Assert.*;

public class ImOptionsTest {
    // Encoded by the full app generated Dart classes in lib/grpc/bilibili/app/im/v1.pb.dart.
    static final String PAGE="CgoKBggEEgIIexABGiUKBQoDCIkGEggKBuiuv+WuohoCEAIiDgoM5rWL6K+V5raI5oGv";
    static final String SETTINGS="CgbpgJrnn6USFggEEhIKEAgBEgzmtojmga/pgJrnn6USIggFEh4SHAoMCAESBuWFqOmDqBgBCgwIAhIG5YWz5rOoGAA=";

    @Test public void blockedWords() throws Exception {
        ImWire data=new ImWire().set(2,2).set(3,3).put(1,new ImWire().text(1,"示例"));
        ImOptions.Words words=new ImOptions.Words(data);
        assertEquals("新词",words.validate(" 新词 "));
        assertThrows(IOException.class,()->words.validate("示例"));
        assertThrows(IOException.class,()->words.validate("    "));
        assertThrows(IOException.class,()->words.validate("超过长度"));
        ImOptions.Words full=new ImOptions.Words(data.set(2,1));
        assertThrows(IOException.class,()->full.validate("新词"));
    }
    @Test public void cursorAndPrivateId() throws Exception {
        ImWire raw=ImWire.parse(ByteString.decodeBase64(PAGE));
        ImOptions.Fold page=new ImOptions.Fold(raw,new ImWire());
        assertEquals(777L,page.items.get(0).uid);
        assertTrue(page.items.get(0).label.contains("访客"));
        assertEquals("测试消息",page.items.get(0).body);
        assertNotNull(page.next);
        assertNull(new ImOptions.Fold(raw,page.next).next);
        for(int i=0;i<3;i++) assertEquals(i+2,ImOptions.Fold.query(i,page.next).num(3));
        assertThrows(IOException.class,()->ImOptions.Fold.query(3,page.next));
    }
    @Test public void fullAppChanges() throws Exception {
        ImOptions page=new ImOptions(ImWire.parse(ByteString.decodeBase64(SETTINGS)));
        assertEquals("通知",page.title);
        assertEquals("开",page.options.get(0).previous);
        assertEquals("ChYIBBISChAIABIM5raI5oGv6YCa55+l",page.options.get(0).change(0).bytes().base64());
        assertEquals("CiIIBRIeEhwKDAgBEgblhajpg6gYAAoMCAISBuWFs+azqBgB",page.options.get(1).change(1).bytes().base64());
        assertEquals("全部",page.options.get(1).previous);
        assertThrows(IOException.class,()->page.options.get(1).change(0));
    }
    @Test public void compressedAndMalformed() throws Exception {
        ByteArrayOutputStream out=new ByteArrayOutputStream();
        try(GZIPOutputStream gzip=new GZIPOutputStream(out)) { gzip.write(ByteString.decodeBase64(PAGE).toByteArray()); }
        byte[] frame=new Buffer().writeByte(1).writeInt(out.size()).write(out.toByteArray()).readByteArray();
        assertEquals(PAGE,ImWire.frame(frame).bytes().base64());
        frame[1]=1;
        assertThrows(IOException.class,()->ImWire.frame(frame));
        assertThrows(IOException.class,()->ImWire.parse(ByteString.decodeHex("0affff")));
        assertThrows(IOException.class,()->ImWire.parse(ByteString.decodeHex("08808080808080808080808080")));
        assertThrows(IOException.class,()->ImWire.request(null,ImWire.Method.GetImSettings,new ImWire()));
    }
    @Test public void nestedChoicePreservesOriginal() throws Exception {
        ImWire list=new ImWire().put(2,new ImWire().text(2,"开").set(3,1))
                .put(2,new ImWire().text(2,"关"));
        ImWire setting=new ImWire().put(3,new ImWire().text(3,"通知").text(5,"开").put(7,list));
        ImOptions.Option item=new ImOptions.Option(9,setting,"消息");
        ImWire result=item.change(1).child(1).child(2).child(3);
        assertEquals("关",result.str(5));
        assertEquals("开",setting.child(3).str(5));
        assertEquals(1,result.child(7).child(2).num(3));
    }
}
