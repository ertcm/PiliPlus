package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapShader;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.util.DisplayMetrics;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;

import static com.example.piliplus.tv.legacy.Tv.*;

/** One or two rows, reusing the same cards as the user pages. */
final class VideoGrid extends LinearLayout {
    private final Tv tv;
    private final SimpleDateFormat date = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
    private final Card[] cards;
    final int columns;
    int capacity;
    final Covers covers;
    private int first, offset, boundCapacity;
    private Shelf bound;
    private boolean paused;

    static final class Tile {
        final String title, subtitle, image, badge;

        Tile(String title, String subtitle, String image, String badge) {
            this.title = title == null ? "" : title;
            this.subtitle = subtitle == null ? "" : subtitle;
            this.image = image == null ? "" : image.trim();
            this.badge = badge == null ? "" : badge;
        }

        boolean sameAs(Tile other) {
            return this == other || other != null && title.equals(other.title)
                    && subtitle.equals(other.subtitle) && image.equals(other.image)
                    && badge.equals(other.badge);
        }
    }

    VideoGrid(Context host, Tv tv, Preferences prefs, Tv.Choice open) {
        super(host);
        this.tv = tv;
        DisplayMetrics screen = getResources().getDisplayMetrics();
        columns = screen.widthPixels * 2 < screen.heightPixels * 3 ? 3 : 4;
        capacity = columns * 2;
        covers = new Covers(host, prefs);
        cards = new Card[capacity];
        setOrientation(VERTICAL);
        for (int row = 0; row < 2; row++) {
            LinearLayout line = tv.line(false);
            line.setClipChildren(false);
            addView(line, Tv.flex(true));
            for (int x = 0; x < columns; x++) {
                int i = row * columns + x;
                Card card = cards[i] = new Card();
                LayoutParams lp = Tv.flex(false);
                lp.setMargins(tv.px(8), tv.px(5), tv.px(8), tv.px(5));
                line.addView(card.box, lp);
                card.box.setOnClickListener(v -> open.pick(first + i));
                card.box.setFocusable(false);
            }
        }
    }

    void window(int start, boolean oneRow) {
        offset = Math.max(0, start);
        capacity = columns * (oneRow ? 1 : 2);
        getChildAt(1).setVisibility(oneRow ? GONE : VISIBLE);
    }

    int first() { return first; }

    /** Live rooms and bangumi share the two-row layout, without video history or disk slots. */
    void tiles(List<Tile> items, int selection, boolean focus) {
        window(0, false);
        int selected = selection >= 0 && selection < items.size() ? selection : -1;
        int start = Math.max(0, selected) / capacity * capacity;
        boolean pageChanged = bound != null || boundCapacity != capacity || first != start;
        if (pageChanged) {
            covers.reset();
            bound = null;
            boundCapacity = capacity;
            first = start;
        }
        for (int i = 0; i < capacity; i++) {
            Card card = cards[i];
            int index = first + i;
            if (index >= items.size()) {
                if (card.box.getVisibility() == VISIBLE) card.hide();
                continue;
            }
            Tile tile = items.get(index);
            // Callers may rebuild a list on every arrow press. Compare only visible tiles.
            if (pageChanged || !tile.sameAs(card.tile)) card.showTile(tile);
            card.highlight(focus && selected == index);
        }
    }

    private int pageStart(Shelf shelf) {
        return offset + Math.max(0, shelf.selected - offset) / capacity * capacity;
    }

    // Cancel thumbnail work once playback covers the shelf. On a Dalvik heap
    // even the six visible bitmaps compete with the player's frame buffers.
    void pause(boolean trim) {
        paused = true;
        covers.reset();
        if (trim) {
            covers.trim();
            for (Card card : cards) card.image.setImageDrawable(null);
        }
    }

    boolean resume() {
        boolean redraw = paused;
        paused = false;
        // Restart canceled tile requests even if the same page was rebound while paused.
        if (redraw && bound == null) boundCapacity = 0;
        return redraw;
    }

