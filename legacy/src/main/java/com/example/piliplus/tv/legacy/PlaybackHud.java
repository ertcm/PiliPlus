package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import static com.example.piliplus.tv.legacy.Tv.*;

final class PlaybackHud extends FrameLayout {
    final TextView prompt, status;
    final LinearLayout controls;
    final Comments comments;
    private final TextView title, clock, state;
    private final Timeline bar, persistent;
    private final TextView time, viewers;
    private final Tv tv;
    private long minute = -1;
    private boolean showTime, showProgress, showHeat;
    private int lastSecond = -1;
    private java.lang.ref.WeakReference<java.util.List<Comments.Row>> plotted;
    private int plottedDuration;

    private TextView overlay(Tv tv, int gravity) {
        TextView text = tv.label("", 18, Color.WHITE, false);
        text.setShadowLayer(tv.px(3), 1, 1, Color.BLACK);
        LayoutParams lp = new LayoutParams(WRAP,WRAP,gravity);
        lp.setMargins(tv.px(27),tv.px(16),tv.px(27),tv.px(15));
        addView(text,lp);
        return text;
    }

    void configure(Preferences prefs) {
        showTime = prefs.option("systemClock",0) == 1;
        showProgress = prefs.option("thinProgress",0) == 1;
        showHeat = prefs.option("commentHeat",0) == 1;
        time.setVisibility(showTime ? VISIBLE : GONE);
        if (!showProgress) persistent.setVisibility(GONE);
        minute = lastSecond = -1;
    }

    void viewers(String value) {
        viewers.setText(value.isEmpty() ? "" : value + " 人正在看");
        viewers.setVisibility(value.isEmpty() ? GONE : VISIBLE);
    }

    PlaybackHud(Context context, Tv tv, Preferences prefs) {
        super(context);
        this.tv = tv;
        comments = new Comments(context, tv, prefs);
        comments.setVisibility(android.view.View.INVISIBLE);
        addView(comments, FILL, FILL);
        controls = tv.line(true);
        controls.setBackgroundColor((tv.theme.panel & 0xffffff) | 0xe5000000);
        controls.setPadding(tv.px(44), tv.px(12), tv.px(44), tv.px(18));
        title = tv.label("", 27, tv.theme.text, true);
        bar = new Timeline(context);
        clock = tv.label("", 20, tv.theme.accent, true);
        state = tv.label("", 20, tv.theme.text, false);
        controls.addView(title, FILL, tv.px(40));
        controls.addView(bar, FILL, tv.px(25));
        LinearLayout row = tv.line(false);
        row.addView(state, Tv.flex(false));
        row.addView(clock, WRAP, FILL);
        controls.addView(row, FILL, tv.px(34));
        addView(controls, new LayoutParams(FILL, WRAP, Gravity.BOTTOM));
        persistent = new Timeline(context);
        persistent.thin = true;
        persistent.setVisibility(GONE);
        addView(persistent,new LayoutParams(FILL,tv.px(3),Gravity.BOTTOM));
        time = overlay(tv,Gravity.TOP | Gravity.END);
        viewers = overlay(tv,Gravity.BOTTOM | Gravity.START);
        viewers("");
        configure(prefs);
        prompt = tv.label("", 24, tv.theme.onAccent, true);
        prompt.setVisibility(GONE);
        prompt.setPadding(tv.px(20), tv.px(10), tv.px(20), tv.px(10));
        tv.paint(prompt, tv.theme.accent, 12);
        LayoutParams lp = new LayoutParams(WRAP, WRAP, Gravity.END | Gravity.BOTTOM);
        lp.setMargins(0, 0, tv.px(44), tv.px(150));
        addView(prompt, lp);
        status = tv.label("", 26, tv.theme.text, true);
        status.setMaxLines(4);
        status.setGravity(Gravity.CENTER);
        status.setPadding(tv.px(24), tv.px(14), tv.px(24), tv.px(14));
        tv.paint(status, (tv.theme.panel & 0xffffff) | 0xe5000000, 12);
        addView(status, new LayoutParams(WRAP, WRAP, Gravity.CENTER));
    }

