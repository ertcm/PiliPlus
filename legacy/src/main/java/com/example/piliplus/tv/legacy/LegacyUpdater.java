package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.content.*;
import android.content.pm.*;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import java.io.*;
import java.util.Arrays;
import java.util.concurrent.Executor;

final class LegacyUpdater {
    private final Activity host;
    private final Tv tv;
    private final UpdateNotice notice;
    private final Executor workers;
    private Transport active;
    private Runnable pending;
    private Tv.MenuDialog installer;
    private static final Object LOCK = new Object();

    LegacyUpdater(Activity host, Tv tv, Executor workers) {
        this.host = host;
        this.tv = tv;
        notice = new UpdateNotice(host);
        notice.clear();
        this.workers = workers;
    }

    void close() {
        if (active != null) active.cancel();
        active = null;
        notice.clear();
        pending = null;
    }

    void daily() {
        SharedPreferences state = host.getSharedPreferences("updates",Context.MODE_PRIVATE);
        long now = System.currentTimeMillis();
        long last = state.getLong("checked",0);
        if (now >= last && now-last < 86400000L) return;
        Transport net = active = new Transport();
        workers.execute(() -> {
            try {
                LegacyRelease release = LegacyRelease.latest(net);
                host.runOnUiThread(() -> {
                    if (active != net || host.isFinishing()) return;
                    if (release.code > BuildConfig.VERSION_CODE) {
                        if (!host.hasWindowFocus()) return;
                        tv.note("发现兼容版 " + release.name + "，请在设置中选择「检查更新」");
                    }
                    state.edit().putLong("checked",now).apply();
                });
            } catch (IOException ignored) {
                // Never interrupt playback or claim the local build is current on an error.
            }
        });
    }

    void check(Runnable back) {
        close();
        Transport net = active = new Transport();
        Runnable stop = () -> { close(); back.run(); };
        Tv.MenuDialog dialog = tv.menu("检查更新", "正在检查 Gitee 和 GitHub 的兼容版清单…",
                new String[]{"取消"}, 0, i -> stop.run(), stop);
        workers.execute(() -> {
            try {
                LegacyRelease release = LegacyRelease.latest(net);
                host.runOnUiThread(() -> {
                    if (net != active || !dialog.isShowing()) return;
                    dialog.dismiss();
                    if (release.code <= BuildConfig.VERSION_CODE) {
                        tv.menu("已是最新版本", "当前兼容版 " + BuildConfig.VERSION_NAME +
                                "    可用版本 " + release.name, new String[]{"返回"},0,i -> back.run(),back);
                    } else {
                        tv.menu("兼容版 " + release.name, release.size/1024 + " KB    " + release.notes,
                                new String[]{"下载更新", "返回"}, 0, i -> {
                            if (i == 0) request(release,back); else back.run();
                        }, back);
                    }
                });
            } catch (IOException e) {
                failure(net, dialog, "两个更新源均未返回有效的兼容版清单", () -> check(back), back);
            }
        });
    }

    private void failure(Transport net, Tv.MenuDialog dialog, String text, Runnable retry, Runnable back) {
        host.runOnUiThread(() -> {
            if (net != active || !dialog.isShowing()) return;
            notice.clear();
            new LocalLog(host).record(LocalLog.Area.UPDATE,new Transport.Failure(text));
            dialog.dismiss();
            tv.menu("更新未完成", text, new String[]{"重试","返回"},0,
                    i -> { if (i == 0) retry.run(); else back.run(); }, back);
        });
    }

