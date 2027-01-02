package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.os.Handler;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.WindowManager;
import android.widget.*;
import com.google.zxing.BarcodeFormat;
import com.google.zxing.common.BitMatrix;
import com.google.zxing.qrcode.QRCodeWriter;
import java.io.IOException;
import java.util.concurrent.ExecutorService;
import okhttp3.*;
import org.json.JSONObject;

final class Account {
    private static final String ROOT="https://passport.bilibili.com/x/passport-login/web/qrcode/";
    static final class Login {
        final Cookie session;
        final String csrf,access;
        final long uid, until;
        Login(Cookie session,String csrf,long uid,long until) {
            this(session,csrf,uid,until,"");
        }
        Login(Cookie session,String csrf,long uid,long until,String access) {
            this.access=access;
            this.session=session;
            this.csrf=csrf;
            this.uid=uid;
            this.until=until;
        }
        boolean writable() {
            return session.expiresAt()>System.currentTimeMillis() && until>System.currentTimeMillis()
                    && csrf.matches("[a-fA-F0-9]{32}");
        }
    }
    private static volatile Login session;
    private static final ExecutorService storage=java.util.concurrent.Executors.newSingleThreadExecutor();
    private static boolean started, restoring, remembered, changing, restoreFailed;

    static long localOwner() {
        if(restoring || changing) return -1;
        Login account=currentLogin();
        return account==null?0:account.uid>0?account.uid:-1;
    }

    static Login currentLogin() {
        Login c=session;
        return c!=null && c.session.expiresAt()>System.currentTimeMillis()?c:null;
    }
    private static Cookie current() {
        Login login=currentLogin();
        return login==null?null:login.session;
    }

    private static void restore(android.content.Context app) {
        if(started || android.os.Build.VERSION.SDK_INT<23) return;
        started=true;
        restoring=true;
        Handler main=new Handler(android.os.Looper.getMainLooper());
        storage.execute(()->{
            SessionVault vault=new SessionVault(app);
            Login restored=null;
            try { restored=vault.read(); }
            catch(Exception failure) {
                // Keystore may be temporarily unavailable before first unlock.
                main.post(()->{ restoring=false; restoreFailed=true; });
                return;
            }
            Login value=restored;
            main.post(()->{
                restoreFailed=false;
                session=value;
                remembered=value!=null;
                restoring=false;
            });
        });
    }

    private void persist(boolean save, boolean logout, Runnable back) {
        Login value=currentLogin();
        if(logout) {
            session=null;
            host.getSharedPreferences("legacy",0).edit().remove("syncProgressUid").apply();
            host.getSharedPreferences("live",0).edit().remove(LiveMedal.OWNER).apply();
            ProgressSync.reset();
        }
        if(android.os.Build.VERSION.SDK_INT<23 || (!remembered && !save)) { back.run(); return; }
        changing=true;
        android.content.Context app=host.getApplicationContext();
        storage.execute(()->{
            SessionVault vault=new SessionVault(app);
            boolean ok=false;
            try {
                if(save) { vault.write(value); ok=true; }
                else ok=vault.clear();
            } catch(Exception error) { if(save) vault.clear(); }
            boolean success=ok;
            host.runOnUiThread(()->{
                changing=false;
                if(success) remembered=save;
                if(host.isFinishing() || host.isDestroyed()) return;
                if(!success) tv.note(save ? "系统密钥库不可用，仍仅本次登录" : "无法清除登录，请清除应用数据");
                back.run();
            });
        });
    }
    private final Activity host;
    private final Tv tv;
    private final ExecutorService workers;
    private final Handler ui=new Handler();
    private Dialog dialog;
    private Transport net;
    private long expires;
    private TextView status;
    private ImageView image;
    private Button action;

    Account(Activity host,Tv tv,ExecutorService workers) {
        this.host=host;
        this.tv=tv;
        this.workers=workers;
        restore(host.getApplicationContext());
    }

    static boolean loggedIn() { return current()!=null; }

    static String caption() { return restoring ? "账号    正在恢复" : restoreFailed ? "账号    登录恢复失败，按确定重试" : current()==null ? "账号    扫码登录" : "账号    已登录"; }

