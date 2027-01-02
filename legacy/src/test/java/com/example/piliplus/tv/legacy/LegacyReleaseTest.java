package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.Collections;
import okhttp3.HttpUrl;
import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;

public class LegacyReleaseTest {
    @Test public void legacyDeviceSelectionUsesOsNotCpu() throws Exception {
        JSONObject root=sample().put("minSdk",24);
        JSONObject old=sample().put("abis",new org.json.JSONArray().put("x86").put("armeabi-v7a"));
        root.put("variants",new org.json.JSONArray().put(old));
        assertSame(old,LegacyRelease.compatible(root,19,new String[]{"x86",""}));
        assertSame(old,LegacyRelease.compatible(root,19,new String[]{"armeabi-v7a"}));
        assertThrows(IOException.class,()->LegacyRelease.compatible(root,19,new String[]{"arm64-v8a"}));
        assertSame(root,LegacyRelease.compatible(root,24,new String[]{"x86_64"}));
    }

    @org.junit.Test public void manualChannelNeverSwitchesOnFailure() throws Exception {
        LegacyRelease release = new LegacyRelease(sample(),0);
        for(int channel:new int[]{1,2}) {
            java.util.ArrayList<Integer> routes=new java.util.ArrayList<>();
            java.io.File dir=java.nio.file.Files.createTempDirectory("tv-manual").toFile();
            try {
                assertThrows(IOException.class,()->release.download(dir,count->{},()->false,
                    (mirror,offset,reader)->{ routes.add(mirror); throw new IOException("offline"); },channel));
                assertEquals(java.util.Arrays.asList(channel-1,channel-1),routes);
            } finally { dir.delete(); }
        }
    }

    private JSONObject sample() throws org.json.JSONException {
        return new JSONObject().put("package",LegacyRelease.PACKAGE).put("versionName","2.4.2")
                .put("versionCode",20400002).put("size",4096)
                .put("sha256",String.join("",Collections.nCopies(64,"a")));
    }
    @Test public void onlyLegacyAssets() throws Exception {
        LegacyRelease release = new LegacyRelease(sample(),0);
        for (int i = 0; i < 2; i++) {
            assertTrue(release.url(i).endsWith("/tv-v2.4.2/PiliPlus-TV-2.4.2-Legacy.apk"));
            assertTrue(LegacyRelease.allowed(HttpUrl.get(release.url(i)),i));
            assertFalse(LegacyRelease.allowed(HttpUrl.get(release.url(i)),1-i));
        }
        assertThrows(IOException.class, () -> new LegacyRelease(sample().put("package","com.example.piliplus.tv"),0));
        assertThrows(IOException.class, () -> new LegacyRelease(sample().put("versionCode",20400003),0));
        assertThrows(IOException.class, () -> new LegacyRelease(sample().put("versionName","../../foo"),0));
        assertThrows(IOException.class, () -> new LegacyRelease(sample().put("size",-1),0));
        assertThrows(IOException.class, () -> new LegacyRelease(sample().put("sha256",""),0));
    }
    @Test public void rejectTruncatedAndModifiedApk() throws Exception {
        LegacyRelease release = new LegacyRelease(sample().put("sha256","ad7facb2586fc6e966c004d7d1d16b024f5805ff7cb47c7a85dabd8b48892ca7"),0);
        File file = File.createTempFile("legacy-test",".apk");
        try (RandomAccessFile data = new RandomAccessFile(file,"rw")) {
            data.setLength(4096);
            assertTrue(release.matches(file));
            data.write(1);
            assertFalse(release.matches(file));
            data.setLength(4095);
            assertFalse(release.matches(file));
        } finally { file.delete(); }
    }

    @Test public void legacyUpdateTrustIsLimitedToHttpsGithubHosts() {
        for(String host:new String[]{"github.com","raw.githubusercontent.com","objects.githubusercontent.com","release-assets.githubusercontent.com"}) {
            HttpUrl url=HttpUrl.get("https://"+host+"/file");
            assertTrue(LegacyRelease.needsIsrg(url,1,14));
            assertTrue(LegacyRelease.needsIsrg(url,1,25));
            assertFalse(LegacyRelease.needsIsrg(url,1,26));
            assertFalse(LegacyRelease.needsIsrg(url,0,19));
        }
        assertFalse(LegacyRelease.needsIsrg(HttpUrl.get("https://gitee.com/"),0,14));
        assertFalse(LegacyRelease.needsIsrg(HttpUrl.get("http://github.com/"),1,23));
        assertFalse(LegacyRelease.needsIsrg(HttpUrl.get("https://github.com.example.org/"),1,23));
        assertFalse(LegacyRelease.allowed(HttpUrl.get("https://github.com/"),2));
    }

