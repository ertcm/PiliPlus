package com.example.piliplus.tv.legacy;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.SystemClock;

/** Main thread only. Download UI remains usable when TV firmware disables notifications. */
final class UpdateNotice {
    private static final int ID = 242;
    private static final String CHANNEL = "legacy_updates";
    private final Context context;
    private long next;
    private boolean posted;

    UpdateNotice(Context context) { this.context = context; }

    private NotificationManager manager() {
        return (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
    }

    @SuppressWarnings("deprecation")
    void show(String version, int percent) {
        long now = SystemClock.elapsedRealtime();
        if (posted && percent < 100 && now < next) return;
        try {
            if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(
                    android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) return;
            NotificationManager manager = manager();
            if (manager == null) return;
            if (Build.VERSION.SDK_INT >= 26) channel(manager);
            Intent open = new Intent(context, HomeActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT);
            int flags = Build.VERSION.SDK_INT >= 23 ? PendingIntent.FLAG_IMMUTABLE : 0;
            Notification.Builder b = new Notification.Builder(context)
                    .setSmallIcon(android.R.drawable.stat_sys_download)
                    .setContentTitle("PiliPlus TV 兼容版 " + version)
                    .setContentText(percent < 0 ? "正在连接…" : percent == 100 ?
                            "正在校验安装包…" : "正在下载 " + percent + "%")
                    .setOnlyAlertOnce(true).setOngoing(true)
                    .setProgress(100, Math.max(0,percent), percent < 0 || percent == 100)
                    .setContentIntent(PendingIntent.getActivity(context, ID, open, flags));
            if (Build.VERSION.SDK_INT >= 26) b.setChannelId(CHANNEL);
            manager.notify(ID, b.getNotification());
            posted = true;
            next = now + 500;
        } catch (RuntimeException ignored) {
            // Some TV builds omit the notification service.
        }
    }

    @android.annotation.TargetApi(26)
    private static void channel(NotificationManager manager) {
        manager.createNotificationChannel(new NotificationChannel(
                CHANNEL, "兼容版更新", NotificationManager.IMPORTANCE_LOW));
    }

    void clear() {
        try { manager().cancel(ID); } catch (RuntimeException ignored) { }
        posted = false;
    }
}