    void bind(Shelf shelf, boolean focus) {
        first = pageStart(shelf);
        bound = shelf;
        boundCapacity = capacity;
        covers.reset();
        for (int i = 0; i < cards.length; i++) {
            Card card = cards[i];
            if (i >= capacity || first + i >= shelf.items.size()) {
                card.hide();
                continue;
            }
            card.clearTile();
            card.box.setVisibility(VISIBLE);
            Video v = shelf.items.get(first + i);
            card.title.setText(v.title);
            String stamp = v.published <= 0 ? "" : date.format(new Date(v.published * 1000));
            String who = v.author.isEmpty() ? "" : v.author;
            card.author.setText(who);
            card.published.setText(stamp);
            String time = v.duration <= 0 ? "" : Video.time(v.duration);
            if (time.length()==4) time="0"+time;
            card.image.progress = 0;
            if (shelf.type == Shelf.HISTORY) {
                String elapsed = Video.time(v.position / 1000);
                time = (v.part.isEmpty() ? "" : "P" + v.page + "   ") +
                        (v.position > 0 ? elapsed + (time.isEmpty() ? "" : " / " + time) : "已看完");
                card.image.progress = v.position <= 0 ? 1f : v.duration <= 0 ? 0f
                        : (float) Math.min(1, v.position / (v.duration * 1000.0));
            }
            card.image.invalidate();
            card.time.setText(time);
            card.time.setVisibility(time.isEmpty() ? GONE : VISIBLE);
            String count = v.viewCount();
            card.metric.setCount(count);
            card.rank.setVisibility(shelf.type == Shelf.RANK ? VISIBLE : GONE);
            card.rank.setText(String.valueOf(first + i + 1));
            card.box.setContentDescription(v.title + "，" + who + "，" + stamp +
                    (count.isEmpty() ? "" : "，播放量 " + count));
            if (!paused) covers.show(card.image, v.image, shelf.type, first + i);
        }
        select(shelf, focus);
    }

    void select(Shelf shelf, boolean focus) {
        if (bound != shelf || boundCapacity != capacity || pageStart(shelf) != first) {
            bind(shelf, focus);
            return;
        }
        for (int i = 0; i < capacity; i++)
            cards[i].highlight(focus && first + i == shelf.selected);
    }

    private final class Card {
        final Thumbnail image = new Thumbnail();
        final FrameLayout art = new FrameLayout(getContext());
        final TextView title = tv.label("", 19, tv.theme.text, true);
        final TextView author = tv.label("", 16, tv.theme.muted, false);
        final TextView published = tv.label("", 15, tv.theme.muted, false);
        final TextView time = tv.label("", 15, Color.WHITE, false);
        final PlayMetric metric = new PlayMetric();
        final TextView rank = tv.label("", 18, tv.theme.onAccent, true);
        final int captionHeight = tv.px(26 * tv.theme.font);
        final LinearLayout box = new LinearLayout(VideoGrid.this.getContext()) {
            private int titleLines;

            @Override protected void onMeasure(int widthSpec, int heightSpec) {
                // Reserve metadata even with enlarged fonts and a featured row.
                int ideal = MeasureSpec.getSize(widthSpec) * 9 / 16;
                int available = MeasureSpec.getSize(heightSpec) - captionHeight - tv.px(13);
                int lineHeight = title.getLineHeight();
                // A few pixels of extra center crop are preferable to losing a title line.
                int lines = available >= ideal - tv.px(10) + 2 * lineHeight ? 2 : 1;
                if (titleLines != lines) title.setMaxLines(titleLines = lines);
                art.getLayoutParams().height = Math.max(tv.px(36),
                        Math.min(ideal, available - lines * lineHeight));
                super.onMeasure(widthSpec, heightSpec);
            }
        };
        Boolean focused;
        Tile tile;
        TextView placeholder;

