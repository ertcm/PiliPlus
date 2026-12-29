package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.net.*;
import java.util.Arrays;
import java.util.Collections;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.Test;
import static org.junit.Assert.*;

public class CommunityRoutesTest {
    @Test public void recentReportsDoNotKeepPrivateRequestDetails() throws Exception {
        CommunityRoutes.Recent history=new CommunityRoutes.Recent();
        int epoch=history.generation();
        Community service=new Community(CommunityEndpoint.parse("https://test.example/private"));
        String id="12345678901234567890123456789012";
        CommunityRoutes.Trace trace=new CommunityRoutes.Trace();
        trace.connectionAcquired(null,null);
        CommunityRoutes.Trace[] both={new CommunityRoutes.Trace(),trace};
        history.add(epoch,service.vote("hidden_uuid",0,id),CommunityRoutes.Mode.PREFER_SIX,1,both,0,
                new SocketTimeoutException("private "+id));
        String report=history.lines();
        assertTrue(report.contains("投票"));
        assertTrue(report.contains("IPv6"));
        assertTrue(report.contains("连接复用"));
        assertTrue(report.contains("超时"));
        for(String secret:new String[]{id,"private","test.example","hidden_uuid","IPv4"})
            assertFalse(report.contains(secret));
        for(int i=0;i<7;i++)
            history.add(epoch,service.statsRequest(id),CommunityRoutes.Mode.AUTO,0,both,200+i,null);
        assertFalse(history.lines().contains("HTTP 200"));
        assertEquals(6,history.lines().split("\n\n").length);
        assertTrue(history.lines().startsWith("贡献统计 · HTTP 206"));
        history.clear();
        history.add(epoch,service.statsRequest(id),CommunityRoutes.Mode.AUTO,0,both,200,null);
        assertTrue(history.lines().isEmpty());
    }

    @Test public void chooseProxyOrV6WithoutChangingVideoPreference() {
        assertEquals(CommunityRoutes.Mode.AUTO,CommunityRoutes.mode(false,false,false));
        assertEquals(CommunityRoutes.Mode.ONLY_FOUR,CommunityRoutes.mode(false,true,false));
        assertEquals(CommunityRoutes.Mode.PREFER_SIX,CommunityRoutes.mode(false,true,true));
        assertEquals(CommunityRoutes.Mode.PREFER_SIX,CommunityRoutes.mode(false,false,true));
        assertEquals(CommunityRoutes.Mode.PROXY,CommunityRoutes.mode(true,true,true));
        assertEquals(CommunityRoutes.Mode.PROXY,CommunityRoutes.mode(true,false,false));
    }

    @Test public void preferredRouteCannotCauseDuplicateSubmission() throws Exception {
        CommunityRoutes.Gate fast=new CommunityRoutes.Gate();
        fast.claim(true);
        assertFalse(fast.waitForPreferred(250));
        assertThrows(IOException.class,()->fast.claim(false));
        CommunityRoutes.Gate unavailable=new CommunityRoutes.Gate();
        unavailable.unavailable();
        assertTrue(unavailable.waitForPreferred(250));
        unavailable.claim(false);
        assertThrows(IOException.class,()->unavailable.claim(true));
        CommunityRoutes.Gate delayed=new CommunityRoutes.Gate();
        assertTrue(delayed.waitForPreferred(0));
        delayed.claim(true);
        assertThrows(IOException.class,()->delayed.claim(false));
    }

    @Test public void redirectOnlyPublicSegmentQueries() throws Exception {
        String path="/api/skipSegments?videoID=BV1Fs2WzTEqC&cid=456";
        okhttp3.Request req=new okhttp3.Request.Builder().url("https://bsb.prts.cc"+path)
                .header("Cookie","private").header("Authorization","private").build();
        for(String host:new String[]{"mirror.yqu.moe","bsb.liangyixiao.top","bsb.wufeng.site"}) {
            String dest="https://"+host+path;
            okhttp3.Request next=CommunityRoutes.mirror(req,dest);
            assertNull(next.header("Cookie"));
            assertNull(next.header("Authorization"));
            assertEquals(dest,next.url().toString());
            assertThrows(IOException.class,()->CommunityRoutes.mirror(next,dest));
            assertThrows(IOException.class,()->CommunityRoutes.mirror(req.newBuilder()
                    .post(okhttp3.RequestBody.create(null,"")).build(),dest));
            for(String invalid:new String[]{dest+"&userID=abc",dest.replace("https:","http:"),
                    dest.replace(host,host+".invalid"),dest.replace(host,host+":8443"),
                    dest.replace("456","457"),dest.replace("skipSegments","voteOnSponsorTime")})
                assertThrows(IOException.class,()->CommunityRoutes.mirror(req,invalid));
        }
    }

