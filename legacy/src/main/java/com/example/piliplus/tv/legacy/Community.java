package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;

import okhttp3.HttpUrl;
import okhttp3.MediaType;
import okhttp3.Request;
import okhttp3.RequestBody;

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
            case 301: case 302: case 303: case 307: case 308:
                return "服务器要求跳转，未向镜像转发用户 ID，请先刷新片段核对结果";
            case 400: return "提交参数有误，请核对后重试";
            case 403: return "社区审核未通过";
            case 405: return "已投票或服务器不支持该操作";
            case 409: return "内容重复，请刷新片段核对";
            case 429: return "提交过快，请稍后再试";
            default: return UNCERTAIN;
        }
    }

    static String youtube(String value) {
        String raw=value.trim();
        if(raw.matches("[a-zA-Z0-9_-]{11}")) return raw;
        HttpUrl url=HttpUrl.parse(raw.contains("://")?raw:"https://"+raw);
        if(url==null || !url.username().isEmpty() || !url.password().isEmpty()) return null;
        String host=url.host(), id=null;
        java.util.List<String> path=url.pathSegments();
        if(host.equals("youtu.be")) id=path.get(0);
        else if(host.equals("youtube.com") || host.equals("www.youtube.com") || host.equals("m.youtube.com")) {
            if(path.get(0).equals("watch") && url.queryParameterValues("v").size()==1) id=url.queryParameter("v");
            else if(path.size()==2 && path.get(0).matches("embed|shorts|live")) id=path.get(1);
        }
        return id!=null && id.matches("[a-zA-Z0-9_-]{11}")?id:null;
    }

    static String binding(int code,String body) throws Exception {
        if(code==404) return "";
        if(code==200) {
            Object value=new JSONObject(body).opt("ytbID");
            if(value instanceof String && value.toString().trim().matches("[a-zA-Z0-9_-]{11}"))
                return value.toString().trim();
        }
        throw new IOException();
    }

    String lookup(Video video) throws Exception {
        HttpUrl url=HttpUrl.get(API+"portVideo").newBuilder().addQueryParameter("videoID",video.bvid)
                .addQueryParameter("cid",String.valueOf(video.cid)).build();
        CommunityRoutes.Result r=CommunityRoutes.execute(net,Transport.request(url.toString()).build(),65536);
        return binding(r.code,new String(r.body,"UTF-8"));
    }

    static Request bind(String bv,long cid,int ms,String id,String user) throws Exception {
        if(!validUser(user) || !bv.matches("BV[A-Za-z0-9]{10}") || cid<=0 || ms<500 ||
                !id.matches("[a-zA-Z0-9_-]{11}")) throw new IllegalArgumentException();
        JSONObject data=new JSONObject().put("bvID",bv).put("cid",String.valueOf(cid)).put("ytbID",id)
                .put("userID",user).put("biliDuration",(ms+500L)/1000);
        return Transport.request(API+"portVideo").post(RequestBody.create(JSON,data.toString())).build();
    }

    static boolean bound(String raw) {
        try {
            Object id=new JSONObject(raw).opt("UUID");
            return id instanceof String && canVote((String)id);
        } catch(JSONException ignored) { return false; }
    }

    String send(Request request) {
        boolean binding=request.url().encodedPath().equals("/api/portVideo");
        boolean submission = request.url().encodedPath().equals("/api/skipSegments");
        if (!"POST".equals(request.method()) || !request.url().host().equals("bsb.prts.cc") ||
                !request.url().isHttps() || request.url().port() != 443 ||
                (!binding && !submission && !request.url().encodedPath().equals("/api/voteOnSponsorTime")))
            return "不支持的空降助手操作";
        try {
            CommunityRoutes.Result response = CommunityRoutes.execute(net, request, 65536);
            if (response.code != 200) return error(response.code);
            if (binding) return bound(new String(response.body,"UTF-8")) ? null : UNCERTAIN;
            if (!submission || acknowledged(new String(response.body, "UTF-8"))) return null;
        } catch (IOException ignored) {
            // A timeout can occur after the server committed the operation.
        }
        return UNCERTAIN;
    }
}