    void update(Video video, int total, int position, int quality, boolean playing, boolean seeking,
                SponsorBlock block, String retry) {
        boolean expanded = controls.getVisibility() == VISIBLE;
        if (showTime) {
            long now = System.currentTimeMillis()/60000L;
            if (minute != now) {
                minute = now;
                time.setText(android.text.format.DateFormat.format("HH:mm",System.currentTimeMillis()));
            }
        }
        int margin = tv.px(expanded ? 140 : 15);
        LayoutParams lp = (LayoutParams)viewers.getLayoutParams();
        if (lp.bottomMargin != margin) {
            lp.bottomMargin = margin;
            viewers.setLayoutParams(lp);
        }
        boolean thin = showProgress && !expanded && total > 0;
        persistent.setVisibility(thin ? VISIBLE : GONE);
        if (thin && (lastSecond != position/1000 || persistent.duration != total)) {
            lastSecond = position/1000;
            persistent.duration = total;
            persistent.position = position;
            persistent.invalidate();
        }
        if (!expanded) return;
        if (showHeat && (plotted == null || plotted.get() != comments.rows() || plottedDuration != total)) {
            plotted = new java.lang.ref.WeakReference<>(comments.rows());
            plottedDuration = total;
            bar.heat = PlaybackStats.histogram(comments.rows(),total,160);
        } else if (!showHeat) {
            plotted = null;
            bar.heat = null;
        }
        if (bar.track != video) {
            bar.track = video;
            title.setText(video.author.isEmpty()?video.label():
                    getResources().getString(R.string.playback_title,video.label(),video.author));
        }
        if (bar.duration == 0 || bar.duration / 1000 != total / 1000 || bar.position / 1000 != position / 1000) {
            clock.setText(getResources().getString(R.string.playback_clock,
                    Video.time(position/1000),Video.time(total/1000)));
        }
        String values = (quality >= 64 ? "720P" : quality == 32 ? "480P" : "360P") +
                (retry!=null ? "    "+retry : seeking ? "    松开跳转" : playing ? "    确定暂停" : "    确定播放") +
                (retry!=null ? "    菜单键设置" : "    左右快进退    菜单键设置");
        if (!values.contentEquals(state.getText())) state.setText(values);
        bar.block = block;
        bar.duration = total;
        bar.position = position;
        bar.invalidate();
    }

    void message(String value) {
        status.setText(value);
        status.setVisibility(value == null ? GONE : VISIBLE);
    }

    private final class Timeline extends View {
        final Paint paint = new Paint();
        int duration, position;
        boolean thin;
        int[] heat;
        SponsorBlock block;
        Video track;

        Timeline(Context context) { super(context); }

        @Override protected void onDraw(Canvas canvas) {
            int width = getWidth();
            float top = getHeight() * 0.32f, bottom = getHeight() - top;
            if (thin) { top = 0; bottom = getHeight(); }
            if (heat != null) {
                top = getHeight() * 0.74f;
                bottom = getHeight();
                float step = (float) width / heat.length;
                paint.setColor((tv.theme.accent & 0xffffff) | 0x99000000);
                for (int i = 0; i < heat.length; i++)
                    canvas.drawRect(i*step,top*(1-heat[i]/100f),(i+1)*step,top,paint);
            }
            paint.setColor(tv.theme.muted);
            canvas.drawRect(0, top, width, bottom, paint);
            if (duration <= 0) return;
            float scale = (float) width / duration;
            paint.setColor(tv.theme.accent);
            canvas.drawRect(0, top, position * scale, bottom, paint);
            if (thin) return;
            if (block != null) {
                for (SponsorBlock.Segment s : block.marks) {
                    if (block.mode(s) == SponsorBlock.OFF || !s.validFor(duration) || "full".equals(s.action)) continue;
                    paint.setColor(SponsorBlock.COLORS[s.category]);
                    canvas.drawRect(scale * s.start, top, Math.max(s.start * scale + 3, s.end * scale), bottom, paint);
                }
            }
            paint.setColor(Color.WHITE);
            canvas.drawCircle(scale * position, (top+bottom)/2, Math.min(getHeight()*0.32f, getHeight()-top), paint);
        }
    }
}
