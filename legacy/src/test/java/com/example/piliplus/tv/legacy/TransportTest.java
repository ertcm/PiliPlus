package com.example.piliplus.tv.legacy;

import org.junit.Test;

import static org.junit.Assert.*;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.security.KeyStore;
import java.util.Arrays;
import java.util.zip.Deflater;
import java.util.zip.DeflaterOutputStream;
import java.util.zip.GZIPOutputStream;

import okhttp3.Protocol;
import okhttp3.Request;
import okhttp3.Response;
import okhttp3.ResponseBody;

public final class TransportTest {
    @Test public void exhaustedHeapDoesNotLookLikeAnOfflineServer() {
        assertEquals("应用内存不足，请返回后重试", Transport.explain(new OutOfMemoryError()));
    }

    @Test public void allowSlowColdFeedsWithoutIncreasingTheTotalBudget() {
        assertEquals(8, Transport.feedTimeout(14, 0));
        assertEquals(12, Transport.feedTimeout(18, 1));
        assertEquals(0, Transport.feedTimeout(18, 2));
        assertEquals(5, Transport.feedTimeout(19, 0));
        for (int api = 14; api <= 23; api++) {
            int seconds = 0;
            for (int attempt = 0; attempt < 5; attempt++)
                seconds += Transport.feedTimeout(api, attempt);
            assertEquals(20, seconds);
            assertEquals(0, Transport.feedTimeout(api, 3));
        }
    }

    private static MediaBridge.Read request(String line) throws IOException {
        return MediaBridge.parse(new ByteArrayInputStream((line + "\r\n\r\n").getBytes("US-ASCII")), "/movie.mp4");
    }

    @Test public void acceptsOnlyOneLocalResourceAndWellFormedRanges() throws Exception {
        MediaBridge.Read head = request("HEAD /movie.mp4 HTTP/1.0");
        assertTrue(head.head);
        assertFalse(head.partial);
        String get = "GET /movie.mp4 HTTP/1.1\r\n";
        MediaBridge.Read part = request(get + "Range: bytes=123-456");
        assertFalse(part.head);
        assertTrue(part.partial);
        assertEquals(123, part.start);
        assertEquals(456, part.end);
        assertEquals(-1, request(get + "range: bytes=128-").end);
        assertNull(request(""));
        assertNull(request("GET /wrong.mp4 HTTP/1.0"));
        assertNull(request("POST /movie.mp4 HTTP/1.1"));
        assertNull(request(get + "Range: bytes=70-2"));
        assertNull(request(get + "Range: bytes=0-\r\nRange: bytes=1-"));
        assertNull(request(get + "Range: bytes=999999999999999999999-"));
        assertNull(request(get + "Host: " + new String(new char[8192]).replace('\0', 'a')));
    }

    private static Response video(int code, String range, String mime, int length) {
        return new Response.Builder().request(new Request.Builder().url("https://example.com/").build())
                .protocol(Protocol.HTTP_1_1).code(code).message("response").header("Content-Type", mime)
                .header("Content-Range", range).body(ResponseBody.create(null, new byte[length])).build();
    }

    @Test public void downloadDistinguishesRangeRejectionFromAuthenticationFailure() throws Exception {
        String tag="\"stable\"";
        Response partial=video(206,"bytes 50-99/100","video/mp4",50).newBuilder().header("ETag",tag).build();
        assertEquals(100,MediaReader.downloadLength(partial,50,tag));
        assertThrows(Offline.Restart.class,()->MediaReader.downloadLength(partial,50,"\"different\""));
        assertThrows(Offline.Restart.class,()->MediaReader.downloadLength(partial,49,tag));
        assertThrows(Offline.Restart.class,()->MediaReader.downloadLength(video(416,"","text/html",1),50,tag));
        assertThrows(Offline.Restart.class,()->MediaReader.downloadLength(video(200,"","video/mp4",100),50,tag));
        assertThrows(Transport.Failure.class,()->MediaReader.downloadLength(video(403,"","text/html",1),50,tag));
    }

    @Test public void mediaResponsesMustMatchRequestedOffsetAndSize() throws Exception {
        assertEquals(100, MediaBridge.sizeOf(video(200, "", "video/mp4", 100), 0));
        assertEquals(100, MediaBridge.sizeOf(video(206,"bytes 50-99/100","video/mp4",50),50));
        assertThrows(IOException.class, () -> MediaBridge.sizeOf(video(200,"","text/html",200),0));
        assertThrows(IOException.class, () -> MediaBridge.sizeOf(video(200,"","video/mp4",100),10));
        assertThrows(IOException.class, () -> MediaBridge.sizeOf(video(206,"bytes 10-99/100","video/mp4",90),11));
        assertThrows(IOException.class, () -> MediaBridge.sizeOf(video(206,"bytes 10-99/100","video/mp4",89),10));
        assertThrows(Transport.Failure.class, () -> MediaBridge.sizeOf(video(403,"","text/html",60),0));
    }

    @Test public void enforcesHttpsAndKnownHostsWithoutCredentialsOrCustomPorts() throws Exception {
        assertEquals("https://i0.hdslb.com/a", Transport.checked("//i0.hdslb.com/a").toString());
        assertEquals("https://v.bilivideo.com/a", Transport.checked("http://v.bilivideo.com/a").toString());
        assertEquals("bsb.prts.cc", Transport.checked(SponsorBlock.SERVER).host());
        for (String url : Arrays.asList(null,"","file:///x","https://a.bilivideo.com.bad.example/x",
                "https://bsb.prts.cc:8443/", "https://127.0.0.1/", "https://a:b@i0.hdslb.com/a",
                "https://i0.hdslb.com/a#other", "http://api.bilibili.com.local/a"))
            assertThrows(Transport.Failure.class, () -> Transport.checked(url));
    }

    @Test public void supplementalStoreIsLimitedToCommunityRoots() throws Exception {
        KeyStore roots = Transport.communityRoots();
        assertEquals(2, roots.size());
        for (String name : Arrays.asList("isrg-x1", "isrg-x2")) {
            assertTrue(roots.isCertificateEntry(name));
            assertFalse(roots.isKeyEntry(name));
        }
    }

    @Test public void streamingCommentReaderHandlesRawGzipAndDeflateAndCapsInflation() throws Exception {
        byte[] xml = "<i><d>旧电视弹幕</d></i>".getBytes("UTF-8");
        for (int type = 0; type < 4; type++) {
            ByteArrayOutputStream data = new ByteArrayOutputStream();
            if (type == 0) data.write(xml);
            else if (type == 1) {
                try (GZIPOutputStream gzip = new GZIPOutputStream(data)) { gzip.write(xml); }
            } else {
                Deflater deflater = new Deflater(6, type == 2);
                try (DeflaterOutputStream zipped = new DeflaterOutputStream(data, deflater)) { zipped.write(xml); }
                finally { deflater.end(); }
            }
            try (InputStream input = CommentStream.open(new ByteArrayInputStream(data.toByteArray()),xml.length)) {
                assertArrayEquals(xml, Transport.bounded(input, 1024));
            }
            try (InputStream input = CommentStream.open(new ByteArrayInputStream(data.toByteArray()),xml.length - 1)) {
                assertThrows(Transport.Failure.class, () -> Transport.bounded(input, 1024));
            }
        }
        assertThrows(Transport.Failure.class, () -> Transport.bounded(new ByteArrayInputStream(xml), 2));
    }
}