    private static final String GITEE_CDN=
            "https://raw.giteeusercontent.com/ertcm/PiliPlus-TV/raw/android-tv/tv-legacy-gitee.json";

    @Test public void onlyTheGiteeFeedCanUseItsRawRedirect() {
        HttpUrl url=HttpUrl.get(GITEE_CDN+"?ref=example&v=1");
        assertTrue(LegacyRelease.allowedRequest(HttpUrl.get(LegacyRelease.FEEDS[0]),0,-1));
        assertTrue(LegacyRelease.allowedRequest(url,0,-1));
        assertFalse(LegacyRelease.allowedRequest(url,1,-1));
        assertFalse(LegacyRelease.allowedRequest(url,0,0));
        assertFalse(LegacyRelease.allowedRequest(url,0,1048576));
        assertFalse(LegacyRelease.allowedRequest(url,0,-2));
        assertFalse(LegacyRelease.allowed(url,0));
        assertFalse(LegacyRelease.needsIsrg(url,0,14));
        assertTrue(LegacyRelease.allowedRequest(HttpUrl.get("https://foruda.gitee.com/file"),0,1048576));
    }

    @Test public void rejectOtherFilesOnTheRawHost() {
        for(String value:new String[]{GITEE_CDN.replace("android-tv","main"),
                GITEE_CDN.replace("ertcm","somebody"),GITEE_CDN.replace("PiliPlus-TV","Other"),
                GITEE_CDN.replace("tv-legacy-gitee.json","tv-gitee.json"),GITEE_CDN+"/extra",
                GITEE_CDN.replace("tv-legacy-gitee.json","test.apk"),GITEE_CDN.replace("/raw/","/%2Fraw/")})
            assertFalse(value,LegacyRelease.allowedRequest(HttpUrl.get(value),0,-1));
    }

    @Test public void rejectUntrustedRawRedirects() {
        for(String value:new String[]{GITEE_CDN.replace("https://","http://"),
                GITEE_CDN.replace("https://","https://other@"),
                GITEE_CDN.replace(".com/",".com:8443/"),
                GITEE_CDN.replace(".com/",".com.example.org/"),
                GITEE_CDN.replace("raw.","another.")})
            assertFalse(value,LegacyRelease.allowedRequest(HttpUrl.get(value),0,-1));
        assertFalse(LegacyRelease.allowedRequest(null,0,-1));
    }

    @Test public void constrainRedirects() {
        assertTrue(LegacyRelease.allowed(HttpUrl.get("https://foruda.gitee.com/file"),0));
        assertFalse(LegacyRelease.allowed(HttpUrl.get("http://gitee.com/file"),0));
        assertFalse(LegacyRelease.allowed(HttpUrl.get("https://gitee.com.bad.example/"),0));
        assertFalse(LegacyRelease.allowed(HttpUrl.get("https://user@github.com/"),1));
    }
    private okhttp3.Response response(int start) {
        okhttp3.Response.Builder b = new okhttp3.Response.Builder()
                .request(new okhttp3.Request.Builder().url("https://github.com").build())
                .protocol(okhttp3.Protocol.HTTP_1_1).message("ok").code(start == 0 ? 200 : 206)
                .body(okhttp3.ResponseBody.create(null,new byte[4096-start]));
        if(start > 0) b.header("Content-Range","bytes "+start+"-4095/4096");
        return b.build();
    }

    @Test public void resumeOnOtherMirrorAndRecoverRejectedRange() throws Exception {
        LegacyRelease release = new LegacyRelease(sample().put("sha256",
                "ad7facb2586fc6e966c004d7d1d16b024f5805ff7cb47c7a85dabd8b48892ca7"),0);
        File dir = java.nio.file.Files.createTempDirectory("legacy-update").toFile();
        File part = new File(dir,release.hash+".part");
        try {
            for(boolean reject : new boolean[]{false,true}) {
                try(RandomAccessFile data = new RandomAccessFile(part,"rw")) { data.setLength(777); }
                java.util.List<Long> offsets = new java.util.ArrayList<>();
                File apk = release.download(dir,n -> assertTrue(n <= 4096),()->false,(mirror,offset,reader)-> {
                    offsets.add(offset);
                    if(mirror==0) throw new IOException("connection lost");
                    if(reject && offset>0) throw new LegacyRelease.RangeRejected();
                    try(okhttp3.Response r = response((int)offset)) { reader.read(r); }
                });
                assertEquals(reject ? java.util.Arrays.asList(777L,777L,0L) :
                        java.util.Arrays.asList(777L,777L),offsets);
                assertTrue(release.matches(apk));
            }
        } finally { part.delete(); dir.delete(); }
    }