    static boolean accepts(HttpUrl url) {
        if (!url.isHttps() || url.port()!=443 || !"api.bilibili.com".equals(url.host())) return false;
        String path=url.encodedPath();
        return path.equals("/x/"+AccountLog.COIN) || path.equals("/x/"+AccountLog.EXP) ||
                path.equals("/pgc/review/short/list") || path.equals("/pgc/review/long/list") ||
                path.equals("/x/web-interface/view/conclusion/get") ||
                path.equals("/x/v3/fav/folder/collected/list") || path.equals("/x/space/fav/season/list") ||
                path.equals("/x/v2/history/toview/web") || path.equals("/x/space/bangumi/follow/list") ||
                path.equals("/x/v3/fav/folder/created/list-all") || path.equals("/x/v3/fav/resource/list") ||
                path.equals("/x/web-interface/history/cursor") || path.equals("/x/web-interface/history/search") ||
                path.equals("/pgc/season/index/result") || path.equals("/ogv/player/playview") || path.equals("/pgc/view/web/season") || path.equals("/pgc/player/web/v2/playurl") ||
                path.equals("/pgc/web/timeline") || path.equals("/x/polymer/web-dynamic/v1/feed/space") ||
                path.equals("/x/polymer/web-dynamic/v1/opus/feed/space") ||
                path.equals("/x/polymer/web-dynamic/v1/opus/detail") ||
                path.equals("/x/polymer/web-space/seasons_series_list") ||
                path.equals("/x/polymer/web-space/seasons_archives_list") ||
                path.equals("/x/series/archives") || path.equals("/x/space/wbi/arc/search") ||
                path.equals("/x/emote/user/panel/web") || path.equals("/x/v2/reply") || path.equals("/x/v2/reply/reply") ||
                path.equals("/x/player/playurl") || path.equals("/x/player/wbi/v2") ||
                path.equals("/x/web-interface/nav") || path.equals("/x/player/wbi/playurl");
    }

    static void attach(Request.Builder b,HttpUrl url) {
        Cookie value=current();
        if (value!=null && accepts(url)) b.header("Cookie","SESSDATA="+value.value());
    }

    static String cookie(Headers headers,HttpUrl source) throws IOException {
        return "SESSDATA="+parseCookie(headers,source).value();
    }

    static boolean validValue(String value) { return value.matches("[a-zA-Z0-9%._~+=/-]{8,2048}"); }

    private static Cookie parseCookie(Headers headers,HttpUrl source) throws IOException {
        for (Cookie c:Cookie.parseAll(source,headers)) {
            if ("SESSDATA".equals(c.name()) && c.matches(HttpUrl.get("https://api.bilibili.com/x/player/playurl"))
                    && c.expiresAt()>System.currentTimeMillis() && validValue(c.value()))
                return c;
        }
        throw new IOException();
    }

    static Login parseLogin(Headers headers,HttpUrl source) throws IOException {
        Cookie auth=parseCookie(headers,source);
        String csrf="";
        long uid=0,until=0;
        for(Cookie c:Cookie.parseAll(source,headers)) {
            if(!c.matches(HttpUrl.get("https://api.bilibili.com/x/v2/reply/add")) ||
                    c.expiresAt()<=System.currentTimeMillis()) continue;
            if(c.name().equals("bili_jct") && c.value().matches("[a-fA-F0-9]{32}")) {
                csrf=c.value();
                until=c.persistent()?c.expiresAt():Long.MAX_VALUE;
            }
            if(c.name().equals("DedeUserID") && c.value().matches("[0-9]{1,18}"))
                uid=Long.parseLong(c.value());
        }
        return new Login(auth,csrf,uid,until);
    }

    static BitMatrix qr(String link,int size) throws Exception {
        HttpUrl url=HttpUrl.parse(link);
        if (url==null || !"account.bilibili.com".equals(url.host()) || !url.isHttps() ||
                !"/h5/account-h5/auth/scan-web".equals(url.encodedPath()) ||
                url.port()!=443 || !url.username().isEmpty() || !url.password().isEmpty() ||
                link.length()>1024) throw new IOException();
        return new QRCodeWriter().encode(link,BarcodeFormat.QR_CODE,size,size);
    }

