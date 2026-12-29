package com.example.piliplus.tv.legacy;

import org.conscrypt.Conscrypt;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InterruptedIOException;
import java.net.SocketTimeoutException;
import java.net.SocketException;
import java.io.EOFException;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.util.Collections;
import java.util.HashSet;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLException;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509TrustManager;

import okhttp3.Call;
import okhttp3.ConnectionSpec;
import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.Protocol;
import okhttp3.Request;
import okhttp3.Response;
import okhttp3.TlsVersion;

/** Each screen or stream owns its calls. Cancel also interrupts a blocked read. */
final class Transport {
    private static final String API = "https://api.bilibili.com/x/";
    static final String DESKTOP = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.2 Safari/605.1.15";
    private static final String UA = "Mozilla/5.0 (Linux; Android 7.0; Android TV) AppleWebKit/537.36 " +
            "(KHTML, like Gecko) Chrome/110.0.0.0 Safari/537.36";
    private static OkHttpClient client, community;
    static volatile ProxySettings routing=new ProxySettings(0,"");

    static volatile boolean ipv4Only;

    static synchronized void configure(ProxySettings next,boolean onlyFour) {
        if(next.mode==routing.mode && next.address.equals(routing.address) && ipv4Only==onlyFour) return;
        final OkHttpClient old=client,oldCommunity=community;
        client=null;
        community=null;
        routing=next;
        ipv4Only=onlyFour;
        cleanup(()->{
            if(old!=null) old.connectionPool().evictAll();
            if(oldCommunity!=null) oldCommunity.connectionPool().evictAll();
        });
    }
    // TLS shutdown can write a close_notify record. This includes paths
    // entered through Call.cancel() and Response.close() on some versions
    // of Conscrypt. Never perform either operation on the activity thread.
    private static final ExecutorService CLEANUP = Executors.newFixedThreadPool(2,
            r -> new Thread(r, "legacy-close"));
    private final Set<Call> calls = new HashSet<>();
    private volatile boolean cancelled;
    static volatile boolean retryPublic = true;

    static class Failure extends IOException {
        Failure(String reason) { super(reason); }
    }

    static String explain(Throwable e) {
        if (e instanceof OutOfMemoryError) return "应用内存不足，请返回后重试";
        if (e instanceof Failure) return e.getMessage();
        if (e instanceof java.net.UnknownHostException)
            return "域名解析失败，请检查网络或 DNS";
        if (e instanceof SSLException || e instanceof GeneralSecurityException)
            return "安全连接失败，请检查电视日期和系统证书";
        if (e instanceof SocketTimeoutException || e instanceof InterruptedIOException)
            return "连接超时，请检查网络后重试";
        if (e instanceof IOException) return "无法连接服务器，请检查网络后重试";
        return "数据格式异常，请稍后重试";
    }

    static synchronized OkHttpClient client(boolean supplemental) throws IOException {
        if (supplemental && community != null) return community;
        if (!supplemental && client != null) return client;
        try {
            TrustManagerFactory factory = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
            factory.init(supplemental ? communityRoots() : null);
            X509TrustManager trust = null;
            for (TrustManager candidate : factory.getTrustManagers())
                if (candidate instanceof X509TrustManager) trust = (X509TrustManager) candidate;
            if (trust == null) throw new GeneralSecurityException("Missing device trust manager");
            // ICS has no platform TLS 1.2. Replace the socket implementation only.
            // Keep chain validation, hostname verification and the system trust store.
            SSLContext context = SSLContext.getInstance("TLS", Conscrypt.newProvider());
            context.init(null, new TrustManager[]{trust}, null);
            OkHttpClient built = new OkHttpClient.Builder()
                .proxy(routing.proxy)
                .dns(ipv4Only && routing.mode!=2?CommunityRoutes.FOUR:okhttp3.Dns.SYSTEM)
                .sslSocketFactory(context.getSocketFactory(), trust)
                .connectionSpecs(Collections.singletonList(new ConnectionSpec.Builder(ConnectionSpec.MODERN_TLS)
                    .tlsVersions(TlsVersion.TLS_1_3, TlsVersion.TLS_1_2).build()))
                .protocols(Collections.singletonList(Protocol.HTTP_1_1))
                .followRedirects(false)
                .followSslRedirects(false)
                .connectTimeout(5, TimeUnit.SECONDS)
                .readTimeout(12, TimeUnit.SECONDS)
                .build();
            if (supplemental) community = built; else client = built;
            return built;
        } catch (GeneralSecurityException | LinkageError e) {
            throw new Failure("此设备无法初始化安全连接，请检查系统和处理器架构");
        }
    }

