package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.content.SharedPreferences;
import java.io.IOException;
import java.io.InterruptedIOException;
import java.net.UnknownHostException;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import javax.net.ssl.SSLException;

final class LocalLog {
    enum Area {
        FEED("栏目"), RANK("排行榜"), SEARCH("搜索"), DETAILS("视频详情"), PLAY("播放"),
        COMMENTS("弹幕"), COMMUNITY("空降助手"), UPDATE("更新"), OTHER("扩展列表");
        final String label;
        Area(String label) { this.label = label; }
    }

    private final SharedPreferences db;
    LocalLog(Context context) { db = context.getSharedPreferences("legacy-diagnostics",Context.MODE_PRIVATE); }
    boolean enabled() { return db.getBoolean("enabled",false); }
    void toggle() { db.edit().putBoolean("enabled",!enabled()).apply(); }
    void clear() { db.edit().remove("events").apply(); }
    String[] rows() {
        String data = db.getString("events","");
        return data.isEmpty() ? new String[0] : data.split("\n");
    }

    static String category(Throwable e) {
        if (e == null) return "播放器错误";
        if (e instanceof UnknownHostException) return "DNS 解析失败";
        if (e instanceof SSLException) return "TLS 连接失败";
        if (e instanceof InterruptedIOException) return "网络超时或中断";
        if (e instanceof Transport.Failure) {
            String message = e.getMessage();
            if (message != null) {
                if(message.contains("媒体线路拒绝读取（HTTP 403）")) return "媒体读取 HTTP 403";
                if (message.contains("需要验证")) return "接口需要验证";
                if (message.contains("需要登录")) return "接口需要登录";
                for (int code : new int[]{400,403,404,412,429,500,502,503,504})
                    if (message.contains("HTTP "+code)) return "HTTP "+code;
            }
            return "接口或内容错误";
        }
        if (e instanceof IOException) return "网络或读写错误";
        if (e instanceof OutOfMemoryError) return "内存不足";
        return "数据处理异常";
    }

    static String prepend(String line,String[] previous) {
        StringBuilder b = new StringBuilder(line);
        for (int i=0; i<previous.length && i<39; i++) b.append('\n').append(previous[i]);
        return b.toString();
    }

    static String report(String version,int api,String[] rows) {
        StringBuilder text=new StringBuilder("PiliPlus TV Legacy ").append(version)
                .append(" · Android API ").append(api).append("\n本机时间 · 最新记录在前\n");
        if(rows.length==0) text.append("暂无错误记录\n");
        for(int i=0;i<rows.length && i<40;i++) text.append(rows[i]).append('\n');
        return text.toString();
    }

    String export(android.app.Activity activity) throws IOException {
        java.io.File tmp=java.io.File.createTempFile("diagnostics",".txt",activity.getCacheDir());
        try {
            try(java.io.FileOutputStream out=new java.io.FileOutputStream(tmp)) {
                out.write(report(BuildConfig.VERSION_NAME,android.os.Build.VERSION.SDK_INT,rows()).getBytes("UTF-8"));
            }
            String stamp=new SimpleDateFormat("yyyyMMdd-HHmmss-SSS",Locale.US).format(new Date());
            return LegacyUpdater.exportDownload(activity,tmp,"PiliPlusTV-Legacy-"+stamp+".txt","text/plain");
        } finally { tmp.delete(); }
    }

    void record(Area area,Throwable e) {
        if (!enabled()) return;
        String when = new SimpleDateFormat("MM-dd HH:mm:ss",Locale.US).format(new Date());
        String line = when+"    "+area.label+"    "+category(e);
        db.edit().putString("events",prepend(line,rows())).apply();
    }
}
