package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;

import okhttp3.HttpUrl;
import okhttp3.MediaType;
import okhttp3.Request;
import okhttp3.RequestBody;
import okhttp3.Response;

/** Explicit community writes only. No Bilibili account, redirects or replay. */
final class Community {
    private static final String API = SponsorBlock.SERVER + "/api/";
    private static final MediaType JSON = MediaType.parse("application/json; charset=utf-8");
    private static final String UNCERTAIN = "操作未确认，请先刷新片段核对，避免重复提交";
    final Transport net = new Transport();

    static boolean validUser(String user) {
        return user != null && user.matches("[a-zA-Z0-9]{30,128}");
    }

    static boolean canVote(String id) {
        // Derived local identifiers contain slashes and are never sent as UUIDs.
        return id != null && id.matches("[A-Za-z0-9_-]{1,128}");
    }

    static Request vote(String uuid, int type, String user) throws IOException {
        if (!validUser(user) || !canVote(uuid) || (type != 0 && type != 1))
            throw new IllegalArgumentException();
        HttpUrl url = HttpUrl.get(API + "voteOnSponsorTime").newBuilder()
                .addQueryParameter("UUID", uuid).addQueryParameter("type", String.valueOf(type))
                .addQueryParameter("userID", user).build();
        return Transport.request(url.toString()).post(RequestBody.create(null, new byte[0])).build();
    }

    static Request submit(JSONObject data) throws IOException {
        return Transport.request(API + "skipSegments").post(RequestBody.create(JSON, data.toString())).build();
    }

    static boolean acknowledged(String raw) {
        try {
            JSONArray list = new JSONArray(raw);
            if (list.length() != 1) return false;
            Object row = list.opt(0);
            Object id = row instanceof JSONObject ? ((JSONObject) row).opt("UUID") : row;
            return id instanceof String && canVote((String) id);
        } catch (JSONException ignored) {
            return false;
        }
    }

    static String error(int code) {
        switch (code) {
            case 400: return "提交参数有误，请核对后重试";
            case 403: return "社区审核未通过";
            case 405: return "已投票或服务器不支持该操作";
            case 409: return "内容重复，请刷新片段核对";
            case 429: return "提交过快，请稍后再试";
            default: return UNCERTAIN;
        }
    }

    String send(Request request) {
        boolean submission = request.url().encodedPath().equals("/api/skipSegments");
        if (!"POST".equals(request.method()) || !request.url().host().equals("bsb.prts.cc") ||
                !request.url().isHttps() || request.url().port() != 443 ||
                (!submission && !request.url().encodedPath().equals("/api/voteOnSponsorTime")))
            return "不支持的空降助手操作";
        okhttp3.Call call = null;
        try {
            call = net.start(request, 12);
            try (Response response = call.execute()) {
                if (response.code() != 200) return error(response.code());
                if (!submission) return null;
                if (response.body() != null && acknowledged(new String(
                        Transport.bounded(response.body().byteStream(), 65536), "UTF-8"))) return null;
            }
        } catch (IOException ignored) {
            // A timeout can occur after the server committed the operation.
        } finally {
            if (call != null) net.finished(call);
        }
        return UNCERTAIN;
    }
}
