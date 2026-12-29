package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.util.LruCache;
import android.widget.ImageView;

import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

final class Covers {
    private final ThreadPoolExecutor queue, local;
    private final Context app;
    private final LruCache<String, Bitmap> cache;
    private Transport requests = new Transport();
    private final int width;
    private final boolean disk;

    Covers(Context host, Preferences prefs) {
        this(host, prefs, false);
    }

    Covers(Context host, Preferences prefs, boolean featured) {
        app = host.getApplicationContext();
        disk = prefs.option("diskCache",2) == 2;
        int workers = featured || prefs.light() ? 1 : 2;
        width = (prefs.light() ? 240 : 384) * (featured ? 2 : 1);
        int kb = featured ? (prefs.light() ? 512 : 1536)
                : Math.max(512, Math.min(prefs.light() ? 2048 : 5120, prefs.memory * 64));
        queue = pool(workers);
        // Slow or unreachable CDNs must not queue local previews behind a
        // network timeout on a single-core device.
        local = pool(1);
        cache = new LruCache<String, Bitmap>(kb) {
            @Override protected int sizeOf(String key, Bitmap b) {
                return Math.max(1, b.getRowBytes() * b.getHeight() / 1024);
            }
        };
    }

    private static ThreadPoolExecutor pool(int workers) {
        ThreadPoolExecutor pool = new ThreadPoolExecutor(workers, workers, 12L, TimeUnit.SECONDS,
                new LinkedBlockingQueue<Runnable>(12), new ThreadPoolExecutor.DiscardOldestPolicy());
        pool.allowCoreThreadTimeOut(true);
        return pool;
    }

    void reset() {
        local.getQueue().clear();
        queue.getQueue().clear();
        requests.cancel();
        requests = new Transport();
    }

    void trim() { cache.evictAll(); }
    void close() { reset(); local.shutdownNow(); queue.shutdownNow(); trim(); }

    void show(ImageView view, String url, int type, int index) {
        if (url.equals(view.getTag()) && view.getDrawable() != null) return;
        view.setTag(url);
        Bitmap present = cache.get(url);
        // Some old ImageViews wrap a null bitmap in a non-null drawable.
        // On a cached-page rebind that would look like a finished request.
        if (present == null) view.setImageDrawable(null);
        else view.setImageBitmap(present);
        if (url.isEmpty() || present != null) return;
        final Transport fetch = requests;
        if (!disk || !PublicCoverCache.accepts(type, index)) {
            download(view, url, fetch, null);
            return;
        }
        local.execute(() -> {
            if (fetch.closed()) return;
            PublicCoverCache entry = null;
            try {
                entry = new PublicCoverCache(app.getCacheDir(), type, index);
                byte[] bytes = entry.read(url, width, System.currentTimeMillis());
                if (bytes != null && display(view, url, fetch, bytes)) return;
            } catch (OutOfMemoryError low) {
                trim();
                return;
            } catch (RuntimeException ignored) {
                // Cache directory or image decoder unavailable. Try the network.
            }
            download(view, url, fetch, entry);
        });
    }

    private void download(ImageView view, String url, Transport fetch, PublicCoverCache entry) {
        if (fetch.closed()) return;
        queue.execute(() -> {
            if (fetch.closed()) return;
            try {
                okhttp3.HttpUrl image = Transport.checked(url);
                if (!image.host().endsWith(".hdslb.com") && !image.host().endsWith(".biliimg.com")) return;
                // JPEG and RGB565 work on ICS where newer WebP/AVIF variants don't.
                String src = image.newBuilder().query(null).build().toString() +
                        "@" + width + "w_" + (width * 9 / 16) + "h_1c.jpg";
                byte[] bytes = fetch.read(src, 512 * 1024, 9, false);
                if (display(view, url, fetch, bytes) && entry != null && !fetch.closed())
                    entry.write(url, width, bytes);
            } catch (OutOfMemoryError low) {
                trim();
            } catch (Exception ignored) {
                // Titles and remote control remain usable even if the image CDN is down.
            }
        });
    }

    private boolean display(ImageView view, String url, Transport fetch, byte[] bytes) {
        if (fetch.closed()) return false;
        BitmapFactory.Options opts = new BitmapFactory.Options();
        opts.inJustDecodeBounds = true;
        BitmapFactory.decodeByteArray(bytes, 0, bytes.length, opts);
        if (opts.outWidth <= 0 || opts.outHeight <= 0 ||
                opts.outWidth > 8192 || opts.outHeight > 8192) return false;
        opts.inJustDecodeBounds = false;
        opts.inPreferredConfig = Bitmap.Config.RGB_565;
        opts.inSampleSize = 1;
        while (opts.outWidth / opts.inSampleSize > width * 2 ||
                opts.outHeight / opts.inSampleSize > width * 2) opts.inSampleSize *= 2;
        Bitmap result = BitmapFactory.decodeByteArray(bytes, 0, bytes.length, opts);
        if (result == null || fetch.closed()) return false;
        cache.put(url, result);
        view.post(() -> {
            if (!fetch.closed() && url.equals(view.getTag())) view.setImageBitmap(result);
        });
        return true;
    }
}
