package com.example.piliplus.tv.legacy;

import android.content.Context;
import android.graphics.Color;
import android.view.Gravity;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

import static com.example.piliplus.tv.legacy.Tv.*;

/** Two rows with no offscreen views or focus-following animations. */
final class VideoGrid extends LinearLayout {
    private final Tv tv;
    private final SimpleDateFormat date = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
    private final Card[] cards;
    final int columns, capacity;
    final Covers covers;
    private int first;
    private boolean paused;

    VideoGrid(Context host, Tv tv, Preferences prefs, Tv.Choice open) {
        super(host);
        this.tv = tv;
        columns = prefs.light() || getResources().getDisplayMetrics().widthPixels < 1000 ? 3 : 4;
        capacity = columns * 2;
        covers = new Covers(host, prefs);
        cards = new Card[capacity];
        setOrientation(VERTICAL);
        for (int row = 0; row < 2; row++) {
            LinearLayout line = tv.line(false);
            addView(line, Tv.flex(true));
            for (int x = 0; x < columns; x++) {
                int i = row * columns + x;
                Card card = cards[i] = new Card();
                LayoutParams lp = Tv.flex(false);
                lp.setMargins(tv.px(6), tv.px(5), tv.px(6), tv.px(5));
                line.addView(card.box, lp);
                card.box.setOnClickListener(v -> open.pick(first + i));
                card.box.setFocusable(false);
                card.box.setFocusable(false);
            }
        }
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
        return redraw;
    }

    void bind(Shelf shelf, boolean focus) {
        first = shelf.selected / capacity * capacity;
        covers.reset();
        for (int i = 0; i < capacity; i++) {
            Card card = cards[i];
            if (first + i >= shelf.items.size()) {
                card.box.setVisibility(INVISIBLE);
                card.image.setImageDrawable(null);
                continue;
            }
            card.box.setVisibility(VISIBLE);
            Video v = shelf.items.get(first + i);
            card.title.setText(v.title);
            String stamp = v.published <= 0 ? "" : date.format(new Date(v.published * 1000));
            String who = v.author.isEmpty() ? "" : v.author;
            card.author.setText(who);
            card.published.setText(stamp);
            String time = v.duration <= 0 ? "" : Video.time(v.duration);
            if (shelf.type == Shelf.HISTORY)
                time = (v.part.isEmpty() ? "" : "P" + v.page + "   ") +
                        (v.position > 0 ? Video.time(v.position / 1000) + " / " + time : "已看完");
            card.time.setText(time);
            card.time.setVisibility(time.isEmpty() ? GONE : VISIBLE);
            card.rank.setVisibility(shelf.type == Shelf.RANK ? VISIBLE : GONE);
            card.rank.setText(String.valueOf(first + i + 1));
            card.box.setContentDescription(v.title + "，" + who + "，" + stamp);
            if (!paused) covers.show(card.image, v.image, shelf.type, first == 0 ? i : -1);
        }
        select(shelf, focus);
    }

    void select(Shelf shelf, boolean focus) {
        if (shelf.selected / capacity * capacity != first) {
            bind(shelf, focus);
            return;
        }
        for (int i = 0; i < capacity; i++)
            cards[i].highlight(focus && first + i == shelf.selected);
    }

    private final class Card {
        final LinearLayout box = tv.line(true);
        final ImageView image = new ImageView(getContext());
        final TextView title = tv.label("", 23, tv.theme.text, true);
        final TextView author = tv.label("", 18, tv.theme.muted, false);
        final TextView published = tv.label("", 17, tv.theme.muted, false);
        final TextView time = tv.label("", 18, Color.WHITE, false);
        final TextView rank = tv.label("", 21, tv.theme.onAccent, true);
        Boolean focused;

        Card() {
            int edge = tv.px(4), inset = tv.px(10);
            box.setPadding(edge, edge, edge, edge);
            FrameLayout art = new FrameLayout(getContext());
            art.setBackgroundColor(tv.theme.surface);
            TextView placeholder = tv.label("PiliPlus", 24, 0xff7f7269, true);
            placeholder.setGravity(Gravity.CENTER);
            art.addView(placeholder, FILL, FILL);
            image.setScaleType(ImageView.ScaleType.CENTER_CROP);
            art.addView(image, FILL, FILL);
            FrameLayout.LayoutParams badge = new FrameLayout.LayoutParams(WRAP, WRAP,
                    Gravity.END | Gravity.BOTTOM);
            badge.setMargins(0, 0, inset, inset);
            time.setPadding(tv.px(7), tv.px(2), tv.px(7), tv.px(2));
            tv.paint(time, 0xd0151413, 5);
            art.addView(time, badge);
            FrameLayout.LayoutParams number = new FrameLayout.LayoutParams(tv.px(42), tv.px(34),
                    Gravity.START | Gravity.TOP);
            number.setMargins(inset, inset, 0, 0);
            rank.setGravity(Gravity.CENTER);
            tv.paint(rank, tv.theme.accent, 6);
            art.addView(rank, number);
            box.addView(art, Tv.flex(true));
            title.setMaxLines(columns == 3 ? 1 : 2);
            title.setPadding(inset, tv.px(3), inset, 0);
            box.addView(title, FILL, tv.px((columns == 3 ? 36 : 62)*tv.theme.font));
            LinearLayout byline = tv.line(false);
            byline.setPadding(inset, 0, inset, tv.px(4));
            author.setPadding(0, 0, tv.px(6), 0);
            byline.addView(author, Tv.flex(false));
            byline.addView(published, WRAP, FILL);
            box.addView(byline, FILL, tv.px(33*tv.theme.font));
        }

        void highlight(boolean selected) {
            if (focused != null && focused == selected) return;
            focused = selected;
            tv.paint(box, selected ? tv.theme.accent : tv.theme.panel, 10);
            title.setTextColor(selected ? tv.theme.onAccent : tv.theme.text);
            author.setTextColor(selected ? tv.theme.onAccent : tv.theme.muted);
            published.setTextColor(selected ? tv.theme.onAccent : tv.theme.muted);
        }
    }
}
