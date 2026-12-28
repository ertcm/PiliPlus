package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;
import okhttp3.Call;
import okhttp3.HttpUrl;
import okhttp3.Request;
import okhttp3.Response;

final class StreamRoutes {
    static final String[] OPTIONS = {"默认顺序","备用线路 1 优先","备用线路 2 优先"};
    static final int SAMPLE = 64*1024;

    static Catalog.Stream prefer(Catalog.Stream stream, int index) {
        if (index <= 0 || index >= stream.urls.size()) return stream;
        List<HttpUrl> urls = new ArrayList<>(stream.urls);
        urls.add(0,urls.remove(index));
        return new Catalog.Stream(urls,stream.quality,stream.bytes,stream.length,stream.partMs,stream.dash,stream.level);
    }

    static boolean shortened(int cardSeconds, Catalog.Stream stream, int decodedMs) {
        if (stream == null) return shortened(cardSeconds,0,decodedMs);
        if (stream.partMs <= 0) return shortened(cardSeconds,stream.length,decodedMs);
        int actual = decodedMs > 0 ? decodedMs : stream.length;
        return actual > 0 && stream.partMs - (long)actual > 15000;
    }

    static boolean shortened(int expectedSeconds,int apiMs,int decodedMs) {
        if (decodedMs <= 0) return false;
        if (apiMs > 0 && apiMs - (long)decodedMs > 15000) return true;
        // Cards can show the aggregate of multiple parts. Only infer the
        // known 1000-second boundary from the card when the API agrees.
        return expectedSeconds > 1015 && Math.abs(decodedMs-1000000) < 2000 &&
                (apiMs <= 0 || Math.abs(apiMs-1000000) < 2000);
    }

    static int sample(InputStream input,long length) throws IOException {
        int wanted = (int)Math.min(SAMPLE,length);
        if (wanted <= 0) throw new IOException("Empty media");
        byte[] buffer = new byte[8192];
        int count = 0;
        while (count < wanted) {
            int n = input.read(buffer,0,Math.min(buffer.length,wanted-count));
            if (n <= 0) throw new IOException("Short media");
            count += n;
        }
        return count;
    }

    static String probe(Transport net,Catalog.Stream stream,int index) {
        long start = System.nanoTime();
        Call call = null;
        try {
            Request request = Transport.request(stream.urls.get(index).toString())
                    .header("Accept-Encoding","identity").header("Range","bytes=0-"+(SAMPLE-1)).build();
            call = net.start(request,12);
            try (Response response = call.execute()) {
                long size = MediaBridge.sizeOf(response,0);
                if (stream.bytes > 0 && size != stream.bytes) return "文件长度不符";
                int count = sample(response.body().byteStream(),size);
                long ms = Math.max(1,(System.nanoTime()-start)/1000000);
                return ms+" ms  ·  "+(count*1000L/1024/ms)+" KB/s";
            }
        } catch (IOException error) {
            return LocalLog.category(error);
        } finally {
            if (call != null) net.finished(call);
        }
    }
}
