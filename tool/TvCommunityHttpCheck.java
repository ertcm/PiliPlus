// Host JVM only. Redirect both clients to one loopback HTTP fixture before
// DNS or network interceptors. No request may reach the real service.
import com.example.piliplus.TvCommunityHttp;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.*;
import java.util.Map;
import java.util.concurrent.atomic.*;
import okhttp3.*;

class TvCommunityHttpCheck {
    static final AtomicInteger writes = new AtomicInteger();
    static final AtomicInteger delay6 = new AtomicInteger();
    static final AtomicInteger delay4 = new AtomicInteger();
    static final AtomicBoolean drop = new AtomicBoolean();
    static final String endpoint = "https://bsb.prts.cc/api/voteOnSponsorTime?UUID=test";

    static void expect(boolean ok, String note) {
        if (!ok) throw new AssertionError(note);
    }

    static Dispatcher bind(TvCommunityHttp api, String field, String url, AtomicInteger delay) throws Exception {
        var f = TvCommunityHttp.class.getDeclaredField(field);
        f.setAccessible(true);
        var actual = (OkHttpClient) f.get(api);
        var local = actual.newBuilder().dns(host -> {
            throw new UnknownHostException("External DNS disabled for this test");
        }).addInterceptor(chain -> {
            var wait = delay.get();
            if (wait < 0) throw new IOException("No route");
            try { Thread.sleep(wait); }
            catch (InterruptedException e) { throw new IOException(e); }
            return chain.proceed(chain.request().newBuilder().url(url).build());
        }).build();
        f.set(api, local);
        expect(f.get(api) == local, "loopback client");
        return local.dispatcher();
    }

    static Map<String, Object> vote(TvCommunityHttp api, int v6, int v4) {
        delay6.set(v6);
        delay4.set(v4);
        return api.execute(endpoint, true, null, "test", false, true);
    }

    public static void main(String[] args) throws Exception {
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/", exchange -> {
            try (exchange) {
                expect(exchange.getRequestMethod().equals("POST"), "method");
                writes.incrementAndGet();
                if (!drop.get()) exchange.sendResponseHeaders(200, -1);
            }
        });
        server.start();
        var api = new TvCommunityHttp();
        Dispatcher dispatcher = null;
        try {
            var url = "http://127.0.0.1:" + server.getAddress().getPort() + "/";
            dispatcher = bind(api, "client", url, delay4);
            bind(api, "ipv6", url, delay6);
            var first = vote(api, 0, 600);
            expect(Integer.valueOf(200).equals(first.get("status")) && writes.get() == 1, "v6 first");
            expect(first.get("trace").toString().startsWith("IPv6"), "v6 won");
            var second = vote(api, 650, 0);
            expect(Integer.valueOf(200).equals(second.get("status")) && writes.get() == 2, "v4 fallback");
            expect(second.get("trace").toString().startsWith("IPv4"), "v4 won");
            var third = vote(api, -1, 0);
            expect(Integer.valueOf(200).equals(third.get("status")) && writes.get() == 3, "no v6");
            var failed = vote(api, -1, -1);
            expect(Boolean.TRUE.equals(failed.get("unsent")) && writes.get() == 3, "neither route sent");
            drop.set(true);
            var lost = vote(api, 0, 0);
            expect(Boolean.FALSE.equals(lost.get("unsent")) && writes.get() == 4, "lost response");
            drop.set(false);
            for (int i = 0; i < 4; i++) {
                var tied = vote(api, 250, 0);
                expect(Integer.valueOf(200).equals(tied.get("status")), "close finish");
            }
            Thread.sleep(750);
            expect(writes.get() == 8, "duplicate POST");
            System.out.println("Community routing passed: 8 single writes, 1 unsent, no duplicate POST");
        } finally {
            api.close();
            server.stop(0);
            if (dispatcher != null) dispatcher.executorService().shutdownNow();
        }
    }
}