    void open(Runnable back) { open(back,null,null,null); }
    void open(Runnable back,Runnable avatar,Runnable inbox,Tv.Choice records) {
        if(restoring || changing) { tv.note("正在处理账号，请稍后重试"); back.run(); return; }
        if(restoreFailed) {
            tv.menu("登录恢复失败","设备尚未解锁、密钥库不可用或登录已过期。已保留加密记录，请解锁后重试。",
                    new String[]{"重试恢复","清除本机登录记录并重新扫码","返回"},0,i->{
                if(i==0) { started=false; restore(host.getApplicationContext()); back.run(); }
                else if(i==1) {
                    changing=true;
                    storage.execute(()->{
                        boolean cleared=new SessionVault(host.getApplicationContext()).clear();
                        ui.post(()->{
                            changing=false;
                            restoreFailed=!cleared;
                            if(cleared) open(back,avatar,inbox,records);
                            else { tv.note("暂时无法清除，请稍后重试"); back.run(); }
                        });
                    });
                } else back.run();
            },back);
            return;
        }
        Cookie active=current();
        if (active!=null) {
            boolean canSave=android.os.Build.VERSION.SDK_INT>=23 && active.persistent();
            String[] options=canSave ? new String[]{"返回",remembered ? "取消记住登录" : "在此设备记住登录","退出本机登录"} :
                    new String[]{"返回","退出本机登录"};
            int logout=options.length-1;
            if(avatar!=null) {
                options=java.util.Arrays.copyOf(options,options.length+4);
                options[logout]="编辑资料";
                options[logout+1]="私信";
                options[logout+2]="硬币记录";
                options[logout+3]="经验记录";
                options[logout+4]="退出本机登录";
            }
            tv.menu("账号",remembered ? "已加密保存。取消记住后本次仍可使用。" :
                    canSave ? "仅本次登录，进程结束或重启后需再扫码。个人设备可选择加密记住。" : "仅本次登录，进程结束后需重新扫码。当前系统或会话不支持加密保存。",
                options,0,i->{
                    if(i==0) back.run();
                    else if(avatar!=null && i==logout) avatar.run();
                    else if(inbox!=null && i==logout+1) inbox.run();
                    else if(records!=null && (i==logout+2 || i==logout+3)) records.pick(i-logout-2);
                    else if(i==(avatar==null?logout:logout+4)) persist(false,true,back);
                    else persist(!remembered,false,back);
                },back);
            return;
        }
        tv.menu("扫码登录","默认仅本次登录。Android 6.0 起可在登录后进入账号页尝试加密记住。",
                new String[]{"TV 扫码登录","网页扫码登录"},0,i->openQr(back,i==0),back);
    }

    private boolean tvMode;

    private void openQr(Runnable back,boolean mode) {
        tvMode=mode;
        Dialog box=new Dialog(host);
        dialog=box;
        box.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
        box.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        LinearLayout panel=new LinearLayout(host);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setGravity(Gravity.CENTER);
        panel.setBackgroundColor(0xff242120);
        int pad=Math.max(6,host.getResources().getDisplayMetrics().heightPixels/50);
        panel.setPadding(pad,pad,pad,pad);
        status=new TextView(host);
        status.setTextColor(Color.WHITE);
        status.setTextSize(16);
        status.setGravity(Gravity.CENTER);
        panel.addView(status,Tv.FILL,Tv.WRAP);
        image=new ImageView(host);
        image.setContentDescription("使用哔哩哔哩手机客户端扫码登录");
        panel.addView(image,new LinearLayout.LayoutParams(Tv.FILL,0,1));
        action=new Button(host);
        action.setText("刷新二维码");
        action.setOnClickListener(v->refresh());
        panel.addView(action,Tv.WRAP,Tv.WRAP);
        box.setContentView(panel);
        box.setOnDismissListener(v->{ if(dialog==box){ close(); back.run(); } });
        box.show();
        android.util.DisplayMetrics m=host.getResources().getDisplayMetrics();
        box.getWindow().setLayout(Math.min(m.widthPixels*9/10,m.heightPixels),m.heightPixels*9/10);
        action.requestFocus();
        refresh();
    }

