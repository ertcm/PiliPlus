package com.example.piliplus.tv.legacy;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import okhttp3.Call;
import okhttp3.Request;
import okhttp3.Response;

/**
 * ICS MediaPlayer can't use our TLS sockets. Give it one unguessable,
 * loopback-only read-only resource for the lifetime of this player. Never
 * accept a destination URL or pass through headers from a local connection.
 */
final class MediaBridge implements Closeable {
    private static final Pattern RANGE = Pattern.compile("bytes=(\\d+)-(\\d*)");
    private static final Pattern RESPONSE = Pattern.compile("bytes (\\d+)-(\\d+)/(\\d+)");
    private final ServerSocket server;
    private final String path = "/" + UUID.randomUUID() + ".mp4";
    private final Set<Socket> active = new HashSet<>();
    private final ExecutorService workers = Executors.newFixedThreadPool(2);
    private final Catalog.Stream stream;
    private final MediaReader joined;
    private final DashMux.Source virtual;
    private final Transport net = new Transport();
    private volatile int mirror;
    int currentRoute() { return mirror; }
    private volatile boolean closed;
    volatile String failure;

    MediaBridge(Catalog.Stream stream) throws IOException {
        this(stream,stream.dash==null ? null : new MediaReader(stream,1),null);
    }

    MediaBridge(Catalog.Stream stream,MediaReader joined,DashMux.Source local) throws IOException {
        this.stream=stream;
        this.joined=joined;
        virtual=joined==null ? local : joined::read;
        server = new ServerSocket(0, 3, InetAddress.getByName("127.0.0.1"));
        new Thread(this::accept, "legacy-mp4").start();
    }

    String address() { return "http://127.0.0.1:" + server.getLocalPort() + path; }

    private void accept() {
        while (!closed) {
            try {
                final Socket socket = server.accept();
                synchronized (active) {
                    if (closed || active.size() >= 2) {
                        quiet(socket);
                        continue;
                    }
                    active.add(socket);
                    workers.execute(() -> {
                        try { serve(socket); }
                        catch (OutOfMemoryError low) { failure = Transport.explain(low); }
                        catch (IOException ignored) { /* Native player closed a read on seek or exit. */ }
                        finally {
                            quiet(socket);
                            synchronized (active) { active.remove(socket); }
                        }
                    });
                }
            } catch (IOException e) {
                if (!closed) failure = "本地播放连接中断，请重试";
                return;
            }
        }
    }

    // java.net.Socket did not implement Closeable on ICS.
    private static void quiet(Socket c) {
        try { c.close(); } catch (IOException ignored) {}
    }

    @Override public void close() {
        synchronized (active) {
            if (closed) return;
            closed = true;
        }
        if(joined!=null) joined.close();
        net.cancel();
        Transport.cleanup(() -> {
            try { server.close(); } catch (IOException ignored) {}
            synchronized (active) {
                for (Socket s : active) quiet(s);
            }
            workers.shutdownNow();
        });
    }

    static final class Read {
        final boolean head, partial;
        final long start, end;
        Read(boolean head, boolean partial, long start, long end) {
            this.head = head;
            this.partial = partial;
            this.start = start;
            this.end = end;
        }
    }

    static Read parse(InputStream in, String path) throws IOException {
        ByteArrayOutputStream head = new ByteArrayOutputStream();
        for (int n = 0, last = 0; n < 8192; n++) {
            int b = in.read();
            if (b < 0 || b > 127 || b == 0) return null;
            head.write(b);
            last = (last << 8) | b;
            if (last != 0x0d0a0d0a) continue;
            String[] lines = head.toString("US-ASCII").split("\r\n");
            if (lines.length == 0) return null;
            String[] request = lines[0].split(" ");
            if (request.length != 3 || !path.equals(request[1]) ||
                    !("GET".equals(request[0]) || "HEAD".equals(request[0])) ||
                    !("HTTP/1.1".equals(request[2]) || "HTTP/1.0".equals(request[2]))) return null;
            long start = 0, end = -1;
            boolean range = false;
            for (int i = 1; i < lines.length; i++) {
                if (!lines[i].regionMatches(true, 0, "Range:", 0, 6)) continue;
                Matcher m = RANGE.matcher(lines[i].substring(6).trim().toLowerCase(Locale.US));
                if (range || !m.matches()) return null;
                try {
                    start = Long.parseLong(m.group(1));
                    if (m.group(2).length() > 0) {
                        end = Long.parseLong(m.group(2));
                        if (end < start) return null;
                    }
                } catch (NumberFormatException e) { return null; }
                range = true;
            }
            return new Read("HEAD".equals(request[0]), range, start, end);
        }
        return null;
    }

    private static void reply(OutputStream out, String status, String fields) throws IOException {
        out.write(("HTTP/1.1 " + status + "\r\nConnection: close\r\n" +
                "Accept-Ranges: bytes\r\n" + fields + "\r\n").getBytes("US-ASCII"));
        out.flush();
    }

