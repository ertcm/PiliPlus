package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.drawable.GradientDrawable;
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
    private final TextView title, author, clock, state;
    private final Timeline bar, persistent;
    private final TextView time, viewers;
    private final Tv tv;
    private final boolean light;
    private final int progressColor;
    private long minute = -1;
    private boolean showTime, showProgress, showHeat;
    private int lastSecond = -1;
    private java.lang.ref.WeakReference<java.util.List<Comments.Row>> plotted;
    private int plottedDuration;
    private int previousQuality = -1;
    private boolean wasPlaying, wasSeeking;
    private String previousRetry;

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

    // Keep both scrims behind the comments. A translucent background on the
    // controls themselves would also fade the moving comments underneath.
    @SuppressWarnings("deprecation")
    private View shade(Context context, boolean top) {
        View view = new View(context);
        view.setBackgroundDrawable(new GradientDrawable(top ? GradientDrawable.Orientation.TOP_BOTTOM
                : GradientDrawable.Orientation.BOTTOM_TOP, new int[]{0xe5000000, 0x85000000, Color.TRANSPARENT}));
        addView(view, new LayoutParams(FILL, tv.px(top ? 190 : 202), top ? Gravity.TOP : Gravity.BOTTOM));
        return view;
    }

    private TextView caption(int size, boolean bold) {
        TextView label = tv.label("", size, Color.WHITE, bold);
        if (!light) label.setShadowLayer(tv.px(2), 0, 1, Color.BLACK);
        return label;
    }

    private static String timestamp(int ms) {
        String value = Video.time(Math.max(0, ms) / 1000);
        return value.length() == 4 ? "0" + value : value;
    }

    PlaybackHud(Context context, Tv tv, Preferences prefs) {
        super(context);
        this.tv = tv;
        light = prefs.light();
        // A light UI palette has a dark accent. Keep it readable over video.
        progressColor = tv.theme.onAccent == Color.WHITE
                ? Appearance.mix(tv.theme.accent, Color.WHITE, 48) : tv.theme.accent;
        View top = shade(context, true);
        View bottom = shade(context, false);
        comments = new Comments(context, tv, prefs);
        comments.setVisibility(android.view.View.INVISIBLE);
        addView(comments, FILL, FILL);
        controls = new LinearLayout(context) {
            @Override protected void onVisibilityChanged(View changed, int visibility) {
                super.onVisibilityChanged(changed, visibility);
                if (changed == this) {
                    top.setVisibility(visibility);
                    bottom.setVisibility(visibility);
                }
            }
        };
        controls.setOrientation(LinearLayout.VERTICAL);
        controls.setPadding(tv.px(44), tv.px(25), tv.px(44), tv.px(28));
        title = caption(25, true);
        title.setPadding(0, 0, tv.px(100), 0);
        author = caption(19, true);
        author.setTextColor(0xffefefef);
        controls.addView(title, FILL, tv.px(46));
        controls.addView(author, FILL, tv.px(38));
        controls.addView(new View(context), Tv.flex(true));
        bar = new Timeline(context);
        clock = caption(19, false);
        state = caption(16, false);
        state.setGravity(Gravity.RIGHT | Gravity.CENTER_VERTICAL);
        LinearLayout row = tv.line(false);
        row.addView(clock, WRAP, FILL);
        row.addView(state, Tv.flex(false));
        controls.addView(row, FILL, tv.px(36));
        controls.addView(bar, FILL, tv.px(58));
        addView(controls, FILL, FILL);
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
            bar.heat = total <= 0 || comments.rows().isEmpty() ? null :
                    PlaybackStats.histogram(comments.rows(),total,160);
        } else if (!showHeat) {
            plotted = null;
            bar.heat = null;
        }
        if (bar.track != video) {
            bar.track = video;
            String part = video.label();
            title.setText(video.title.isEmpty() ? part : video.title);
            boolean hasPart = !part.isEmpty() && !part.contentEquals(title.getText());
            author.setText(!hasPart ? video.author : video.author.isEmpty() ? part :
                    getResources().getString(R.string.playback_title, video.author, part));
        }
        if (clock.length() == 0 || bar.duration / 1000 != total / 1000 || bar.position / 1000 != position / 1000) {
            clock.setText(getResources().getString(R.string.playback_clock,
                    timestamp(position), timestamp(total)));
        }
        if (previousQuality != quality || wasPlaying != playing || wasSeeking != seeking ||
                !android.text.TextUtils.equals(previousRetry, retry)) {
            previousQuality = quality;
            wasPlaying = playing;
            wasSeeking = seeking;
            previousRetry = retry;
            state.setText((quality >= 64 ? "720P" : quality == 32 ? "480P" : "360P") +
                    (retry != null ? "     " + retry : seeking ? "     松开跳转" :
                            playing ? "     确认 暂停" : "     确认 播放") +
                    (retry == null ? "     左右 调整进度" : "") + "     菜单键 设置");
        }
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
        final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        int duration, position;
        boolean thin;
        int[] heat;
        private int[] rendered;
        private int plotWidth, plotHeight;
        private Path plot;
        SponsorBlock block;
        Video track;

        Timeline(Context context) { super(context); }

        private void drawHeat(Canvas canvas, int width, float top) {
            float step = (float) width / heat.length;
            paint.setColor((progressColor & 0xffffff) | 0x77000000);
            if (light) {
                for (int i = 0; i < heat.length; i++) {
                    if (heat[i] > 0) canvas.drawRect(i*step, top*(1-heat[i]/100f), (i+1)*step, top, paint);
                }
                return;
            }
            // The histogram is immutable. Reuse its outline as the playhead moves.
            if (rendered != heat || plotWidth != width || plotHeight != getHeight()) {
                rendered = heat;
                plotWidth = width;
                plotHeight = getHeight();
                if (plot == null) plot = new Path();
                plot.rewind();
                plot.moveTo(0, top);
                float prev = top;
                for (int i = 0; i < heat.length; i++) {
                    float y = top * (1 - heat[i] / 100f);
                    plot.quadTo(i * step, prev, (i + 0.5f) * step, (prev + y) / 2);
                    prev = y;
                }
                plot.quadTo(width, prev, width, top);
            }
            canvas.drawPath(plot, paint);
            paint.setColor(progressColor);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(tv.px(1.5f));
            canvas.drawPath(plot, paint);
            paint.setStyle(Paint.Style.FILL);
        }

        @Override protected void onDraw(Canvas canvas) {
            int width = getWidth();
            float center = getHeight() * (heat == null ? 0.42f : 0.82f);
            float top = thin ? 0 : center - tv.px(3);
            float bottom = thin ? getHeight() : center + tv.px(3);
            if (heat != null && heat.length > 0 && duration > 0) drawHeat(canvas, width, top);
            paint.setColor(thin ? tv.theme.muted : 0x66ffffff);
            canvas.drawRect(0, top, width, bottom, paint);
            if (duration <= 0) return;
            float scale = (float) width / duration;
            float played = Math.min(width, Math.max(0, position * scale));
            paint.setColor(thin ? tv.theme.accent : progressColor);
            canvas.drawRect(0, top, played, bottom, paint);
            if (thin) return;
            if (block != null) {
                for (SponsorBlock.Segment s : block.marks) {
                    if (block.mode(s) == SponsorBlock.OFF || !s.validFor(duration) || "full".equals(s.action)) continue;
                    paint.setColor(SponsorBlock.COLORS[s.category]);
                    canvas.drawRect(scale * s.start, top, Math.max(s.start * scale + 3, s.end * scale), bottom, paint);
                }
            }
            paint.setColor(Color.WHITE);
            float radius = tv.px(7);
            canvas.drawCircle(Math.max(radius, Math.min(width - radius, played)), center, radius, paint);
        }
    }
}
