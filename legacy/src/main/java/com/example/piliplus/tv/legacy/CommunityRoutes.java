package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.io.InterruptedIOException;
import java.net.*;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;
import okhttp3.*;

/** Compete only up to TLS. The first network interceptor owns the sole HTTP exchange. */
final class CommunityRoutes {
    static final class Result {
        final int code;
        final byte[] body;
        final String location;
        Result(Response response, byte[] bytes) {
            code=response.code();
            body=bytes;
            location=response.isRedirect()?response.header("Location"):null;
        }
    }

    static List<InetAddress> select(List<InetAddress> all, boolean six) throws UnknownHostException {
        List<InetAddress> result = new ArrayList<>();
        for (InetAddress ip : all)
            if ((ip instanceof Inet6Address) == six) result.add(ip);
        if (result.isEmpty()) throw new UnknownHostException();
        return result;
    }

    private static final Dns FOUR = name -> select(Dns.SYSTEM.lookup(name), false);
    private static final Dns SIX = name -> select(Dns.SYSTEM.lookup(name), true);

    static final class Gate {
        private final AtomicInteger owner = new AtomicInteger(-1);
        void claim() throws IOException { claim(false); }
        void claim(boolean six) throws IOException {
            if (!owner.compareAndSet(-1,six?1:0)) throw new IOException("Already sent");
        }
        // Fence off both late TLS callbacks before starting a fresh pair.
        boolean sealBeforeSend() { return owner.compareAndSet(-1,-2); }

        IOException failure(IOException four,IOException six) {
            int winner=owner.get();
            if(winner==0 && four!=null) return four;
            if(winner==1 && six!=null) return six;
            if(four instanceof javax.net.ssl.SSLException) return four;
            if(six instanceof javax.net.ssl.SSLException) return six;
            if(six!=null && (four==null || four instanceof UnknownHostException)) return six;
            return four!=null?four:new InterruptedIOException("Cancelled");
        }
    }

    static final class Trace extends EventListener {
        volatile String stage = "DNS";
        volatile long start = System.nanoTime(), tcp, tls, http;
        volatile String result;
        @Override public void connectStart(Call c, InetSocketAddress a, Proxy p) {
            tcp = System.nanoTime();
            stage = "TCP";
        }
        @Override public void secureConnectStart(Call c) {
            tls = System.nanoTime();
            stage = "TLS";
        }
        @Override public void connectionAcquired(Call c, Connection connection) {
            http = System.nanoTime();
            stage = "响应";
        }
        static String time(long a, long b) { return (b-a)/1000000 + "ms"; }
        String report() {
            long end = System.nanoTime();
            return (result == null ? stage + " 未完成" : result) + " · " + time(start, end)
                    + (tcp == 0 ? "" : "  DNS " + time(start, tcp))
                    + (tls == 0 ? "" : "  TCP " + time(tcp, tls))
                    + (tls == 0 || http == 0 ? "" : "  TLS " + time(tls, http));
        }
    }

    static boolean needsIsrg(String host,int sdk) {
        return sdk<=25 && (host.equals("bsb.prts.cc") || host.equals("bsb.liangyixiao.top") ||
                host.equals("mirror.yqu.moe"));
    }

    private static Call route(Transport net, Request request, boolean six, Trace trace,
                              Gate gate, Call[] pair, boolean probe) throws IOException {
        OkHttpClient.Builder builder = Transport.client(needsIsrg(request.url().host(),android.os.Build.VERSION.SDK_INT))
                .newBuilder().dns(Transport.routing.mode==2?Dns.SYSTEM:six ? SIX : FOUR).eventListener(trace)
                .connectTimeout(12, TimeUnit.SECONDS).readTimeout(25, TimeUnit.SECONDS)
                .addNetworkInterceptor(chain -> {
                    gate.claim(six);
                    if (pair != null) pair[six ? 0 : 1].cancel();
                    return chain.proceed(chain.request());
                });
        if (probe) builder.connectionPool(new ConnectionPool(0, 1, TimeUnit.SECONDS));
        return net.register(builder.build().newCall(request), 40);
    }

    static Result execute(Transport net, Request request, int limit) throws IOException {
        return execute(net,request,limit,CommunityRoutes::once);
    }

    interface Exchange {
        Result run(Transport net, Request request, int limit, Gate gate) throws IOException;
    }

    static Result execute(Transport net,Request request,int limit,Exchange exchange) throws IOException {
        Request original=request;
        boolean retried=false, redirected=false;
        while(!net.closed()) {
            Gate gate=new Gate();
            Result result;
            try {
                result=exchange.run(net,request,limit,gate);
            } catch(IOException failure) {
                boolean unsent=gate.sealBeforeSend();
                if(retried || !Transport.retryPublic || net.closed() || Thread.currentThread().isInterrupted()
                        || !(failure instanceof SocketException || failure instanceof SocketTimeoutException
                        || failure instanceof java.io.EOFException || failure instanceof UnknownHostException
                        || (redirected && handshakeClosed(failure)))
                        || (!unsent && !"GET".equals(request.method()))) throw failure;
                retried=true;
                if(redirected) request=alternate(original,request);
                continue;
            }
            if(redirected || result.location==null || !"GET".equals(request.method())) return result;
            request=mirror(request,result.location);
            redirected=true;
        }
        throw new InterruptedIOException("Cancelled");
    }

