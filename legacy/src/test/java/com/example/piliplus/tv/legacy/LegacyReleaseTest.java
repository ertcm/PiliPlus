package com.example.piliplus.tv.legacy;

import java.io.*;
import java.util.Collections;
import okhttp3.HttpUrl;
import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;

public class LegacyReleaseTest {
    private JSONObject sample() throws Exception {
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
                        .body(okhttp3.ResponseBody.create(null,java.util.Arrays.copyOfRange(bytes,(int)offset,offset==0?prefix:bytes.length)));
                if(offset!=0) b.header("Content-Range","bytes "+offset+"-"+(bytes.length-1)+"/"+bytes.length);
                try(okhttp3.Response r=b.build()) { reader.read(r); }
            });
            assertEquals(java.util.Arrays.asList(source,1-source),attempts);
            assertTrue(release.matches(apk));
            File copy=LegacyUpdater.exportLegacy(new File(cache,"Download"),apk,release);
            assertTrue(release.matches(copy));
        }
    }

    @Test public void resumeOnlyAtExpectedByte() throws Exception {
        assertTrue(LegacyRelease.append(206,"bytes 30-99/100",30,100));
        assertFalse(LegacyRelease.append(200,null,30,100));
        assertThrows(IOException.class, () -> LegacyRelease.append(206,"bytes 31-99/100",30,100));
        assertThrows(IOException.class, () -> LegacyRelease.append(206,"bytes 30-99/105",30,100));
    }
}