    private void request(LegacyRelease release, Runnable back) {
        pending = () -> download(release, back);
        if (Build.VERSION.SDK_INT >= 23 && Build.VERSION.SDK_INT <= 28 &&
                host.checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE)
                        != PackageManager.PERMISSION_GRANTED) {
            try { host.requestPermissions(new String[]{android.Manifest.permission.WRITE_EXTERNAL_STORAGE},242); }
            catch (RuntimeException unsupported) { permissionResult(); }
        } else if (Build.VERSION.SDK_INT >= 33 && host.checkSelfPermission(
                android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            try { host.requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS},242); }
            catch (RuntimeException unsupported) { permissionResult(); }
        } else permissionResult();
    }

    void permissionResult() {
        Runnable task = pending;
        pending = null;
        if (task != null) task.run();
    }

    private void download(LegacyRelease release, Runnable back) {
        close();
        Transport net = active = new Transport();
        Runnable stop = () -> { close(); back.run(); };
        notice.show(release.name,-1);
        String[] cancel = {"暂停下载"};
        Tv.MenuDialog dialog = tv.menu("下载兼容版 " + release.name, "正在连接…", cancel,0,i -> stop.run(),stop);
        workers.execute(() -> {
            try {
                String location;
                synchronized (LOCK) {
                    if (net.closed()) return;
                    File ready = UpdateProvider.ready(host);
                    if (!release.matches(ready)) {
                        int[] last = {-1};
                        File tmp = release.download(net,host.getCacheDir(),count -> {
                            int percent = (int)(100L*count/release.size);
                            if (last[0] == percent) return;
                            last[0] = percent;
                            String bar = "━━━━━━━━━━━━━━━━━━━━".substring(0, percent/5)
                                    + "────────────────────".substring(percent/5);
                            host.runOnUiThread(() -> {
                                if (active != net) return;
                                notice.show(release.name,percent);
                                dialog.update(bar + "  " + percent + "%\n"
                                        + count/1024 + " / " + release.size/1024 + " KB",cancel,null);
                            });
                        });
                        if (net.closed()) return;
                        File staging = new File(host.getFilesDir(),"verified-stage.apk");
                        if (!tmp.renameTo(staging)) throw new IOException();
                        verify(staging,release);
                        if (!staging.renameTo(ready)) throw new IOException();
                    } else verify(ready,release);
                    if (net.closed()) return;
                    try { location = export(ready,release); }
                    catch (IOException | RuntimeException e) { location = "无法写入 Download，已保留应用内安装包"; }
                }
                final String path = location;
                host.runOnUiThread(() -> {
                    if (active != net || !dialog.isShowing()) return;
                    notice.clear();
                    boolean visible = dialog.getWindow().getDecorView().hasWindowFocus();
                    dialog.dismiss();
                    result(path, back, release);
                    if (visible) install(false,release);
                });
            } catch (IOException | RuntimeException | PackageManager.NameNotFoundException e) {
                failure(net,dialog,"下载、存储或安装包校验失败。未安装任何更新。",() -> download(release,back),back);
            }
        });
    }

    @SuppressWarnings("deprecation")
    private void verify(File file, LegacyRelease release) throws IOException, PackageManager.NameNotFoundException {
        PackageManager pm = host.getPackageManager();
        PackageInfo archive = pm.getPackageArchiveInfo(file.getPath(),PackageManager.GET_SIGNATURES);
        PackageInfo installed = pm.getPackageInfo(host.getPackageName(),PackageManager.GET_SIGNATURES);
        if (archive == null || !LegacyRelease.PACKAGE.equals(archive.packageName)
                || release.code != archive.versionCode || archive.versionCode <= installed.versionCode
                || !release.name.equals(archive.versionName) || installed.signatures == null
                || installed.signatures.length == 0 || !Arrays.equals(archive.signatures,installed.signatures))
            throw new IOException("Incompatible APK");
    }

    private void result(String path, Runnable back,LegacyRelease release) {
        installer=tv.menu("已校验兼容版安装包",path,new String[]{"安装 · 选择安装器","返回"},0,i -> {
            if (i == 1) back.run();
            else { result(path,back,release); install(true,release); }
        },back);
    }

    private void install(boolean choose,LegacyRelease release) {
        if(Build.VERSION.SDK_INT>=26) {
            try {
                if(!host.getPackageManager().canRequestPackageInstalls()) {
                    tv.menu("允许安装更新","请允许此应用安装未知应用，返回后再选择安装。若电视没有授权页面，可用文件管理器打开已导出的 APK。",
                            new String[]{"打开授权设置","返回"},0,i->{
                                if(i!=0) return;
                                try {
                                    host.startActivity(new Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            Uri.parse("package:"+host.getPackageName())));
                                } catch(RuntimeException unavailable) {
                                    tv.note("请在系统安全设置中允许安装此来源的应用");
                                }
                            },()->{});
                    return;
                }
            } catch(RuntimeException unavailable) { /* Some TV builds lack this query. */ }
        }
        Intent intent = new Intent(Intent.ACTION_VIEW).setDataAndType(UpdateProvider.URI,UpdateProvider.MIME)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        if(Build.VERSION.SDK_INT<24 && needsFile(intent)) {
            Transport owner=active;
            Tv.MenuDialog panel=installer;
            workers.execute(()->{
                try {
                    File apk=UpdateProvider.ready(host);
                    synchronized(LOCK) {
                        if(!release.matches(apk) || !apk.getParentFile().setExecutable(true,false)
                                || !apk.setReadable(true,false)) throw new IOException();
                    }
                    host.runOnUiThread(()->{
                        if(active!=owner || host.isFinishing() || installer!=panel || !panel.isShowing()
                                || !panel.getWindow().getDecorView().hasWindowFocus()) return;
                        launch(new Intent(Intent.ACTION_VIEW).setDataAndType(Uri.fromFile(apk),UpdateProvider.MIME),choose);
                    });
                } catch(IOException | RuntimeException failure) {
                    host.runOnUiThread(()->{
                        if(active==owner && !host.isFinishing()) tv.note("安装包已变化或无法读取，请重新检查更新");
                    });
                }
            });
            return;
        }
        launch(intent,choose);
    }

    // Called only before Android 7, well before package visibility filtering.
    @android.annotation.SuppressLint("QueryPermissionsNeeded")
    private boolean needsFile(Intent intent) {
        return intent.resolveActivity(host.getPackageManager())==null;
    }

    private void launch(Intent intent,boolean choose) {
        try { host.startActivity(choose ? Intent.createChooser(intent,"选择安装器") : intent); }
        catch (RuntimeException e) { tv.note("无法启动安装器，请检查系统安装权限"); }
    }

    private static void copy(File file, OutputStream target) throws IOException {
        if (target == null) throw new IOException();
        try (OutputStream out = target; InputStream in = new FileInputStream(file)) {
            byte[] buf = new byte[32768];
            for (int n; (n = in.read(buf)) >= 0;) out.write(buf,0,n);
        }
    }

    private String export(File file, LegacyRelease release) throws IOException {
        if(Build.VERSION.SDK_INT>=29) return exportDownload(host,file,release.file,UpdateProvider.MIME);
        return exportLegacy(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                file,release).getPath();
    }

    static File exportLegacy(File dir,File file,LegacyRelease release) throws IOException {
        if(!dir.isDirectory() && !dir.mkdirs()) throw new IOException();
        String stem=release.file.substring(0,release.file.length()-4);
        for(int i=0;i<100;i++) {
            File target=new File(dir,i==0?release.file:stem+" ("+i+").apk");
            if(!target.createNewFile()) {
                if(target.isFile() && release.matches(target)) return target;
                continue;
            }
            try {
                copy(file,new FileOutputStream(target));
                if(!release.matches(target)) throw new IOException("Incomplete export");
                return target;
            } catch(IOException ex) {
                target.delete();
                throw ex;
            }
        }
        throw new IOException("No available download name");
    }

    static String exportDownload(Activity host,File file,String name,String mime) throws IOException {
        if (Build.VERSION.SDK_INT >= 29) return Modern.write(host.getContentResolver(),file,name,mime);
        File dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS);
        if (!dir.isDirectory() && !dir.mkdirs()) throw new IOException();
        File target = new File(dir,name);
        if (!target.createNewFile()) throw new IOException();
        try { copy(file,new FileOutputStream(target)); }
        catch (IOException e) { target.delete(); throw e; }
        return target.getPath();
    }

    @android.annotation.TargetApi(29)
    private static class Modern {
        static String write(ContentResolver resolver, File file, String name,String mime) throws IOException {
            ContentValues values = new ContentValues();
            values.put(MediaStore.MediaColumns.DISPLAY_NAME,name);
            values.put(MediaStore.MediaColumns.MIME_TYPE,mime);
            values.put(MediaStore.MediaColumns.RELATIVE_PATH,Environment.DIRECTORY_DOWNLOADS);
            values.put(MediaStore.MediaColumns.IS_PENDING,1);
            Uri uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI,values);
            if (uri == null) throw new IOException();
            try {
                copy(file,resolver.openOutputStream(uri));
                values.clear();
                values.put(MediaStore.MediaColumns.IS_PENDING,0);
                if (resolver.update(uri,values,null,null) != 1) throw new IOException();
                try (android.database.Cursor c = resolver.query(uri,
                        new String[]{MediaStore.MediaColumns.DISPLAY_NAME},null,null,null)) {
                    if (c != null && c.moveToFirst()) name = c.getString(0);
                }
                return "Download/" + name;
            } catch (IOException | RuntimeException e) {
                resolver.delete(uri,null,null);
                throw e;
            }
        }
    }
}
