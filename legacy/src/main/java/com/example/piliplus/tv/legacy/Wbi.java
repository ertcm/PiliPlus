package com.example.piliplus.tv.legacy;

import org.json.JSONObject;

import java.io.IOException;
import java.net.URLEncoder;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Map;
import java.util.TreeMap;

/** The same public request format as lib/utils/wbi_sign.dart. */
final class Wbi {
    private static final int[] ORDER = {46,47,18,2,53,8,23,32,15,50,10,31,58,3,45,35,
            27,43,5,49,33,9,42,19,29,28,14,39,12,38,41,13};
    private static final char[] HEX = "0123456789abcdef".toCharArray();

    static String file(String url) {
        int slash = url.lastIndexOf('/'), dot = url.lastIndexOf('.');
        return dot > slash + 1 ? url.substring(slash + 1, dot) : "";
    }

    static String key(JSONObject images) throws IOException {
        if (images == null) throw new Transport.Failure("请求参数不可用，请重试");
        String both = file(images.optString("img_url")) + file(images.optString("sub_url"));
        if (both.length() < 64) throw new Transport.Failure("请求参数已过期，请重试");
        StringBuilder key = new StringBuilder();
        for (int i : ORDER) key.append(both.charAt(i));
        return key.toString();
    }

    private static String encode(String value) throws IOException {
        return URLEncoder.encode(value.replaceAll("[!'()*]", ""), "UTF-8")
                .replace("+", "%20").replace("%7E", "~");
    }

    static String query(Map<String, String> params, long time, String key) throws IOException {
        Map<String, String> sorted = new TreeMap<>(params);
        sorted.put("wts", String.valueOf(time));
        StringBuilder q = new StringBuilder();
        for (Map.Entry<String, String> p : sorted.entrySet()) {
            if (q.length() != 0) q.append('&');
            q.append(encode(p.getKey())).append('=').append(encode(p.getValue()));
        }
        try {
            byte[] bytes = MessageDigest.getInstance("MD5").digest((q.toString() + key).getBytes("UTF-8"));
            q.append("&w_rid=");
            for (byte b : bytes) q.append(HEX[(b & 255) >> 4]).append(HEX[b & 15]);
            return q.toString();
        } catch (NoSuchAlgorithmException impossible) {
            throw new IOException(impossible);
        }
    }
}
