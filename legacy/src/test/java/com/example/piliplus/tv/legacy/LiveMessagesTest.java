package com.example.piliplus.tv.legacy;

import org.junit.Test;
import java.io.*;
import java.nio.ByteBuffer;
import java.util.*;
import java.util.zip.DeflaterOutputStream;
import org.json.JSONArray;
import static org.junit.Assert.*;

public class LiveMessagesTest {
    @Test public void parseCompressedFrames() throws Exception {
        byte[] data=LiveMessages.packet(5,"{cmd:'DANMU_MSG',info:[[0,1,24,16711680],'电视']}").toByteArray();
        ByteArrayOutputStream bytes=new ByteArrayOutputStream();
        try(DeflaterOutputStream zip=new DeflaterOutputStream(bytes)) { zip.write(data); zip.write(data); }
        int size=bytes.size()+16;
        byte[] packet=ByteBuffer.allocate(size).putInt(size).putShort((short)16).putShort((short)2)
                .putInt(5).putInt(1).put(bytes.toByteArray()).array();
        List<Comments.Row> rows=LiveMessages.parse(packet);
        assertEquals(2,rows.size());
        assertEquals("电视",rows.get(0).body);
        assertEquals(0xffff0000,rows.get(1).color);
        assertThrows(IOException.class,()->LiveMessages.parse(Arrays.copyOf(packet,size-1)));
        assertThrows(IOException.class,()->LiveMessages.parse(LiveMessages.packet(8,"{code:-1}").toByteArray()));
    }
    @Test public void fixedModeAndIndependentFilters() throws Exception {
        List<Comments.Row> rows=LiveMessages.parse(LiveMessages.packet(5,
                "{cmd:'DANMU_MSG',info:[[0,5,24,65280],'消息']}").toByteArray());
        assertEquals(5,rows.get(0).mode);
        assertTrue(new CommentFilter(true,false,Collections.emptyList()).apply(rows).isEmpty());
        assertTrue(new CommentFilter(false,false,Collections.singletonList("消息")).apply(rows).isEmpty());
        assertEquals(1,new CommentFilter(false,false,Collections.emptyList()).apply(rows).size());
    }
    @Test public void rejectForeignEndpointsAndDeduplicate() throws Exception {
        assertTrue(LiveMessages.allowed("example.chat.bilibili.com",2245));
        assertFalse(LiveMessages.allowed("example.chat.bilibili.com.other",443));
        assertFalse(LiveMessages.allowed("example.chat.bilibili.com",80));
        LiveMessages messages=new LiveMessages();
        JSONArray list=new JSONArray("[{id_str:'1',text:'消息'},{id_str:'2',text:'消息'}]");
        assertEquals(2,messages.history(list).size());
        assertTrue(messages.history(list).isEmpty());
    }
}