    // Limited to approved community and GitHub update hosts on older Android.
    // Never install these roots into the device or other clients.
    static KeyStore communityRoots() throws GeneralSecurityException, IOException {
        KeyStore store = KeyStore.getInstance(KeyStore.getDefaultType());
        store.load(null, null);
        CertificateFactory factory = CertificateFactory.getInstance("X.509");
        for (String name : new String[]{"isrg-x1", "isrg-x2"}) {
            try (InputStream stream = Transport.class.getResourceAsStream("/trust/" + name + ".pem")) {
                if (stream == null) throw new GeneralSecurityException("Missing community root");
                X509Certificate root = (X509Certificate) factory.generateCertificate(stream);
                root.checkValidity();
                store.setCertificateEntry(name, root);
            }
        }
        return store;
    }

    static HttpUrl checked(String raw) throws Failure {
        if (raw == null || raw.length() > 16384) throw new Failure("媒体地址无效");
        if (raw.startsWith("//")) raw = "https:" + raw;
        if (raw.startsWith("http://")) raw = "https://" + raw.substring(7);
        HttpUrl url = HttpUrl.parse(raw);
        // The official player can return HTTPS media edges on 4483.
        // Never allow that port for APIs, images or arbitrary hosts.
        if (url != null && url.isHttps() && (url.port() == 443 ||
                (url.port()==4483 && url.host().endsWith(".edge.mountaintoys.cn"))) && url.username().isEmpty() &&
                url.password().isEmpty() && url.fragment() == null) {
            String host = url.host();
            if (host.equals("api.bilibili.com") || host.equals("api.live.bilibili.com") || host.equals("comment.bilibili.com") ||
                host.endsWith(".hdslb.com") || host.endsWith(".bilivideo.com") ||
                host.endsWith(".bilivideo.cn") || host.endsWith(".biliimg.com") ||
                host.endsWith(".bilivideo.net") ||
                host.endsWith(".mountaintoys.cn") || host.equals("bsb.prts.cc")) return url;
        }
        throw new Failure("不支持的媒体地址");
    }

    static Request.Builder request(String raw) throws IOException {
        HttpUrl url = checked(raw);
        Request.Builder b = new Request.Builder().url(url);
        // Media transfers are native OkHttp reads, not browser navigation.
        if(mediaHost(url)) return b.header("Referer","https://www.bilibili.com/");
        if(url.host().equals("api.live.bilibili.com"))
            return b.header("User-Agent",DESKTOP).header("Referer","https://live.bilibili.com/")
                    .header("Origin","https://live.bilibili.com");
        Account.attach(b,url);
        if (url.host().equals("bsb.prts.cc")) {
            return b.header("Origin", "PiliPlus").header("X-Ext-Version", BuildConfig.VERSION_NAME);
        }
        if(url.host().equals("api.bilibili.com") && url.encodedPath().equals("/x/article/view"))
            return b.header("User-Agent",DESKTOP).header("Origin","https://www.bilibili.com")
                    .header("Referer","https://www.bilibili.com/read/cv"+url.queryParameter("id")+"/");
        if(url.host().equals("api.bilibili.com") && url.encodedPath().startsWith("/x/polymer/web-dynamic/v1/")) {
            String mid=url.queryParameter("host_mid");
            return b.header("User-Agent",DESKTOP).header("Origin","https://space.bilibili.com")
                    .header("Referer",mid==null?"https://www.bilibili.com/":"https://space.bilibili.com/"+mid+
                            (url.encodedPath().contains("/opus/")?"/opus":"/dynamic"));
        }
        if (url.host().equals("api.bilibili.com") && (url.encodedPath().equals("/x/space/wbi/arc/search") ||
                url.encodedPath().startsWith("/x/polymer/web-space/") ||
                url.encodedPath().equals("/x/series/archives")))
            return b.header("Origin","https://space.bilibili.com")
                    .header("Referer","https://space.bilibili.com/" + url.queryParameter("mid"))
                    .header("User-Agent",DESKTOP);
        if (url.host().equals("api.bilibili.com") &&
                url.encodedPath().startsWith("/x/web-interface/popular/series/")) {
            String number = url.queryParameter("number");
            return b.header("Origin","https://www.bilibili.com")
                    .header("Referer","https://www.bilibili.com/v/popular/weekly" +
                            (number == null ? "" : "?num=" + number))
                    .header("User-Agent",DESKTOP);
        }
        return b.header("User-Agent", UA).header("Referer", "https://www.bilibili.com/");
    }