    // A peer closing the socket during TLS is distinct from a rejected certificate.
    // Only a validated public GET may move to the other HTTPS mirror.
    static boolean handshakeClosed(IOException error) {
        return error instanceof javax.net.ssl.SSLHandshakeException &&
                (error.getCause() instanceof java.io.EOFException || error.getCause() instanceof SocketException);
    }

    static Request alternate(Request original,Request failed) throws IOException {
        String host=failed.url().host().equals("bsb.liangyixiao.top")?"bsb.wufeng.site":"bsb.liangyixiao.top";
        return mirror(original,original.url().newBuilder().host(host).build().toString());
    }

    static Request mirror(Request request,String location) throws IOException {
        HttpUrl from=request.url();
        HttpUrl to=location==null?null:from.resolve(location);
        if(!"GET".equals(request.method()) || !from.host().equals("bsb.prts.cc")
                || !from.encodedPath().equals("/api/skipSegments") || to==null
                || !to.isHttps() || to.port()!=443 || !to.username().isEmpty() || !to.password().isEmpty()
                || !(to.host().equals("mirror.yqu.moe") || to.host().equals("bsb.liangyixiao.top")
                || to.host().equals("bsb.wufeng.site"))
                || !to.encodedPath().equals(from.encodedPath()) || from.encodedQuery()==null
                || !from.encodedQuery().equals(to.encodedQuery()) || to.fragment()!=null
                || !from.encodedQuery().matches("videoID=BV[a-zA-Z0-9]{10}(&cid=[0-9]+)?"))
            throw new Transport.Failure("空降助手返回未识别的镜像地址");
        return new Request.Builder().url(to).header("Origin","PiliPlus")
                .header("X-Ext-Version",BuildConfig.VERSION_NAME).build();
    }

    private static Result once(Transport net, Request request, int limit, Gate gate) throws IOException {
        if(Transport.routing.mode==2) {
            Call call=route(net,request,false,new Trace(),gate,null,false);
            try(Response r=call.execute()) {
                return new Result(r,r.code()==200?Transport.bounded(r.body().byteStream(),limit):new byte[0]);
            } finally { net.finished(call); }
        }
        Call[] calls = new Call[2];
        CountDownLatch done = new CountDownLatch(2);
        Result[] result = new Result[1];
        IOException[] errors = new IOException[2];
        try {
            for (int i = 0; i < 2; i++)
                calls[i] = route(net, request, i == 1, new Trace(), gate, calls, false);
            for (int i = 0; i < 2; i++) {
                final int index = i;
                calls[i].enqueue(new Callback() {
                    public void onFailure(Call call, IOException e) {
                        errors[index] = e;
                        done.countDown();
                    }
                    public void onResponse(Call call, Response response) {
                        try (Response r = response) {
                            byte[] body = r.code() == 200 ?
                                    Transport.bounded(r.body().byteStream(), limit) : new byte[0];
                            result[0] = new Result(r, body);
                        } catch (IOException e) {
                            errors[index] = e;
                        } finally {
                            done.countDown();
                            done.countDown();
                        }
                    }
                });
            }
            if (!done.await(41, TimeUnit.SECONDS)) throw new SocketTimeoutException();
            if (result[0] != null) return result[0];
            throw gate.failure(errors[0],errors[1]);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new InterruptedIOException();
        } finally {
            for (Call call : calls) if (call != null) {
                if (done.getCount() != 0) call.cancel();
                net.finished(call);
            }
        }
    }

    static byte[] fetch(Transport net, String url) throws IOException {
        Result result = execute(net, Transport.request(url).build(), 512 * 1024);
        if (result.code == 404) return null;
        if (result.code != 200) throw Transport.httpFailure(result.code);
        return result.body;
    }

    interface Probe {
        Result read(Transport net,Request request,boolean six,Trace trace,Gate gate) throws IOException;
    }

    private static Result probeOnce(Transport net,Request request,boolean six,Trace trace,Gate gate) throws IOException {
        Call call=route(net,request,six,trace,gate,null,true);
        try(Response response=call.execute()) {
            return new Result(response,new byte[0]);
        } finally { net.finished(call); }
    }

    static String probe(Transport net,boolean six) {
        return probe(net,six,CommunityRoutes::probeOnce);
    }

    static String probe(Transport net,boolean six,Probe probe) {
        StringBuilder report=new StringBuilder(Transport.routing.mode==2?"HTTP 代理 ":six?"IPv6 ":"IPv4 ");
        try {
            Request start=Transport.request(SponsorBlock.SERVER+"/api/skipSegments?videoID=BV1xx411c7mD").build();
            execute(net,start,0,(owner,request,limit,gate)->{
                Trace trace=new Trace();
                if(request!=start) report.append("\n→ ");
                else if(report.indexOf(start.url().host())>=0) report.append("\n重试 ");
                report.append(request.url().host()).append(' ');
                try {
                    Result result=probe.read(owner,request,six,trace,gate);
                    trace.result="HTTP "+result.code;
                    return result;
                } catch(IOException error) {
                    trace.result=trace.stage+(handshakeClosed(error)?" 握手时对端断开":
                            error instanceof javax.net.ssl.SSLPeerUnverifiedException?" 身份校验失败":
                            error instanceof InterruptedIOException?" 超时":
                            error instanceof UnknownHostException?" 无可用地址":" 失败");
                    throw error;
                } finally { report.append(trace.report()); }
            });
        } catch(IOException failure) {
            if(failure instanceof Transport.Failure || report.indexOf("bsb.prts.cc")<0)
                report.append(" ").append(Transport.explain(failure));
        }
        return report.toString();
    }
}