    @org.junit.Rule public org.junit.rules.TemporaryFolder folder=new org.junit.rules.TemporaryFolder();

    @Test public void preserveExistingDownloadAndReuseVerifiedCopy() throws Exception {
        LegacyRelease release=new LegacyRelease(sample().put("sha256",
                "ad7facb2586fc6e966c004d7d1d16b024f5805ff7cb47c7a85dabd8b48892ca7"),0);
        File dir=new File(folder.getRoot(),"Download");
        File source=folder.newFile();
        try(RandomAccessFile data=new RandomAccessFile(source,"rw")) { data.setLength(4096); }
        File first=LegacyUpdater.exportLegacy(dir,source,release);
        assertEquals(release.file,first.getName());
        try(RandomAccessFile data=new RandomAccessFile(first,"rw")) { data.write(42); }
        File second=LegacyUpdater.exportLegacy(dir,source,release);
        assertTrue(second.getName().endsWith(" (1).apk"));
        assertTrue(release.matches(second));
        assertEquals(second,LegacyUpdater.exportLegacy(dir,source,release));
        assertEquals(2,dir.list().length);
        try(InputStream in=new FileInputStream(first)) { assertEquals(42,in.read()); }
    }

    @Test public void discardIncompleteExport() throws Exception {
        LegacyRelease release=new LegacyRelease(sample(),0);
        File dir=folder.newFolder(), empty=folder.newFile();
        assertThrows(IOException.class,()->LegacyUpdater.exportLegacy(dir,empty,release));
        assertEquals(0,dir.list().length);
    }

    @Test public void stagedPackageAcrossMirrors() throws Exception {
        String path=System.getProperty("legacyCandidate");
        org.junit.Assume.assumeTrue(path!=null);
        File dir=new File(path);
        for(int source=0;source<2;source++) {
            File feed=new File(dir,source==0?"tv-legacy-gitee.json":"tv-legacy.json");
            LegacyRelease release=new LegacyRelease(new JSONObject(
                    new String(java.nio.file.Files.readAllBytes(feed.toPath()),"UTF-8")),source);
            File original=new File(dir,release.file);
            assertTrue(release.matches(original));
            File cache=folder.newFolder();
            int prefix=release.size/3;
            byte[] bytes=java.nio.file.Files.readAllBytes(original.toPath());
            java.util.List<Integer> attempts=new java.util.ArrayList<>();
            File apk=release.download(cache,n->assertTrue(n<=bytes.length),()->false,(mirror,offset,reader)->{
                attempts.add(mirror);
                if(attempts.size()==1) assertEquals(0,offset);
                else assertEquals(prefix,offset);
                okhttp3.Response.Builder b=new okhttp3.Response.Builder()
                        .request(new okhttp3.Request.Builder().url(release.url(mirror)).build())
                        .protocol(okhttp3.Protocol.HTTP_1_1).message("ok").code(offset==0?200:206)
                        // The first connection stops before its declared Content-Length.
                        .body(okhttp3.ResponseBody.create(null,bytes.length-offset,new okio.Buffer().write(
                                bytes,(int)offset,offset==0?prefix:bytes.length-(int)offset)));
                if(offset!=0) b.header("Content-Range","bytes "+offset+"-"+(bytes.length-1)+"/"+bytes.length);
                try(okhttp3.Response r=b.build()) { reader.read(r); }
            });
            assertEquals(java.util.Arrays.asList(source,1-source),attempts);
            assertTrue(release.matches(apk));
            File copy=LegacyUpdater.exportLegacy(new File(cache,"Download"),apk,release);
            assertTrue(release.matches(copy));
        }
    }

