package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapShader;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.drawable.BitmapDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

import static com.example.piliplus.tv.legacy.Tv.*;

/** One bitmap, one text layout. Switching stories does not rebuild the shelf. */
final class FeaturedPanel extends LinearLayout {
    private final Covers covers;
    private final Art art;
    private final TextView position, headline, meta, prompt;
    private final Preferences prefs;
    private final int metaWidth;
    private final SimpleDateFormat date = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
    private Video shown;
    private boolean paused;

    FeaturedPanel(Context context, Tv tv, Preferences prefs, Runnable open, Runnable more) {
        super(context);
        this.prefs = prefs;
        covers = new Covers(context, prefs, true);
        Appearance a = tv.theme;
        setOrientation(VERTICAL);
        setPadding(tv.px(8), tv.px(2), tv.px(8), 0);
        FrameLayout banner = new FrameLayout(context);
        banner.setOnClickListener(v -> open.run());
        banner.setOnLongClickListener(v -> { more.run(); return true; });
        banner.setFocusable(false);
        art = new Art(context, tv);
        banner.addView(art, FILL, FILL);
        LinearLayout copy = tv.line(true);
        copy.setGravity(Gravity.CENTER_VERTICAL);
        copy.setPadding(tv.px(36), 0, 0, 0);
        LinearLayout eyebrow = tv.line(false);
        eyebrow.addView(new Mark(context, tv, true), tv.px(30), FILL);
        eyebrow.addView(tv.label("今日精选", 19, a.accent, true), WRAP, FILL);
        position = tv.label("", 15, a.muted, true);
        position.setPadding(tv.px(18), 0, 0, 0);
        eyebrow.addView(position, WRAP, FILL);
        copy.addView(eyebrow, FILL, tv.px(34));
        headline = tv.label("", a.font > 1 ? 31 : 34, a.text, true);
        headline.setMaxLines(2);
        headline.setIncludeFontPadding(false);
        headline.setPadding(0, tv.px(11), 0, tv.px(8));
        copy.addView(headline, FILL, WRAP);
        meta = tv.label("", 17, a.muted, false);
        metaWidth = tv.px(502);
        copy.addView(meta, FILL, tv.px(32));
        LinearLayout actions = tv.line(false);
        actions.setPadding(0, tv.px(18), 0, 0);
        LinearLayout button = tv.line(false);
        button.setPadding(tv.px(25), 0, tv.px(24), 0);
        tv.paint(button, a.accent, 26);
        button.addView(new Mark(context, tv, false), tv.px(26), FILL);
        prompt = tv.label("", 19, a.onAccent, true);
        button.addView(prompt, WRAP, FILL);
        actions.addView(button, WRAP, FILL);
        TextView hint = tv.label("长按确认 更多", 16, a.muted, false);
        hint.setPadding(tv.px(22), 0, 0, 0);
        actions.addView(hint, WRAP, FILL);
        copy.addView(actions, FILL, tv.px(69));
        banner.addView(copy, tv.px(540), FILL);
        addView(banner, Tv.flex(true));
        LinearLayout sub = tv.line(false);
        sub.setPadding(0, tv.px(6), 0, 0);
        sub.addView(tv.label("为你推荐", 24, a.text, true), Tv.flex(false));
        sub.addView(tv.label("左右切换精选    ·    下键浏览视频", 16, a.muted, false), WRAP, FILL);
        addView(sub, FILL, tv.px(62));
    }

    void display(Video video, int index, boolean focused) {
        if (video == null) {
            if (shown != null) discard();
            setVisibility(GONE);
            return;
        }
        setVisibility(VISIBLE);
        prompt.setText(prefs.option("direct", 0) == 1 ? "立即播放" : "查看详情");
        if (shown != video) {
            shown = video;
            headline.setText(video.title);
            StringBuilder line = new StringBuilder();
            if (video.published > 0) append(line, date.format(new Date(video.published * 1000)));
            if (video.views >= 0) append(line, video.viewCount() + " 播放");
            if (video.duration > 0) append(line, Video.time(video.duration));
            if (!video.author.isEmpty()) {
                if (line.length() > 0) line.insert(0, "    ");
                float space = metaWidth - meta.getPaint().measureText(line.toString());
                line.insert(0, android.text.TextUtils.ellipsize(video.author,meta.getPaint(),
                        Math.max(0f,space),android.text.TextUtils.TruncateAt.END));
            }
            meta.setText(line.toString());
            position.setText(String.format(Locale.US, "%02d  /  %02d", index + 1, HomeSections.FEATURED));
            if (!paused) {
                covers.reset();
                covers.show(art, video.image, Shelf.RECOMMEND, index);
            }
        }
        art.selection(index, focused);
    }

    private static void append(StringBuilder line, String item) {
        if (!item.isEmpty()) {
            if (line.length() > 0) line.append("    ");
            line.append(item);
        }
    }

    void discard() {
        covers.reset();
        art.setImageDrawable(null);
        shown = null;
    }