    static void cleanup(Runnable action) { CLEANUP.execute(action); }

    void cancel() {
        final Call[] pending;
        synchronized (this) {
            if (cancelled) return;
            cancelled = true;
            if (calls.isEmpty()) return;
            pending = calls.toArray(new Call[0]);
            calls.clear();
        }
        cleanup(() -> {
            for (Call call : pending) call.cancel();
        });
    }

    boolean closed() { return cancelled; }

    static boolean mediaHost(HttpUrl url) {
        String h=url.host();
        return h.endsWith(".bilivideo.com") || h.endsWith(".bilivideo.cn") ||
                h.endsWith(".bilivideo.net") || h.endsWith(".mountaintoys.cn");
    }

    static Request mediaRedirect(Request from,String location) throws IOException {
        HttpUrl next=location==null?null:from.url().resolve(location);
        if(next==null || !next.isHttps() || next.equals(from.url()) || !from.url().isHttps() ||
                !mediaHost(from.url()) || !next.username().isEmpty() || !next.password().isEmpty() ||
                next.fragment()!=null || next.toString().length()>16384)
            throw new Failure("媒体线路跳转无效");
        // These two delivery nodes are redirect destinations only. Never
        // accept them as ordinary API, image, or initial playback URLs.
        boolean delivery=from.url().host().endsWith(".bilivideo.com") && next.port()==443 &&
                (next.host().equals("zz12.yirujs.com") || next.host().equals("zz13.yirujs.com"));
        if(!delivery && !mediaHost(next)) throw new Failure("媒体线路跳转无效");
        Request.Builder target=delivery?new Request.Builder().url(next)
                .header("Referer","https://www.bilibili.com/"):request(next.toString());
        target.header("Accept-Encoding","identity");
        String range=from.header("Range");
        if(range!=null) target.header("Range",range);
        return target.build();
    }

    Call start(Request request, int timeoutSeconds) throws IOException {
        boolean communityHost = request.url().host().equals("bsb.prts.cc");
        OkHttpClient base = client(communityHost && android.os.Build.VERSION.SDK_INT <= 25);
        if(request.method().equals("GET") && mediaHost(request.url())) {
            base=base.newBuilder().addInterceptor(chain->{
                Request current=chain.request();
                for(int hops=0;;hops++) {
                    Response response=chain.proceed(current);
                    if(!response.isRedirect()) return response;
                    try {
                        if(hops>=3) throw new Failure("媒体线路跳转次数过多");
                        current=mediaRedirect(current,response.header("Location"));
                    } finally { response.close(); }
                }
            }).build();
        }
        if (!request.method().equals("GET")) {
            // POST cannot safely be sent twice, even on a 503 with Retry-After: 0.
            AtomicBoolean sent = new AtomicBoolean();
            base = base.newBuilder().retryOnConnectionFailure(false).addNetworkInterceptor(chain -> {
                if (!sent.compareAndSet(false, true)) throw new IOException("Write already sent");
                return chain.proceed(chain.request());
            }).build();
        }
        return register(base.newCall(request), timeoutSeconds);
    }

