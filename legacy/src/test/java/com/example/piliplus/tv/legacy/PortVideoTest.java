package com.example.piliplus.tv.legacy;

import org.junit.Test;
import static org.junit.Assert.*;
import okhttp3.Request;
import okio.Buffer;
import org.json.JSONObject;

public class PortVideoTest {
    private static final String ID="aZ0-9_abcDE";
    @Test public void input() {
        for(String prefix:new String[]{"","youtu.be/","https://www.youtube.com/watch?v=",
                "m.youtube.com/shorts/","youtube.com/embed/","youtube.com/live/"})
            assertEquals(ID,Community.youtube(prefix+ID));
        assertNull(Community.youtube("youtube.com.fake/shorts/"+ID));
        assertNull(Community.youtube("youtube.com/watch?v="+ID+"&v="+ID));
        assertNull(Community.youtube("https://bad@youtu.be/"+ID));
        assertNull(Community.youtube(ID+"0"));
    }
    @Test public void lookup() throws Exception {
        assertEquals("",Community.binding(404,""));
        assertEquals(ID,Community.binding(200,new JSONObject().put("ytbID",ID).toString()));
        for(int status:new int[]{200,302,403,500}) {
            try { Community.binding(status,"{}"); fail(); } catch(java.io.IOException expected) {}
        }
        assertFalse(Community.bound("{}"));
        assertTrue(Community.bound("{\"UUID\":\"ok-123\"}"));
    }
    @Test public void payload() throws Exception {
        Request r=new Community(CommunityEndpoint.DEFAULT).bind("BV1xx411c7mD",4987654321L,15500,ID,"12345678901234567890123456789012");
        assertEquals("https://bsb.prts.cc/api/portVideo",r.url().toString());
        assertEquals("POST",r.method());
        Buffer b=new Buffer();
        r.body().writeTo(b);
        JSONObject data=new JSONObject(b.readUtf8());
        assertEquals("4987654321",data.get("cid"));
        assertEquals(16,data.getInt("biliDuration"));
        assertEquals(ID,data.getString("ytbID"));
    }
}