        Card() {
            int inset = tv.px(11);
            box.setOrientation(VERTICAL);
            box.setClipChildren(false);
            image.setScaleType(ImageView.ScaleType.CENTER_CROP);
            art.addView(image, FILL, FILL);
            FrameLayout.LayoutParams badge = new FrameLayout.LayoutParams(FILL, WRAP, Gravity.BOTTOM);
            badge.setMargins(inset, 0, inset, inset);
            LinearLayout metrics = tv.line(false);
            metrics.addView(metric, new LayoutParams(0, tv.px(21 * tv.theme.font), 1f));
            time.setShadowLayer(tv.px(2), 0, 1, 0xb0000000);
            metrics.addView(time, WRAP, WRAP);
            art.addView(metrics, badge);
            FrameLayout.LayoutParams number = new FrameLayout.LayoutParams(tv.px(42), tv.px(34),
                    Gravity.START | Gravity.TOP);
            number.setMargins(inset, inset, 0, 0);
            rank.setGravity(Gravity.CENTER);
            tv.paint(rank, tv.theme.accent, 6);
            art.addView(rank, number);
            box.addView(art, FILL, tv.px(152));
            title.setIncludeFontPadding(false);
            title.setPadding(0, tv.px(9), 0, 0);
            box.addView(title, FILL, WRAP);
            LinearLayout byline = tv.line(false);
            author.setPadding(0, 0, tv.px(6), 0);
            byline.addView(author, Tv.flex(false));
            byline.addView(published, WRAP, FILL);
            box.addView(byline, FILL, captionHeight);
        }

        void hide() {
            box.setVisibility(INVISIBLE);
            clearTile();
            image.setTag(null);
            image.setImageDrawable(null);
        }

        void clearTile() {
            if (tile == null) return;
            tile = null;
            if (placeholder != null) placeholder.setVisibility(GONE);
            image.placeholder = false;
        }

        void showTile(Tile value) {
            tile = value;
            box.setVisibility(VISIBLE);
            title.setText(value.title);
            author.setText(value.subtitle);
            published.setText("");
            metric.setCount("");
            rank.setVisibility(GONE);
            time.setText(value.badge);
            time.setVisibility(value.badge.isEmpty() ? GONE : VISIBLE);
            image.progress = 0;
            image.placeholder = value.image.isEmpty();
            if (image.placeholder) {
                if (placeholder == null) {
                    placeholder = tv.label("", 22, tv.theme.accent, true);
                    placeholder.setGravity(Gravity.CENTER);
                    int inset = tv.px(18);
                    placeholder.setPadding(inset, 0, inset, 0);
                    art.addView(placeholder, 1, new FrameLayout.LayoutParams(FILL, WRAP, Gravity.CENTER));
                }
                placeholder.setText(value.title);
                placeholder.setVisibility(VISIBLE);
            } else if (placeholder != null) placeholder.setVisibility(GONE);
            if (!paused) covers.show(image, value.image, -1, -1);
            else {
                image.setTag(null);
                image.setImageDrawable(null);
            }
            image.invalidate();
            box.setContentDescription(value.title + "，" + value.subtitle + "，" + value.badge);
        }

        void highlight(boolean selected) {
            if (focused != null && focused == selected) return;
            focused = selected;
            image.highlight = selected;
            image.invalidate();
            title.setTextColor(selected ? tv.theme.accent : tv.theme.text);
            // Scale the whole card inside the row's gutter. Scaling only the
            // frame cuts its ring off on Android 4/5 despite setClipChildren.
            box.setScaleX(selected ? 1.035f : 1f);
            box.setScaleY(selected ? 1.035f : 1f);
        }
    }

    /** The duration always gets first claim on width, including long multi-part histories. */
    private final class PlayMetric extends View {
        private final Paint ink = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF frame;
        private final Path play = new Path();
        private final float size = tv.px(15 * tv.theme.font);
        private String count = "";
        private float textWidth;