    @Test public void distinguishMissingStaleAndCurrentFeeds() {
        ReleaseCheck one=new ReleaseCheck(i->{
            if(i==0) throw new IOException();
            return sample();
        });
        assertEquals(1,one.best().source);
        assertFalse(one.both());
        assertFalse(one.title(20400002).contains("已是最新"));
        assertTrue(one.title(20400001).contains("发现"));
        ReleaseCheck unavailable=new ReleaseCheck(i->{ throw new IOException(); });
        assertNull(unavailable.best());
        assertFalse(unavailable.title(20400002).contains("已是最新"));
        ReleaseCheck equal=new ReleaseCheck(i->sample().put("notes","可滚动的更新说明"));
        assertEquals(0,equal.best().source);
        assertTrue(equal.details().contains("可滚动的更新说明"));
        assertTrue(equal.title(20400002).contains("已是最新"));
        assertTrue(equal.title(20400003).contains("高于"));
        ReleaseCheck stale=new ReleaseCheck(i->i==0?sample():sample().put("versionName","2.4.3").put("versionCode",20400003));
        assertEquals(1,stale.best().source);
        assertTrue(stale.summary().contains("2.4.2"));
        assertTrue(stale.summary().contains("2.4.3"));
    }

    @Test public void diagnosticsDoNotExposeRawUrls() {
        ReleaseCheck result=new ReleaseCheck(i->{
            if(i==0) throw new java.net.UnknownHostException("private-url");
            throw Transport.httpFailure(404);
        });
        assertTrue(result.summary().contains("DNS"));
        assertTrue(result.summary().contains("404"));
        assertFalse(result.summary().contains("private-url"));
        assertNull(result.best());
    }

    @Test public void conflictingMirrorsCannotPromptDownload() {
        ReleaseCheck conflict=new ReleaseCheck(i->i==0?sample():sample().put("size",4097));
        assertTrue(conflict.conflict);
        assertNull(conflict.best());
        assertTrue(conflict.title(20400001).contains("不一致"));
        ReleaseCheck different=new ReleaseCheck(i->i==1?sample():sample().put("sha256",
                String.join("",Collections.nCopies(64,"b"))));
        assertTrue(different.conflict);
        assertNull(different.best());
    }

    @Test public void strictIntegerFieldsAreNotTruncated() {
        for(Object bad:new Object[]{4096.1,"4096",4294971392L,JSONObject.NULL})
            assertThrows(IOException.class,()->new LegacyRelease(sample().put("size",bad),0));
        assertThrows(IOException.class,()->new LegacyRelease(sample().put("versionCode",20400002.5),0));
    }

    @Test public void failedMirrorAndCorruptResumeCanRecover() throws Exception {
        LegacyRelease release=new LegacyRelease(sample().put("sha256",
                "ad7facb2586fc6e966c004d7d1d16b024f5805ff7cb47c7a85dabd8b48892ca7"),0);
        File dir=folder.newFolder();
        try(FileOutputStream out=new FileOutputStream(new File(dir,release.hash+".part"))) { out.write(42); }
        java.util.List<Long> offsets=new java.util.ArrayList<>();
        File apk=release.download(dir,n->{},()->false,(mirror,offset,reader)->{
            offsets.add(offset);
            if(mirror==0) throw new IOException();
            try(okhttp3.Response r=response((int)offset)) { reader.read(r); }
        });
        assertEquals(java.util.Arrays.asList(1L,1L,0L),offsets);
        assertTrue(release.matches(apk));
    }

    @Test public void rejectLoginPagesAndWrongLengthsBeforeTruncating() throws Exception {
        LegacyRelease release=new LegacyRelease(sample(),0);
        File dir=folder.newFolder();
        File part=new File(dir,release.hash+".part");
        try(FileOutputStream out=new FileOutputStream(part)) { out.write(42); }
        assertThrows(IOException.class,()->release.download(dir,n->{},()->false,(mirror,offset,reader)->{
            okhttp3.Response.Builder builder=response(0).newBuilder();
            if(mirror==0) builder.header("Content-Type","Text/HTML; charset=utf-8");
            else builder.body(okhttp3.ResponseBody.create(null,new byte[20]));
            try(okhttp3.Response bad=builder.build()) { reader.read(bad); }
        }));
        assertEquals(1,part.length());
        try(FileInputStream in=new FileInputStream(part)) { assertEquals(42,in.read()); }
    }

    @Test public void resumeOnlyAtExpectedByte() throws Exception {
        assertTrue(LegacyRelease.append(206,"bytes 30-99/100",30,100));
        assertFalse(LegacyRelease.append(200,null,30,100));
        assertThrows(IOException.class, () -> LegacyRelease.append(206,"bytes 31-99/100",30,100));
        assertThrows(IOException.class, () -> LegacyRelease.append(206,"bytes 30-99/105",30,100));
    }
}