    private okhttp3.Request request(boolean write) {
        okhttp3.Request.Builder b=new okhttp3.Request.Builder()
                .url("https://bsb.prts.cc/api/skipSegments?videoID=BV1Fs2WzTEqC");
        if(write) b.post(okhttp3.RequestBody.create(null,""));
        return b.build();
    }
    private CommunityRoutes.Result response(okhttp3.Request req,int status) {
        return new CommunityRoutes.Result(new okhttp3.Response.Builder().request(req)
                .protocol(okhttp3.Protocol.HTTP_1_1).code(status).message("test")
                .header("Location","https://mirror.yqu.moe/api/skipSegments?videoID=BV1Fs2WzTEqC")
                .build(),new byte[0]);
    }
    @Test public void failedConnectionIsFencedBeforeRetryingWrite() throws Exception {
        CommunityRoutes.Gate[] old={null};
        AtomicInteger attempts=new AtomicInteger();
        CommunityRoutes.Result result=CommunityRoutes.execute(new Transport(),request(true),100,(n,r,l,g)->{
            if(attempts.incrementAndGet()==1) {
                old[0]=g;
                throw new SocketTimeoutException();
            }
            assertThrows(IOException.class,old[0]::claim);
            g.claim();
            return response(r,200);
        });
        assertEquals(2,attempts.get());
        assertEquals(200,result.code);
    }
    @Test public void noPostReplayOrRedirectAfterSend() throws Exception {
        AtomicInteger attempts=new AtomicInteger();
        assertThrows(SocketTimeoutException.class,()->CommunityRoutes.execute(new Transport(),request(true),100,
                (n,r,l,g)->{ attempts.incrementAndGet(); g.claim(); throw new SocketTimeoutException(); }));
        assertEquals(1,attempts.get());
        assertEquals(302,CommunityRoutes.execute(new Transport(),request(true),100,
                (n,r,l,g)->{ attempts.incrementAndGet(); g.claim(); return response(r,302); }).code);
        assertEquals(2,attempts.get());
        assertTrue(Community.error(302).contains("未向镜像"));
    }
    @Test public void disconnectedMirrorRotatesWithoutCredentials() throws Exception {
        AtomicInteger count=new AtomicInteger();
        okhttp3.Request start=request(false).newBuilder().header("Cookie","private").build();
        CommunityRoutes.Result out=CommunityRoutes.execute(new Transport(),start,100,(n,r,l,g)->{
            int i=count.incrementAndGet();
            if(i==1) { g.claim(); return response(r,302); }
            assertNull(r.header("Cookie"));
            assertEquals(start.url().encodedQuery(),r.url().encodedQuery());
            if(i==2) {
                assertEquals("mirror.yqu.moe",r.url().host());
                throw (IOException)new javax.net.ssl.SSLHandshakeException("closed").initCause(new java.io.EOFException());
            }
            assertEquals("bsb.liangyixiao.top",r.url().host());
            g.claim();
            return response(r,200);
        });
        assertEquals(200,out.code);
        assertEquals(3,count.get());
    }

    @Test public void badCertificateAndWritesNeverSwitchHosts() throws Exception {
        AtomicInteger count=new AtomicInteger();
        assertThrows(javax.net.ssl.SSLHandshakeException.class,()->CommunityRoutes.execute(
                new Transport(),request(false),100,(n,r,l,g)->{
                    if(count.incrementAndGet()==1) return response(r,302);
                    throw (IOException)new javax.net.ssl.SSLHandshakeException("certificate").initCause(
                            new java.security.cert.CertificateException());
                }));
        assertEquals(2,count.get());
        assertThrows(IOException.class,()->CommunityRoutes.alternate(request(true),request(false)));
        assertThrows(IOException.class,()->CommunityRoutes.alternate(request(false).newBuilder()
                .url("https://bsb.prts.cc/api/skipSegments?userID=secret").build(),request(false)));
    }

    @Test public void trustStoresMatchMirrorAndApi() {
        assertFalse(CommunityRoutes.needsIsrg("bsb.wufeng.site",19));
        assertFalse(CommunityRoutes.needsIsrg("other.example",14));
        for(String host:new String[]{"bsb.prts.cc","mirror.yqu.moe","bsb.liangyixiao.top"}) {
            assertTrue(CommunityRoutes.needsIsrg(host,14));
            assertTrue(CommunityRoutes.needsIsrg(host,25));
            assertFalse(CommunityRoutes.needsIsrg(host,26));
        }
    }