        PlayMetric() {
            super(VideoGrid.this.getContext());
            ink.setTextSize(size);
            ink.setColor(Color.WHITE);
            ink.setStrokeWidth(size * .1f);
            frame = new RectF(size * .06f, -size * .37f, size * 1.08f, size * .37f);
            play.moveTo(size * .46f, -size * .2f);
            play.lineTo(size * .76f, 0);
            play.lineTo(size * .46f, size * .2f);
            play.close();
        }

        void setCount(String value) {
            if (value.equals(count)) return;
            count = value;
            textWidth = ink.measureText(count);
            invalidate();
        }

        @Override protected void onDraw(Canvas canvas) {
            if (count.isEmpty() || getWidth() < textWidth + size * 1.9f) return;
            int saved = canvas.save();
            canvas.translate(0, getHeight() / 2f);
            ink.setStyle(Paint.Style.STROKE);
            canvas.drawRoundRect(frame, size * .12f, size * .12f, ink);
            ink.setStyle(Paint.Style.FILL);
            canvas.drawPath(play, ink);
            canvas.drawText(count, size * 1.5f, -(ink.ascent() + ink.descent()) / 2, ink);
            canvas.restoreToCount(saved);
        }
    }

    // BitmapShader crops and rounds in one draw on API 14, no bitmap copies
    // or clipPath software layers. Focus changes reuse the decoded cover.
    private final class Thumbnail extends ImageView {
        final Paint photo = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        final Paint shade = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Paint accent = new Paint(Paint.ANTI_ALIAS_FLAG);
        final RectF bounds = new RectF(), ring = new RectF();
        final float radius = tv.px(15), stroke = tv.px(4);
        float progress;
        boolean highlight, placeholder;

        Thumbnail() {
            super(VideoGrid.this.getContext());
            accent.setColor(tv.theme.accent);
            accent.setStrokeWidth(stroke);
        }

        @Override public void setImageDrawable(Drawable drawable) {
            super.setImageDrawable(drawable);
            if (photo != null) prepare();
        }

        private void prepare() {
            Drawable drawable = getDrawable();
            if (!(drawable instanceof BitmapDrawable) || bounds.isEmpty()) {
                photo.setShader(null);
                photo.setColor(placeholder ? tv.theme.selector : tv.theme.surface);
                return;
            }
            Bitmap b = ((BitmapDrawable) drawable).getBitmap();
            if (b == null) { photo.setShader(null); return; }
            BitmapShader shader = new BitmapShader(b, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP);
            float k = Math.max(bounds.width() / b.getWidth(), bounds.height() / b.getHeight());
            Matrix m = new Matrix();
            m.setScale(k, k);
            m.postTranslate((bounds.width() - k * b.getWidth()) / 2,
                    (bounds.height() - k * b.getHeight()) / 2);
            shader.setLocalMatrix(m);
            photo.setAlpha(255);
            photo.setShader(shader);
        }

        @Override protected void onSizeChanged(int w, int h, int oldW, int oldH) {
            super.onSizeChanged(w, h, oldW, oldH);
            bounds.set(0, 0, w, h);
            ring.set(bounds);
            ring.inset(stroke / 2, stroke / 2);
            if (h > 0) shade.setShader(new LinearGradient(0, h * .57f, 0, h,
                    Color.TRANSPARENT, 0xb8000000, Shader.TileMode.CLAMP));
            prepare();
        }

        @Override protected void onDraw(Canvas canvas) {
            canvas.drawRoundRect(bounds, radius, radius, photo);
            canvas.drawRoundRect(bounds, radius, radius, shade);
            if (progress > 0) {
                int save = canvas.save();
                canvas.clipRect(0, getHeight() - tv.px(5), getWidth() * progress, getHeight());
                accent.setStyle(Paint.Style.FILL);
                canvas.drawRoundRect(bounds, radius, radius, accent);
                canvas.restoreToCount(save);
            }
            if (highlight) {
                accent.setStyle(Paint.Style.STROKE);
                float r = radius - stroke / 2;
                canvas.drawRoundRect(ring, r, r, accent);
            }
        }
    }
}
