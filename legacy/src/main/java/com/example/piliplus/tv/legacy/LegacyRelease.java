package com.example.piliplus.tv.legacy;

import java.io.*;
import java.security.MessageDigest;
import java.util.Arrays;
import org.json.*;
import okhttp3.*;

final class LegacyRelease {
    static final String PACKAGE = "com.example.piliplus.tv.legacy";
    static final String[] FEEDS = {
        "https://gitee.com/ertcm/PiliPlus-TV/raw/android-tv/tv-legacy-gitee.json",
        "https://raw.githubusercontent.com/ertcm/PiliPlus/android-tv/tv-legacy.json"
    };
    final String name, hash, notes, file;
    final int code, size, source;

    LegacyRelease(JSONObject json, int index) throws JSONException, IOException {
        name = json.getString("versionName");
        code = json.getInt("versionCode");
        hash = json.getString("sha256");
        size = json.getInt("size");
        source = index;
        notes = json.optString("notes", "");
        file = "PiliPlus-TV-" + name + "-Legacy.apk";
        if (!PACKAGE.equals(json.getString("package")) || !hash.matches("[0-9a-f]{64}") ||
                size < 1024 || size > 128 * 1024 * 1024 ||
                !name.matches("[1-9][0-9]?\\.(0|[1-9][0-9]?)\\.(0|[1-9][0-9]{0,4})"))
            throw new IOException("Invalid legacy release");
        String[] parts = name.split("\\.");
        if (code != Integer.parseInt(parts[0])*10000000 + Integer.parseInt(parts[1])*100000 +
                Integer.parseInt(parts[2])) throw new IOException("Version mismatch");
    }

    String url(int mirror) {
        return (mirror == 0 ? "https://gitee.com/ertcm/PiliPlus-TV" :
                "https://github.com/ertcm/PiliPlus") + "/releases/download/tv-v" + name + "/" + file;
    }

    static boolean allowed(HttpUrl u, int mirror) {
        return u != null && u.isHttps() && u.port() == 443 && u.username().isEmpty() &&
                u.password().isEmpty() && (mirror == 0 ?
                Arrays.asList("gitee.com", "foruda.gitee.com").contains(u.host()) :
                Arrays.asList("github.com", "raw.githubusercontent.com",
                        "release-assets.githubusercontent.com", "objects.githubusercontent.com").contains(u.host()));
    }

    interface Reader { void read(Response r) throws IOException; }

    static void get(Transport net, int mirror, String raw, long offset, Reader reader) throws IOException {
        HttpUrl url = HttpUrl.parse(raw);
        for (int n = 0; n < 5 && allowed(url, mirror); n++) {
            Request.Builder req = new Request.Builder().url(url).header("Accept-Encoding","identity");
            if (offset > 0) req.header("Range","bytes=" + offset + "-");
            Call call = net.register(Transport.client(false).newCall(req.build()), offset < 0 ? 9 : 180);
            try (Response r = call.execute()) {
                if (r.isRedirect()) {
                    String next = r.header("Location");
                    url = next == null ? null : url.resolve(next);
                    continue;
                }
                if (offset > 0 && r.code() == 416) throw new RangeRejected();
                if (!r.isSuccessful()) throw Transport.httpFailure(r.code());
                reader.read(r);
                return;
            } finally { net.finished(call); }
        }
        throw new IOException("Unexpected redirect");
    }

    static LegacyRelease latest(Transport net) throws IOException {
        LegacyRelease best = null;
        for (int i = 0; i < FEEDS.length && !net.closed(); i++) {
            try {
                byte[][] bytes = new byte[1][];
                get(net, i, FEEDS[i], -1, r -> bytes[0] = Transport.bounded(r.body().byteStream(), 32768));
                LegacyRelease item = new LegacyRelease(new JSONObject(new String(bytes[0],"UTF-8")), i);
                if (best == null || item.code > best.code) best = item;
            } catch (IOException | JSONException ignored) { }
        }
        if (best == null) throw new IOException("No compatible feed");
        return best;
    }

    interface Progress { void update(long bytes); }

    static final class RangeRejected extends IOException { }

    static boolean append(int status, String range, long offset, int size) throws IOException {
        if (status == 200) return false;
        if (status == 206 && ("bytes " + offset + "-" + (size-1) + "/" + size).equals(range)) return true;
        throw new RangeRejected();
    }

    boolean matches(File path) throws IOException {
        if (path.length() != size) return false;
        MessageDigest md;
        try { md = MessageDigest.getInstance("SHA-256"); }
        catch (java.security.NoSuchAlgorithmException e) { throw new IOException(e); }
        byte[] buffer = new byte[32768];
        try (InputStream in = new FileInputStream(path)) {
            for (int n; (n = in.read(buffer)) >= 0;) md.update(buffer,0,n);
        }
        return new java.math.BigInteger(1, md.digest()).equals(new java.math.BigInteger(hash,16));
    }

    interface Fetch { void get(int mirror, long offset, Reader reader) throws IOException; }

    File download(Transport net, File dir, Progress progress) throws IOException {
        return download(dir,progress,net::closed,
                (mirror,offset,reader) -> get(net,mirror,url(mirror),offset,reader));
    }

    interface Stopped { boolean closed(); }

    File download(File dir, Progress progress, Stopped net, Fetch fetch) throws IOException {
        File path = new File(dir, hash + ".part");
        if (matches(path)) return path;
        boolean fullRequest = false;
        for (int i = 0; i < 2 && !net.closed(); i++) {
            if (path.length() >= size && !path.delete()) throw new IOException("Cannot reset");
            long offset = fullRequest ? 0 : path.length();
            fullRequest = false;
            int mirror = (source+i)%2;
            try {
                fetch.get(mirror, offset, r -> {
                    boolean resume = append(r.code(), r.header("Content-Range"), offset, size);
                    long count = resume ? offset : 0;
                    try (OutputStream out = new FileOutputStream(path,resume)) {
                        InputStream in = r.body().byteStream();
                        byte[] buf = new byte[32768];
                        for (int n; (n = in.read(buf)) >= 0;) {
                            count += n;
                            if (net.closed() || count > size) throw new IOException("Stopped");
                            out.write(buf,0,n);
                            progress.update(count);
                        }
                    }
                });
                if (matches(path)) return path;
            } catch (IOException e) {
                if (net.closed()) throw e;
                if (offset > 0 && e instanceof RangeRejected) {
                    // A mirror may reject Range. Retry once without discarding the saved
                    // prefix until the server actually returns a usable full response.
                    fullRequest = true;
                    i--;
                    continue;
                }
                if (i == 1) throw e;
            }
        }
        throw new IOException("Incomplete download");
    }
}