    private void serve(Socket socket) throws IOException {
        socket.setSoTimeout(3500);
        Read read = parse(new BufferedInputStream(socket.getInputStream()), path);
        OutputStream out = socket.getOutputStream();
        if (read == null) {
            reply(out, "404 Not Found", "Content-Length: 0\r\n");
            return;
        }
        if (stream.bytes > 0 && read.start >= stream.bytes) {
            reply(out, "416 Range Not Satisfiable", "Content-Length: 0\r\nContent-Range: bytes */" + stream.bytes + "\r\n");
            return;
        }
        if(virtual!=null) {
            serveJoined(read,out,stream.bytes,(p,b,o,n)->{
                try {
                    int count=virtual.read(p,b,o,n);
                    if(joined!=null) mirror=joined.currentRoute();
                    failure=null;
                    return count;
                } catch(IOException ex) {
                    failure=Transport.explain(ex);
                    throw ex;
                }
            });
            return;
        }
        boolean sent = false;
        long cursor = read.start, end = read.end, total = -1;
        int initial = mirror;
        for (int attempt = 0; attempt < Math.max(2, stream.urls.size()) && !closed; attempt++) {
            int index = (initial + attempt) % stream.urls.size();
            Request.Builder request = Transport.request(stream.urls.get(index).toString())
                    .header("Accept-Encoding", "identity");
            if (read.partial || cursor > 0 || read.head) {
                request.header("Range", "bytes=" + cursor + "-" +
                        (read.head ? Long.toString(cursor) : (end < 0 ? "" : Long.toString(end))));
            }
            Call call = net.start(request.build(), 0);
            boolean writing = false;
            try (Response response = call.execute()) {
                long size = sizeOf(response, cursor);
                if (total > 0 && total != size) throw new IOException("Inconsistent mirror");
                total = size;
                if (end < 0 || end >= total) end = total - 1;
                if (end < cursor) throw new IOException("Short media");
                mirror = index;
                failure = null;
                if (!sent) {
                    writing = true;
                    reply(out, read.partial ? "206 Partial Content" : "200 OK",
                            "Content-Type: video/mp4\r\nContent-Length: " + (end - cursor + 1) + "\r\n" +
                            (read.partial ? "Content-Range: bytes " + cursor + "-" + end + "/" + total + "\r\n" : ""));
                    sent = true;
                    if (read.head) return;
                    writing = false;
                }
                InputStream in = response.body().byteStream();
                byte[] block = new byte[32768];
                while (cursor <= end && !closed) {
                    int count = in.read(block, 0, (int) Math.min(block.length, end - cursor + 1));
                    if (count < 0) throw new IOException("Truncated media");
                    writing = true;
                    out.write(block, 0, count);
                    cursor += count;
                    writing = false;
                }
                return;
            } catch (IOException ex) {
                if (writing || closed) return;
                failure = Transport.explain(ex);
            } finally {
                net.finished(call);
            }
        }
        if (!sent && !closed) reply(out, "502 Bad Gateway", "Content-Length: 0\r\n");
    }

    static void serveJoined(Read read,OutputStream out,long total,DashMux.Source source) throws IOException {
        long end=read.end<0 ? total-1 : Math.min(read.end,total-1);
        long cursor=read.start;
        reply(out,read.partial?"206 Partial Content":"200 OK",
                "Content-Type: video/mp4\r\nContent-Length: "+(end-cursor+1)+"\r\n"+
                (read.partial?"Content-Range: bytes "+cursor+"-"+end+"/"+total+"\r\n":""));
        if(read.head) return;
        byte[] block=new byte[32768];
        while(cursor<=end) {
            int wanted=(int)Math.min(block.length,end-cursor+1);
            int n=source.read(cursor,block,0,wanted);
            if(n<=0 || n>wanted) throw new IOException("Incomplete DASH media");
            out.write(block,0,n);
            cursor+=n;
        }
    }

    static long sizeOf(Response response, long offset) throws IOException {
        if(response.code()==403) throw new Transport.Failure("媒体线路拒绝读取（HTTP 403），请检查观看权限或重新获取线路");
        if (response.body() == null || !response.isSuccessful()) throw Transport.httpFailure(response.code());
        String mime = response.header("Content-Type", "").toLowerCase(Locale.US);
        if (mime.startsWith("text/") || mime.contains("json")) throw new IOException("Invalid media");
        if (response.code() == 200 && offset == 0 && response.body().contentLength() > 0)
            return response.body().contentLength();
        Matcher m = RESPONSE.matcher(response.header("Content-Range", ""));
        if (response.code() == 206 && m.matches()) {
            try {
                long size = Long.parseLong(m.group(3));
                long end = Long.parseLong(m.group(2));
                long length = response.body().contentLength();
                if (Long.parseLong(m.group(1)) == offset && end >= offset && end < size &&
                        (length == -1 || end - offset + 1 == length)) return size;
            } catch (NumberFormatException ignored) {}
        }
        throw new IOException("Invalid media range");
    }
}
