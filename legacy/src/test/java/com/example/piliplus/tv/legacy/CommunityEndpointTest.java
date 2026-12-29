package com.example.piliplus.tv.legacy;

import java.io.IOException;
import org.junit.Test;
import okhttp3.Request;
import static org.junit.Assert.*;

public class CommunityEndpointTest {
    private static final String USER="01234567890123456789012345678901";
    private static final String BV="BV1xx411c7mD";
    private final CommunityEndpoint custom=CommunityEndpoint.parse(" HTTPS://Test.Example:8443/base/api/ ");

    @Test public void normalizeAddressesAndKeepLegacyIdentity() {
        assertSame(CommunityEndpoint.DEFAULT,CommunityEndpoint.parse("https://BSB.PrTS.cc:443/api/"));
        assertEquals("communityUser",CommunityEndpoint.DEFAULT.userKey);
        assertEquals("https://test.example:8443/base",custom.base);
        assertEquals("test.example:8443/base",custom.name);
        assertEquals(custom.userKey,CommunityEndpoint.parse(custom.base+"/").userKey);
        assertNotEquals(custom.userKey,CommunityEndpoint.DEFAULT.userKey);
        assertNotEquals(custom.userKey,CommunityEndpoint.parse("https://test.example:8443/").userKey);
        assertEquals("https://[2001:db8::1]:8443",CommunityEndpoint.parse("https://[2001:db8::1]:8443/").base);
    }

    @Test public void refuseAmbiguousOrCredentialBearingAddresses() {
        assertNull(CommunityEndpoint.parse(null));
        for(String bad:new String[]{"","http://host","https://","https:///path","https://host:",
                "https://host?userID=secret","https://h#x","https://user:pw@h","https://@host",
                "https://hos t","https://h/../root","https://h/./api","https://h/%2e%2e",
                "https://h\\p","https://h:0","https://h/api/api/","https://h/base//api","https://h:70000","https://host/\nabc"})
            assertNull(bad,CommunityEndpoint.parse(bad));
        assertThrows(IllegalArgumentException.class,()->custom.api("../userInfo"));
        assertThrows(IllegalArgumentException.class,()->custom.request(CommunityEndpoint.DEFAULT.api("userInfo")));
        assertThrows(IllegalArgumentException.class,()->custom.segments("notBV",0));
    }

    @Test public void allReadsAndWritesHaveTheSameOriginAndNoBiliSession() throws Exception {
        Community service=new Community(custom);
        Request stats=service.statsRequest(USER);
        assertEquals("no-store",stats.header("Cache-Control"));
        assertEquals(USER,stats.url().queryParameter("userID"));
        assertEquals("[\"viewCount\",\"minutesSaved\",\"segmentCount\"]",stats.url().queryParameter("values"));
        Request segments=custom.segments(BV,111);
        assertNull(segments.url().queryParameter("userID"));
        assertEquals("111",segments.url().queryParameter("cid"));
        Request vote=service.vote("abc123",1,USER);
        assertTrue(custom.matches(vote.url(),"voteOnSponsorTime"));
        assertFalse(CommunityEndpoint.DEFAULT.matches(vote.url(),"voteOnSponsorTime"));
        assertEquals("不支持的空降助手操作",new Community(CommunityEndpoint.DEFAULT).send(vote));
        for(Request r:new Request[]{vote,stats,segments,service.submit(new org.json.JSONObject()),
                service.bind(BV,1,2500,"abcdef12345",USER)}) {
            assertTrue(r.url().toString().startsWith(custom.base+"/api/"));
            assertEquals("PiliPlus",r.header("Origin"));
            assertNull(r.header("Cookie"));
            assertNull(r.header("Authorization"));
        }
        assertThrows(IllegalArgumentException.class,()->service.statsRequest("short"));
    }

    @Test public void requireFiniteServerUptime() {
        assertEquals(custom.base+"/api/status/uptime",custom.api("status/uptime").toString());
        assertTrue(Community.online("0"));
        assertTrue(Community.online(" 78.900\n"));
        for(String value:new String[]{"","<html>","-1","NaN","Infinity","1e309","ok","12:32","0x64p4"})
            assertFalse(value,Community.online(value));
    }

    @Test public void statsMustBeComplete() throws Exception {
        assertEquals("贡献片段    8 个\n帮助跳过    3012345678 次\n节省时间    14.8 分钟",
                Community.statsText("{\"viewCount\":3012345678,\"segmentCount\":8,\"minutesSaved\":14.76}"));
        for(String bad:new String[]{"{}","<html>","{\"viewCount\":0,\"segmentCount\":1}",
                "{\"viewCount\":0,\"segmentCount\":1,\"minutesSaved\":-1}",
                "{\"viewCount\":\"5\",\"segmentCount\":0,\"minutesSaved\":3}",
                "{\"viewCount\":1.5,\"segmentCount\":0,\"minutesSaved\":3}"})
            assertThrows(IOException.class,()->Community.statsText(bad));
    }

    @Test public void neverSendPrivateOrCustomRequestsToDefaultMirrors() {
        Request request=CommunityEndpoint.DEFAULT.segments(BV,2);
        for(Request r:new Request[]{new Community(CommunityEndpoint.DEFAULT).statsRequest(USER),
                custom.segments(BV,2),CommunityEndpoint.parse("https://bsb.prts.cc:8888").segments(BV,2)}) {
            assertThrows(IOException.class,()->CommunityRoutes.mirror(r,
                    r.url().newBuilder().host("mirror.yqu.moe").port(443).build().toString()));
            assertThrows(IOException.class,()->CommunityRoutes.alternate(r,request));
        }
    }

    @Test public void diagnosticsUseSelectedAddressButNoId() {
        String report=CommunityRoutes.probe(new Transport(),false,custom,(net,r,six,trace,gate)->{
            assertEquals(custom.base+"/api/skipSegments?videoID="+BV,r.url().toString());
            assertNull(r.header("Cookie"));
            return new CommunityRoutes.Result(new okhttp3.Response.Builder().request(r)
                    .protocol(okhttp3.Protocol.HTTP_1_1).code(404).message("test").build(),new byte[0]);
        });
        assertTrue(report,report.contains("test.example HTTP 404"));
        assertFalse(report,report.contains("bsb.prts.cc"));
    }
}
