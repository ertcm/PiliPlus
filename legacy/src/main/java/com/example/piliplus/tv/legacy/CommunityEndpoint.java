package com.example.piliplus.tv.legacy;

import okhttp3.HttpUrl;
import okhttp3.Request;

/** Keep SponsorBlock requests separate from Bilibili cookies, including for a custom service. */
final class CommunityEndpoint {
    static final CommunityEndpoint DEFAULT=new CommunityEndpoint(SponsorBlock.SERVER);
    final String base;
    final String name;
    final String userKey;

    private CommunityEndpoint(String base) {
        this.base=base;
        name=base.substring("https://".length());
        userKey=base.equals(SponsorBlock.SERVER)?"communityUser":"communityUser."+base;
    }

    static CommunityEndpoint parse(String raw) {
        if(raw==null) return null;
        String text=raw.trim();
        if(text.length()>256 || !text.regionMatches(true,0,"https://",0,8)) return null;
        for(int i=0;i<text.length();i++) {
            char ch=text.charAt(i);
            if(ch<33 || ch>126 || ch=='\\' || ch=='?' || ch=='#' || ch=='@' || ch=='%') return null;
        }
        String rest=text.substring(8);
        int slash=rest.indexOf('/');
        String authority=slash<0?rest:rest.substring(0,slash);
        if(authority.isEmpty() || authority.endsWith(":")) return null;
        if(slash>=0) {
            String path=rest.substring(slash);
            if(path.contains("//") || !path.matches("[a-zA-Z0-9./_~-]+")) return null;
            for(String part:path.split("/")) if(part.equals(".") || part.equals("..")) return null;
        }
        HttpUrl parsed=HttpUrl.parse(text);
        if(parsed==null || parsed.host().startsWith(".") || parsed.host().contains("..") || !parsed.isHttps() || !parsed.username().isEmpty() || !parsed.password().isEmpty()) return null;
        String base=parsed.toString().replaceFirst("/+$","").replaceFirst("/api$","").replaceFirst("/+$","");
        if(base.endsWith("/api")) return null; // Never normalize twice after a restart.
        return base.equals(SponsorBlock.SERVER)?DEFAULT:new CommunityEndpoint(base);
    }

    HttpUrl api(String path) {
        if(!path.matches("skipSegments|voteOnSponsorTime|portVideo|userInfo|status/uptime")) throw new IllegalArgumentException();
        return HttpUrl.get(base+"/api/"+path);
    }

    boolean matches(HttpUrl url,String action) {
        return url.newBuilder().query(null).build().equals(api(action));
    }

    Request.Builder request(HttpUrl url) {
        if(!url.toString().startsWith(base+"/api/") || url.fragment()!=null) throw new IllegalArgumentException();
        return new Request.Builder().url(url).header("Origin","PiliPlus").header("X-Ext-Version",BuildConfig.VERSION_NAME);
    }

    Request segments(String bv,long cid) {
        if(!Video.validId(bv) || cid<0) throw new IllegalArgumentException();
        HttpUrl.Builder builder=api("skipSegments").newBuilder().addQueryParameter("videoID",bv);
        if(cid>0) builder.addQueryParameter("cid",String.valueOf(cid));
        return request(builder.build()).build();
    }
}
