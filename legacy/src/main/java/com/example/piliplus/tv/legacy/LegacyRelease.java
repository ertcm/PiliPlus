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

    private static int number(JSONObject json,String key) throws JSONException,IOException {
        Object value=json.get(key);
        if(!(value instanceof Integer || value instanceof Long)) throw new IOException("Expected integer");
        long n=((Number)value).longValue();
        if(n<=0 || n>Integer.MAX_VALUE) throw new IOException("Out of range");
        return (int)n;
    }

    // Old feeds describe one universal Legacy APK. Optional older compatible
    // releases stay in the same product and keep their own hash and filename.
    static JSONObject compatible(JSONObject root,int sdk,String[] abis) throws JSONException,IOException {
        if(!PACKAGE.equals(root.getString("package"))) throw new IOException("Wrong product");
        JSONArray others=root.optJSONArray("variants");
        JSONObject best=null;
        int code=0;
        for(int i=-1;i<(others==null?0:others.length());i++) {
            JSONObject item=i<0?root:others.getJSONObject(i);
            if(!PACKAGE.equals(item.optString("package"))) continue;
            if(item.has("minSdk") && number(item,"minSdk")>sdk) continue;
            if(item.has("abis")) {
                JSONArray allowed=item.getJSONArray("abis");
                boolean match=false;
                for(int j=0;j<allowed.length();j++)
                    for(String abi:abis)
                        if(abi!=null && !abi.isEmpty() && abi.equals(allowed.getString(j))) match=true;
                if(!match) continue;
            }
            LegacyRelease checked=new LegacyRelease(item,0);
            if(checked.code>code) { best=item; code=checked.code; }
        }
        if(best==null) throw new Transport.Failure("没有适合当前系统或处理器的兼容版更新");
        return best;
    }

    LegacyRelease(JSONObject json, int index) throws JSONException, IOException {
        name = json.getString("versionName");
        code = number(json,"versionCode");
        hash = json.getString("sha256");
        size = number(json,"size");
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

    static boolean needsIsrg(HttpUrl u,int mirror,int sdk) {
        return sdk<=25 && mirror==1 && allowed(u,mirror);
    }

    static boolean allowed(HttpUrl u, int mirror) {
        if(mirror!=0 && mirror!=1) return false;
        return u != null && u.isHttps() && u.port() == 443 && u.username().isEmpty() &&
                u.password().isEmpty() && (mirror == 0 ?
                Arrays.asList("gitee.com", "foruda.gitee.com").contains(u.host()) :
                Arrays.asList("github.com", "raw.githubusercontent.com",
                        "release-assets.githubusercontent.com", "objects.githubusercontent.com").contains(u.host()));
    }

    // Gitee redirects public repository files to its raw CDN. Limit that
    // exception to our exact manifest path, never to an APK download.
    static boolean allowedRequest(HttpUrl u,int mirror,long offset) {
        if(allowed(u,mirror)) return true;
        return offset==-1 && mirror==0 && u!=null && u.isHttps() && u.port()==443 &&
                u.username().isEmpty() && u.password().isEmpty() &&
                "raw.giteeusercontent.com".equals(u.host()) &&
                HttpUrl.get(FEEDS[0]).encodedPath().equals(u.encodedPath());
    }

    interface Reader { void read(Response r) throws IOException; }

    static void get(Transport net, int mirror, String raw, long offset, Reader reader) throws IOException {
        HttpUrl url = HttpUrl.parse(raw);
        boolean useSystem=false;
        for (int n = 0; n < 5 && allowedRequest(url,mirror,offset); n++) {
            Request.Builder req = new Request.Builder().url(url).header("Accept-Encoding","identity");
            if (offset > 0) req.header("Range","bytes=" + offset + "-");
            boolean bundled=!useSystem && needsIsrg(url,mirror,android.os.Build.VERSION.SDK_INT);
            Call call = net.register(Transport.client(bundled).newCall(req.build()), offset < 0 ? 9 : 180);
            try (Response r = call.execute()) {
                if (r.isRedirect()) {
                    String next = r.header("Location");
                    url = next == null ? null : url.resolve(next);
                    useSystem=false;
                    continue;
                }
                if (offset > 0 && r.code() == 416) throw new RangeRejected();
                if (!r.isSuccessful()) throw Transport.httpFailure(r.code());
                reader.read(r);
                return;
            } catch(javax.net.ssl.SSLHandshakeException e) {
                // A GitHub endpoint can move to a different public CA. Retry the GET
                // with the system trust store only if certificate validation failed.
                if(!bundled || !(e.getCause() instanceof java.security.cert.CertificateException)) throw e;
                useSystem=true;
                n--;
            } finally { net.finished(call); }
        }
        throw new IOException("Unexpected redirect");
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
        return download(net,dir,progress,0);
    }

    File download(Transport net, File dir, Progress progress,int channel) throws IOException {
        return download(dir,progress,net::closed,
                (mirror,offset,reader) -> get(net,mirror,url(mirror),offset,reader),channel);
    }

    interface Stopped { boolean closed(); }

    File download(File dir, Progress progress, Stopped net, Fetch fetch) throws IOException {
        return download(dir,progress,net,fetch,0);
    }

    File download(File dir, Progress progress, Stopped net, Fetch fetch,int channel) throws IOException {
        if(channel<0 || channel>2) throw new IOException("Unknown channel");
        File path = new File(dir, hash + ".part");
        if (matches(path)) return path;
        boolean fullRequest = false;
        for (int i = 0; i < 2 && !net.closed(); i++) {
            if (path.length() >= size && !path.delete()) throw new IOException("Cannot reset");
            long offset = fullRequest ? 0 : path.length();
            fullRequest = false;
            int mirror = channel==0 ? (source+i)%2 : channel-1;
            try {
                fetch.get(mirror, offset, r -> {
                    boolean resume = append(r.code(), r.header("Content-Range"), offset, size);
                    long count = resume ? offset : 0;
                    if(r.body()==null) throw new IOException("Missing APK");
                    long length=r.body().contentLength();
                    String type=r.header("Content-Type","");
                    if((length>=0 && length!=size-count) || type.toLowerCase(java.util.Locale.ROOT).startsWith("text/"))
                        throw new IOException("Invalid APK response");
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
                if(offset>0 && path.length()==size) {
                    // A corrupt prefix must not poison both mirrors.
                    fullRequest=true;
                    i--;
                }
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