    Call register(Call call, int timeoutSeconds) throws IOException {
        if (timeoutSeconds > 0) call.timeout().timeout(timeoutSeconds, TimeUnit.SECONDS);
        synchronized (this) {
            if (cancelled) throw new InterruptedIOException();
            calls.add(call);
        }
        return call;
    }

    synchronized void finished(Call c) { calls.remove(c); }

    static Failure httpFailure(int status) {
        if (status == 412 || status == 429)
            return new Failure("请求受限（HTTP " + status + "），请稍后再试");
        if (status == 403) return new Failure("服务器拒绝请求（HTTP 403），请重新加载");
        return new Failure("服务器返回 HTTP " + status + "，请重试");
    }

    interface Parser<T> { T parse(InputStream stream) throws IOException; }

    private <T> T read(String url, int limit, int timeoutSeconds, boolean allowMissing,
                       Parser<T> parser) throws IOException {
        Call call = start(request(url).build(), timeoutSeconds);
        try (Response response = call.execute()) {
            if (allowMissing && response.code() == 404) return null;
            if (!response.isSuccessful()) throw httpFailure(response.code());
            if (response.body() == null) throw new Failure("服务器未返回内容");
            if (response.body().contentLength() > limit) throw new Failure("数据量过大，已停止加载");
            return parser.parse(response.body().byteStream());
        } finally {
            finished(call);
        }
    }

    byte[] read(String url, int limit, int timeoutSeconds, boolean allowMissing) throws IOException {
        return read(url, limit, timeoutSeconds, allowMissing, in -> bounded(in, limit));
    }

    static byte[] bounded(InputStream in, int limit) throws IOException {
        byte[] buffer = new byte[8192];
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        for (int n; (n = in.read(buffer)) >= 0;) {
            if (n > limit - out.size()) throw new Failure("数据量过大，已停止加载");
            out.write(buffer, 0, n);
        }
        return out.toByteArray();
    }

    byte[] getPublic(String url, int limit, boolean allowMissing) throws IOException {
        return getPublic(url, url, limit, allowMissing, in -> bounded(in, limit));
    }

    <T> T getPublic(String url, String fallback, int limit, boolean allowMissing, Parser<T> parser)
            throws IOException {
        try {
            return read(url, limit, 8, allowMissing, parser);
        } catch (SocketException | InterruptedIOException | EOFException transientError) {
            if (!retryPublic || cancelled || Thread.currentThread().isInterrupted()) throw transientError;
            return read(fallback, limit, 10, allowMissing, parser);
        }
    }

    // Early Dalvik devices can spend most of a five-second call budget
    // handshaking, even when the response body is already arriving.
    private static final int[] OLD_FEED_SECONDS = {8, 12};
    private static final int[] FEED_SECONDS = {5, 5, 10};

    static int feedTimeout(int api, int attempt) {
        int[] limits = api < 19 ? OLD_FEED_SECONDS : FEED_SECONDS;
        return attempt >= 0 && attempt < limits.length ? limits[attempt] : 0;
    }

    String api(String path) throws IOException {
        String url = API + path;
        int limit = 2 * 1024 * 1024;
        if (!path.startsWith("web-interface/popular?") &&
                !path.startsWith("web-interface/ranking/v2?")) {
            return new String(getPublic(url, limit, false), "UTF-8");
        }
        // A cold connection can stop after TLS or halfway through a small
        // public feed. Keep fast retries bounded and allow a slower final
        // connection. Never retry HTTP, API or certificate errors here.
        int sdk = android.os.Build.VERSION.SDK_INT;
        for (int attempt = 0; ; attempt++) {
            try {
                return new String(read(url, limit, feedTimeout(sdk, attempt), false), "UTF-8");
            } catch (SocketException | InterruptedIOException | EOFException error) {
                if (!retryPublic || feedTimeout(sdk, attempt + 1) == 0 || cancelled ||
                        Thread.currentThread().isInterrupted()) throw error;
            }
        }
    }
}
