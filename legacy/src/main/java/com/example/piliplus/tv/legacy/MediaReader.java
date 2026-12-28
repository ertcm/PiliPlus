package com.example.piliplus.tv.legacy;

import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.locks.ReentrantLock;

import okhttp3.Call;
import okhttp3.Request;
import okhttp3.Response;

/** One sequential HTTPS response per consumer, reopened at a byte offset on seek. */
final class MediaReader implements Closeable {
    private final Catalog.Stream stream;
    private final Transport net = new Transport();
    private final ReadWindow window;
    private MediaReader video,audio;
    private Response response;
    private Call call;
    private InputStream in;
    private java.io.RandomAccessFile local;
    private java.io.File localPath;

    MediaReader(Offline item) {
        this(new Catalog.Stream(java.util.Collections.emptyList(),item.quality,item.bytes),1);
        localPath=item.file;
    }
    private long cursor;
    private final boolean downloading;
    private String validator="";
    static MediaReader download(Catalog.Stream stream) { return new MediaReader(stream,1,true); }
    String validator() { return validator; }
    private volatile int index;
    int currentRoute() { return index; }
    private volatile long size;
    private final ReentrantLock io = new ReentrantLock();
    private final AtomicBoolean closing = new AtomicBoolean();
    volatile String failure;

    MediaReader(Catalog.Stream stream,int option) { this(stream,option,false); }

    private MediaReader(Catalog.Stream stream,int option,boolean downloading) {
        this.downloading=downloading;
        this.stream = stream;
        // MediaDataSource reads distant sample tables for each track. A
        // software demuxer only needs a small sequential working set.
        int kb = bufferKb(option,android.os.Build.VERSION.SDK_INT,Runtime.getRuntime().maxMemory());
        if(stream.dash!=null) {
            video=new MediaReader(new Catalog.Stream(stream.urls,stream.quality,stream.dash.video.bytes),1);
            audio=new MediaReader(stream.dash.audio,1);
        }
        window = downloading ? null : new ReadWindow(kb * 1024, this::readNetwork);
        size = stream.bytes > 0 ? stream.bytes : -1;
    }

    static int bufferKb(int option,int sdk,long heap) {
        int auto = budgetKb(sdk,heap);
        if (option < 1 || option > 4) return auto;
        int requested = new int[]{0,192,384,768,1024}[option];
        return Math.min(requested,heap < 48L*1024*1024 ? auto : 1024);
    }

    static int budgetKb(int sdk, long heap) {
        if (heap <= 24L * 1024 * 1024) return 192;
        return sdk >= 23 && heap >= 48L * 1024 * 1024 ? 1024 : 384;
    }

    long size() { return size; }

    static long downloadLength(Response response,long offset,String expected) throws IOException {
        if(offset>0 && (response.code()==416 || response.code()==200)) throw new Offline.Restart();
        long length;
        try { length=MediaBridge.sizeOf(response,offset); }
        catch(IOException ex) {
            if(offset>0 && response.code()==206) throw new Offline.Restart();
            throw ex;
        }
        if(offset>0 && (expected.isEmpty() || !expected.equals(Offline.strong(response.header("ETag","")))))
            throw new Offline.Restart();
        return length;
    }

    private void connect(long offset) throws IOException {
        Request.Builder request = Transport.request(stream.urls.get(index).toString())
                .header("Accept-Encoding", "identity");
        if (offset != 0) request.header("Range", "bytes=" + offset + "-");
        call = net.start(request.build(), 0);
        response = call.execute();
        if (BuildConfig.DEBUG) android.util.Log.d("LegacyPlayback",
                "range start=" + offset + " status=" + response.code() + " expected=" + size);
        long length = downloading ? downloadLength(response,offset,validator) : MediaBridge.sizeOf(response, offset);
        if (size > 0 && size != length) throw new IOException("Inconsistent media size");
        if(downloading && offset==0) validator=Offline.strong(response.header("ETag",""));
        size = length;
        cursor = offset;
        in = response.body().byteStream();
    }

    int read(long position, byte[] bytes, int offset, int count) throws IOException {
        io.lock();
        try {
            if (net.closed()) return -1;
            if(downloading) return readNetwork(position,bytes,offset,count);
            return window.read(position, bytes, offset, count);
        } finally {
            io.unlock();
            if (net.closed()) disconnectIfIdle();
        }
    }

    private int readNetwork(long position, byte[] bytes, int offset, int count) throws IOException {
        if (position < 0 || count < 0 || offset < 0 || count > bytes.length - offset)
            throw new IOException("Invalid media read");
        if (count == 0) return 0;
        if (size >= 0 && position >= size) return -1;
        if(video!=null) {
            int n=stream.dash.mux.read(video::read,audio::read,position,bytes,offset,count);
            index=video.currentRoute();
            return n;
        }
        if(localPath!=null) {
            if(local==null) local=new java.io.RandomAccessFile(localPath,"r");
            local.seek(position);
            return local.read(bytes,offset,count);
        }
        if (cursor != position) disconnect();
        int attempts = Math.max(2, stream.urls.size());
        for (int i = 0; i < attempts && !net.closed(); i++) {
            try {
                if (in == null) connect(position);
                int n = in.read(bytes, offset, (int) Math.min(count, size - position));
                if (n < 0) throw new IOException("Truncated response");
                cursor += n;
                failure = null;
                return n;
            } catch (IOException ex) {
                disconnect();
                if (net.closed()) return -1;
                if (BuildConfig.DEBUG) android.util.Log.d("LegacyPlayback",
                        "read " + position + " failed " + ex.getClass().getSimpleName());
                failure = Transport.explain(ex);
                if (i + 1 == attempts || ex instanceof Transport.Failure && stream.urls.size() == 1) throw ex;
                index = (index + 1) % stream.urls.size();
            }
        }
        return -1;
    }

    private void disconnect() {
        if(local!=null) {
            try { local.close(); } catch(IOException ignored) { }
            local=null;
        }
        if (call != null) {
            call.cancel();
            net.finished(call);
        }
        if (response != null) response.close();
        in = null;
        response = null;
        call = null;
    }

    @Override public void close() {
        if (!closing.compareAndSet(false, true)) return;
        // Closing on BACK must not wait for the device's DNS resolver.
        // A reader that already owns the lock does its own cleanup.
        net.cancel();
        if(video!=null) { video.close(); audio.close(); }
        Transport.cleanup(this::disconnectIfIdle);
    }

    private void disconnectIfIdle() {
        if (!io.tryLock()) return;
        try { disconnect(); }
        finally { io.unlock(); }
    }
}