    void pause(boolean trim) {
        paused = true;
        covers.reset();
        if (trim) { discard(); covers.trim(); }
    }
    void resume() { if (paused) shown = null; paused = false; }
    void trim() { covers.trim(); }
    void close() { covers.close(); }

    /** Draw the bitmap with rounded corners even on pre-Lollipop hardware.
     * No offscreen layer, full-page bitmap or clipPath is needed. */
    private static final class Art extends ImageView {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        private final RectF bounds = new RectF(), dot = new RectF();
        private final Matrix transform = new Matrix();
        private final Appearance colors;
        private final float scale, radius;
        private final int base;
        private Shader fade, shade, photo;
        private int index;
        private boolean focused;

        Art(Context context, Tv tv) {
            super(context);
            colors = tv.theme;
            base = colors.bg == 0xff000000 ? colors.panel :
                    Appearance.mix(colors.panel, colors.accent, 10);
            scale = tv.px(100) / 100f;
            radius = 25 * scale;
        }

        void selection(int i, boolean focus) {
            if (i != index || focus != focused) {
                focused = focus;
                index = i;
                invalidate();
            }
        }

        @Override public void setImageDrawable(android.graphics.drawable.Drawable drawable) {
            super.setImageDrawable(drawable);
            if (transform != null) prepare();
            invalidate();
        }

        @Override protected void onSizeChanged(int w, int h, int oldw, int oldh) {
            super.onSizeChanged(w,h,oldw,oldh);
            if (w <= 0 || h <= 0) return;
            bounds.set(scale,scale,w-scale,h-scale);
            prepare();
            fade = new LinearGradient(w*.38f,0,w*.69f,0,
                    new int[]{base, (base & 0xffffff) | 0xde000000, base & 0xffffff},
                    new float[]{0,.32f,1}, Shader.TileMode.CLAMP);
            shade = new LinearGradient(0,h*.47f,0,h,colors.bg & 0xffffff,
                    (colors.bg & 0xffffff) | 0x9e000000, Shader.TileMode.CLAMP);
        }

        private void prepare() {
            photo = null;
            if (!bounds.isEmpty() && getDrawable() instanceof BitmapDrawable) {
                Bitmap bitmap = ((BitmapDrawable)getDrawable()).getBitmap();
                if (bitmap != null && !bitmap.isRecycled()) {
                    float w = getWidth() * .63f, h = getHeight();
                    float factor = Math.max(w / bitmap.getWidth(), h / bitmap.getHeight());
                    transform.setScale(factor, factor);
                    transform.postTranslate(getWidth() - (w + bitmap.getWidth()*factor) / 2,
                            (h - bitmap.getHeight()*factor) / 2);
                    photo = new BitmapShader(bitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP);
                    photo.setLocalMatrix(transform);
                }
            }
        }

        @Override protected void onDraw(Canvas c) {
            paint.setStyle(Paint.Style.FILL);
            paint.setShader(photo);
            paint.setColor(base);
            c.drawRoundRect(bounds,radius,radius,paint);
            paint.setShader(fade);
            c.drawRoundRect(bounds,radius,radius,paint);
            paint.setShader(shade);
            c.drawRoundRect(bounds,radius,radius,paint);
            paint.setShader(null);
            if (focused) {
                paint.setColor(colors.accent);
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(2.5f * scale);
                c.drawRoundRect(bounds,radius,radius,paint);
                paint.setStyle(Paint.Style.FILL);
            }
            float x = getWidth()-139*scale, y = getHeight()-39*scale;
            for (int i=0; i<HomeSections.FEATURED; i++) {
                float w = (i==index ? 30 : 9)*scale;
                dot.set(x,y-4*scale,x+w,y+4*scale);
                paint.setColor(i==index ? colors.accent : 0xaaffffff);
                c.drawRoundRect(dot,4*scale,4*scale,paint);
                x += w + 10*scale;
            }
        }
    }

    private static final class Mark extends View {
        final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Path path = new Path();
        final float scale;

        Mark(Context context, Tv tv, boolean star) {
            super(context);
            scale = tv.px(100) / 100f;
            paint.setColor(star ? tv.theme.accent : tv.theme.onAccent);
            if (star) {
                sparkle(8,0,7);
                sparkle(17,-7,3);
                sparkle(17,6,3);
            } else {
                path.moveTo(3,-8); path.lineTo(16,0); path.lineTo(3,8); path.close();
            }
        }
        void sparkle(float x,float y,float r) {
            path.moveTo(x,y-r);
            path.quadTo(x,y,x+r,y); path.quadTo(x,y,x,y+r);
            path.quadTo(x,y,x-r,y); path.quadTo(x,y,x,y-r);
            path.close();
        }
        @Override protected void onDraw(Canvas c) {
            c.translate(0, getHeight() / 2f);
            c.scale(scale,scale);
            c.drawPath(path, paint);
        }
    }
}