    @Test public void diagnosticShowsBrokenHopAndSuccessfulAlternate() {
        AtomicInteger calls=new AtomicInteger();
        String report=CommunityRoutes.probe(new Transport(),false,(n,r,six,t,g)->{
            assertFalse(six);
            assertEquals("GET",r.method());
            assertNull(r.header("Cookie"));
            assertEquals("videoID=BV1xx411c7mD",r.url().encodedQuery());
            int i=calls.incrementAndGet();
            if(i==1) return new CommunityRoutes.Result(new okhttp3.Response.Builder().request(r)
                    .protocol(okhttp3.Protocol.HTTP_1_1).code(302).message("redirect")
                    .header("Location","https://mirror.yqu.moe/api/skipSegments?videoID=BV1xx411c7mD")
                    .build(),new byte[0]);
            if(i==2) {
                t.stage="TLS";
                throw (IOException)new javax.net.ssl.SSLHandshakeException("closed").initCause(new java.io.EOFException());
            }
            return response(r,200);
        });
        assertEquals(3,calls.get());
        assertTrue(report,report.contains("bsb.prts.cc HTTP 302"));
        assertTrue(report,report.contains("mirror.yqu.moe TLS 握手时对端断开"));
        assertTrue(report,report.contains("bsb.liangyixiao.top HTTP 200"));
        assertFalse(report.contains("videoID"));
    }

    @Test public void cancelledProbeStopsOnFirstFailure() {
        AtomicInteger calls=new AtomicInteger();
        String report=CommunityRoutes.probe(new Transport(),true,(n,r,six,t,g)->{
            assertTrue(six);
            calls.incrementAndGet();
            n.cancel();
            throw new SocketTimeoutException();
        });
        assertEquals(1,calls.get());
        assertTrue(report,report.contains("超时"));
    }

    @Test public void oneRetryBudgetAcrossMirrors() {
        AtomicInteger attempts=new AtomicInteger();
        assertThrows(SocketException.class,()->CommunityRoutes.execute(new Transport(),request(false),100,
                (n,r,l,g)->{
                    g.claim();
                    int attempt=attempts.incrementAndGet();
                    if(attempt==1) throw new SocketException();
                    if(attempt==2) return response(r,302);
                    assertEquals("mirror.yqu.moe",r.url().host());
                    throw new SocketException();
                }));
        assertEquals(3,attempts.get());
    }
    @Test public void noRetryOnCancellationOrTlsFailure() {
        AtomicInteger attempts=new AtomicInteger();
        assertThrows(IOException.class,()->CommunityRoutes.execute(new Transport(),request(false),100,
                (n,r,l,g)->{ attempts.incrementAndGet(); n.cancel(); throw new SocketException(); }));
        assertThrows(IOException.class,()->CommunityRoutes.execute(new Transport(),request(false),100,
                (n,r,l,g)->{ attempts.incrementAndGet(); throw new javax.net.ssl.SSLHandshakeException("bad"); }));
        assertEquals(2,attempts.get());
    }

    @Test public void reportSendingRouteEvenWhenBothCallsAreCancelled() throws Exception {
        IOException missing=new UnknownHostException();
        IOException badTls=new javax.net.ssl.SSLHandshakeException("bad");
        IOException timeout=new SocketTimeoutException();
        CommunityRoutes.Gate gate=new CommunityRoutes.Gate();
        assertSame(timeout,gate.failure(missing,timeout));
        assertSame(timeout,gate.failure(timeout,missing));
        assertSame(badTls,gate.failure(timeout,badTls));
        gate.claim(true);
        assertSame(timeout,gate.failure(new IOException("cancelled"),timeout));
        assertFalse(gate.sealBeforeSend());
    }

    @Test public void splitFamiliesWithoutResolvingAgain() throws Exception {
        InetAddress v4 = InetAddress.getByAddress(new byte[4]);
        InetAddress v6 = InetAddress.getByAddress(new byte[16]);
        assertEquals(Collections.singletonList(v4), CommunityRoutes.select(Arrays.asList(v6,v4), false));
        assertEquals(Collections.singletonList(v6), CommunityRoutes.select(Arrays.asList(v6,v4), true));
        assertThrows(UnknownHostException.class,
                () -> CommunityRoutes.select(Collections.singletonList(v4), true));
    }

    @Test public void onlyOneRouteMaySendEvenAfterFailure() throws Exception {
        CommunityRoutes.Gate gate = new CommunityRoutes.Gate();
        AtomicInteger wins = new AtomicInteger();
        CountDownLatch start = new CountDownLatch(1);
        Runnable enter = () -> {
            try {
                start.await();
                gate.claim();
                wins.incrementAndGet();
            } catch (IOException expected) {
            } catch (InterruptedException e) { Thread.currentThread().interrupt(); }
        };
        Thread a = new Thread(enter), b = new Thread(enter);
        a.start();
        b.start();
        start.countDown();
        a.join();
        b.join();
        assertEquals(1, wins.get());
        assertThrows(IOException.class, gate::claim);
    }
}
