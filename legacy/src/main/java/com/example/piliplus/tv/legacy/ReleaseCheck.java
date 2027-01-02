package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.io.InterruptedIOException;
import org.json.*;

/** Keep enough information to distinguish a stale mirror from an up-to-date installation. */
final class ReleaseCheck {
    static final String[] NAMES={"Gitee","GitHub"};
    private final LegacyRelease[] feeds=new LegacyRelease[2];
    private final String[] status=new String[2];
    final boolean conflict;

    interface Load { JSONObject json(int source) throws IOException,JSONException; }

    private void read(int index,Load load) {
        try {
            JSONObject data=load.json(index);
            try {
                feeds[index]=new LegacyRelease(data,index);
                status[index]=feeds[index].name;
            } catch(IOException | JSONException invalid) { status[index]="清单无效"; }
        } catch(JSONException invalid) { status[index]="清单格式错误"; }
        catch(IOException | RuntimeException | OutOfMemoryError e) { status[index]=Transport.explain(e); }
    }

    ReleaseCheck(Load load) {
        // Both requests run off the UI thread. The second read shares the same cancellation owner.
        Thread github=new Thread(()->read(1,load),"LegacyUpdateCheck");
        try { github.start(); }
        catch(OutOfMemoryError unavailable) { read(1,load); }
        read(0,load);
        boolean interrupted=false;
        for(;;) {
            try { github.join(); break; }
            catch(InterruptedException stopped) { interrupted=true; }
        }
        if(interrupted) Thread.currentThread().interrupt();
        LegacyRelease a=feeds[0],b=feeds[1];
        conflict=a!=null && b!=null && a.code==b.code && (a.size!=b.size || !a.hash.equals(b.hash));
    }

    static ReleaseCheck inspect(Transport net) throws IOException {
        ReleaseCheck result=new ReleaseCheck(index->{
            if(net.closed()) throw new InterruptedIOException();
            byte[][] bytes=new byte[1][];
            LegacyRelease.get(net,index,LegacyRelease.FEEDS[index],-1,r->{
                if(r.code()!=200 || r.body()==null) throw new Transport.Failure("清单响应不完整");
                bytes[0]=Transport.bounded(r.body().byteStream(),32768);
            });
            int sdk=android.os.Build.VERSION.SDK_INT;
            String[] abis=sdk>=21?Modern.abis():new String[]{android.os.Build.CPU_ABI,android.os.Build.CPU_ABI2};
            return LegacyRelease.compatible(new JSONObject(new String(bytes[0],"UTF-8")),sdk,abis);
        });
        if(net.closed()) throw new InterruptedIOException();
        return result;
    }

    private static final class Modern {
        static String[] abis() { return android.os.Build.SUPPORTED_ABIS; }
    }

    LegacyRelease best() {
        if(conflict) return null;
        LegacyRelease a=feeds[0],b=feeds[1];
        return a==null || (b!=null && b.code>a.code)?b:a;
    }

    boolean both() { return feeds[0]!=null && feeds[1]!=null; }

    String title(int current) {
        LegacyRelease release=best();
        if(conflict) return "同版本安装包信息不一致";
        if(release==null) return "未能检查更新";
        if(release.code>current) return "发现兼容版 "+release.name;
        if(!both()) return "一个更新源可用，未发现新版";
        if(release.code<current) return "本机版本高于更新源";
        return "已是最新版本";
    }

    String summary() {
        return NAMES[0]+"    "+status[0]+"\n"+NAMES[1]+"    "+status[1];
    }

    String details() {
        if(conflict) return summary()+"\n两个来源的文件大小或 SHA-256 不一致，已停止下载。请等待两站同步后重试。";
        LegacyRelease release=best();
        if(release==null) return summary();
        return summary()+"\n\n"+release.file+"    "+release.size/1024+" KB\nSHA-256\n"+release.hash+
                "\n\n"+(release.notes.trim().isEmpty()?"该版本未填写更新说明":release.notes);
    }
}