    void close() {
        cancel();
        Dialog old=dialog;
        dialog=null;
        if(old!=null) old.dismiss();
    }

    private void cancel() {
        ui.removeCallbacksAndMessages(null);
        if(net!=null) net.cancel();
        net=null;
    }

    private void refresh() {
        cancel();
        image.setImageDrawable(null);
        status.setText("正在获取二维码…");
        net=new Transport();
        request(net,null,0);
    }

    private void fail(String text) {
        cancel();
        image.setImageDrawable(null);
        status.setText(text);
    }

    private void request(Transport task,String key,int failures) {
        if(net!=task) return;
        if(key!=null && SystemClock.elapsedRealtime()>=expires) { fail("二维码已过期，请刷新"); return; }
        boolean mode=tvMode;
        workers.execute(()->{
            try {
                HttpUrl url=key==null ? HttpUrl.get(ROOT+"generate") :
                        HttpUrl.get(ROOT+"poll").newBuilder().addQueryParameter("qrcode_key",key).build();
                Call call=task.start(mode?TvLogin.request(key):new Request.Builder().url(url).header("User-Agent","Mozilla/5.0")
                        .header("Cache-Control","no-store").build(),10);
                try(Response response=call.execute()) {
                    if(!response.isSuccessful() || response.body()==null) throw new IOException();
                    JSONObject root=new JSONObject(new String(Transport.bounded(response.body().byteStream(),65536),"UTF-8"));
                    int result=root.getInt("code");
                    if(result!=0 && (key==null || !mode)) throw new IOException();
                    JSONObject data=result==0?root.getJSONObject("data"):null;
                    if(key==null) {
                        String token=data.getString(mode?"auth_code":"qrcode_key");
                        if(token.isEmpty() || token.length()>256) throw new IOException();
                        String link=data.getString("url");
                        int size=Math.min(640,host.getResources().getDisplayMetrics().heightPixels/2);
                        if(mode) TvLogin.check(link,token);
                        BitMatrix bits=mode?new QRCodeWriter().encode(link,BarcodeFormat.QR_CODE,size,size):qr(link,size);
                        int n=bits.getWidth();
                        Bitmap bitmap=Bitmap.createBitmap(n,n,Bitmap.Config.RGB_565);
                        int[] row=new int[n];
                        for(int y=0;y<n;y++) {
                            for(int x=0;x<n;x++) row[x]=bits.get(x,y)?Color.BLACK:Color.WHITE;
                            bitmap.setPixels(row,0,n,0,y,n,1);
                        }
                        ui.post(()->{
                            if(net!=task) return;
                            image.setImageBitmap(bitmap);
                            status.setText(mode?R.string.login_tv:R.string.login_web);
                            expires=SystemClock.elapsedRealtime()+180000;
                            ui.postDelayed(()->request(task,token,0),2000);
                        });
                    } else {
                        int code=mode?result:data.getInt("code");
                        Login value=code==0 ? (mode?TvLogin.parse(data,System.currentTimeMillis()):parseLogin(response.headers(),url)) : null;
                        ui.post(()->{
                            if(net!=task) return;
                            if(code==0) { remembered=false; session=value; tv.note("登录成功 · 仅本次有效，请在账号页查看保存选项"); dialog.dismiss(); return; }
                            if(code!=86090 && code!=(mode?86039:86101)) { fail("二维码失效，请刷新"); return; }
                            if(code==86090) status.setText("已扫码，请在手机上确认");
                            ui.postDelayed(()->request(task,key,0),2000);
                        });
                    }
                } finally { task.finished(call); }
            } catch(Exception error) {
                ui.post(()->{
                    if(net!=task) return;
                    if(key!=null && failures<2) ui.postDelayed(()->request(task,key,failures+1),3000);
                    else fail("登录请求失败，请刷新二维码");
                });
            }
        });
    }
}
