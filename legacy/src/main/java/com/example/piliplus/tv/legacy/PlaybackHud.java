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
    private final Timeline bar;

    PlaybackHud(Context context, Tv tv, Preferences prefs) {
        super(context);
        comments = new Comments(context, tv, prefs);
        addView(comments, FILL, FILL);
        controls = tv.line(true);
        controls.setBackgroundColor(0xda171412);
        controls.setPadding(tv.px(44), tv.px(12), tv.px(44), tv.px(18));
        title = tv.label("", 27, TEXT, true);
        bar = new Timeline(context);
        clock = tv.label("", 20, PEACH, true);
        state = tv.label("", 20, TEXT, false);
        controls.addView(title, FILL, tv.px(40));
        controls.addView(bar, FILL, tv.px(25));
        LinearLayout row = tv.line(false);
        row.addView(state, Tv.flex(false));
        row.addView(clock, WRAP, FILL);
        controls.addView(row, FILL, tv.px(34));
        addView(controls, new LayoutParams(FILL, WRAP, Gravity.BOTTOM));
        prompt = tv.label("", 24, DARK, true);
        prompt.setVisibility(GONE);
        prompt.setPadding(tv.px(20), tv.px(10), tv.px(20), tv.px(10));
        tv.paint(prompt, PEACH, 12);
        LayoutParams lp = new LayoutParams(WRAP, WRAP, Gravity.END | Gravity.BOTTOM);
        lp.setMargins(0, 0, tv.px(44), tv.px(150));
        addView(prompt, lp);
        status = tv.label("", 26, TEXT, true);
        status.setMaxLines(4);
        status.setGravity(Gravity.CENTER);
        status.setPadding(tv.px(24), tv.px(14), tv.px(24), tv.px(14));
        tv.paint(status, 0xe51e1a17, 12);
        addView(status, new LayoutParams(WRAP, WRAP, Gravity.CENTER));
    }

    void update(Video video, int total, int position, int quality, boolean playing, boolean seeking,
                SponsorBlock block) {
        if (controls.getVisibility() != VISIBLE) return;
        if (bar.track != video) {
            bar.track = video;
            title.setText(video.label() + (video.author.length() > 0 ? "    ·    " + video.author : ""));
        }
        if (bar.duration == 0 || bar.duration / 1000 != total / 1000 || bar.position / 1000 != position / 1000) {
            clock.setText(Video.time(position / 1000) + " / " + Video.time(total / 1000));
        }
        String values = (quality >= 64 ? "720P" : quality == 32 ? "480P" : "360P") +
                (seeking ? "    松开跳转" : playing ? "    确定暂停" : "    确定播放") +
                "    左右快进退    上下 / 菜单键设置";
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

    private static final class Timeline extends View {
        final Paint paint = new Paint();
        int duration, position;
        SponsorBlock block;
        Video track;

        Timeline(Context context) { super(context); }

        @Override protected void onDraw(Canvas canvas) {
            int width = getWidth();
            float top = getHeight() * 0.32f, bottom = getHeight() - top;
            paint.setColor(0xff6d6158);
            canvas.drawRect(0, top, width, bottom, paint);
            if (duration <= 0) return;
            float scale = (float) width / duration;
            paint.setColor(PEACH);
            canvas.drawRect(0, top, position * scale, bottom, paint);
            if (block != null) {
                for (SponsorBlock.Segment s : block.marks) {
                    if (block.mode(s) == SponsorBlock.OFF || !s.validFor(duration) || "full".equals(s.action)) continue;
                    paint.setColor(SponsorBlock.COLORS[s.category]);
                    canvas.drawRect(scale * s.start, top, Math.max(s.start * scale + 3, s.end * scale), bottom, paint);
                }
            }
            paint.setColor(Color.WHITE);
            canvas.drawCircle(scale * position, getHeight() * 0.5f, getHeight() * 0.32f, paint);
        }
    }
}
