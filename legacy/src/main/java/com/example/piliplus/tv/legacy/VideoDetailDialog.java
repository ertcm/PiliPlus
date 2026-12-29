package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.Color;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.Executor;

import static com.example.piliplus.tv.legacy.Tv.FILL;
import static com.example.piliplus.tv.legacy.Tv.WRAP;

/** TV detail layout. Previews share the grid's bounded image cache. */
final class VideoDetailDialog extends Dialog {
    interface Pick<T> { void pick(T item); }
    private final Activity host;
    private final Tv tv;
    private final Appearance colors;
    private final Catalog.Detail info;
    private final Covers covers;
    private final Tv.Choice choose;
    private final int selected;
    private final LinearLayout body, copy, creator, actions, tags, cards;
    private final TextView related;
    private final List<List<View>> rows = new ArrayList<>();
    private final Catalog request = new Catalog();
    private int row = 1, column, pressed = -1;
    private View restore;

    VideoDetailDialog(Activity host, Tv tv, Covers covers, Catalog.Detail info, int selected, Tv.Choice choose) {
        super(host, android.R.style.Theme_NoTitleBar_Fullscreen);
        this.host = host;
        this.tv = tv;
        this.covers = covers;
        this.info = info;
        this.selected = selected;
        this.choose = choose;
        colors = tv.theme;
        for (int i = 0; i < 4; i++) rows.add(new ArrayList<>());
        body = tv.line(true);
        body.setGravity(Gravity.TOP);
        body.setBackgroundColor(colors.bg);
        body.setPadding(px(40), px(30), px(40), px(14));
        LinearLayout hero = tv.line(false);
        hero.addView(cover(info.video), px(444), px(250));
        copy = tv.line(true);
        copy.setPadding(px(30), 0, 0, 0);
        hero.addView(copy, Tv.flex(false));
        TextView title = tv.label(info.video.title, 26, colors.text, true);
        title.setMaxLines(2);
        copy.addView(title, FILL, WRAP);
        copy.addView(tv.label(metadata(), 16, colors.muted, false), FILL, px(37));
        creator = tv.line(false);
        copy.addView(creator, FILL, px(46));
        body.addView(hero, FILL, px(250));
        actions = strip(46, 18);
        tags = strip(37, 14);
        related = tv.label("相关推荐", 21, colors.text, true);
        related.setPadding(0, px(7), 0, 0);
        body.addView(related, FILL, px(60));
        cards = tv.line(false);
        body.addView(cards, Tv.flex(true));
        setContentView(body);
        getWindow().setLayout(FILL, FILL);
    }

    private int px(int value) { return tv.px(value); }

    static String count(long amount) {
        if (amount < 0) return "";
        if (amount < 10000) return " " + amount;
        return amount >= 100000000 ? String.format(Locale.US, " %.1f亿", amount / 1e8)
                : String.format(Locale.US, " %.1f万", amount / 1e4);
    }

    private String metadata() {
        StringBuilder text = new StringBuilder();
        if (info.views >= 0) text.append(count(info.views).trim()).append(" 播放   ·   ");
        if (info.danmaku >= 0) text.append(count(info.danmaku).trim()).append(" 弹幕   ·   ");
        if (info.video.published > 0) text.append(new SimpleDateFormat("yyyy-MM-dd", Locale.US)
                .format(new Date(info.video.published * 1000))).append("   ·   ");
        return text.append(info.video.bvid).toString();
    }

    private LinearLayout strip(int height, int gap) {
        HorizontalScrollView scroll = new HorizontalScrollView(host);
        scroll.setHorizontalScrollBarEnabled(false);
        scroll.setSmoothScrollingEnabled(false);
        scroll.setFocusable(false);
        LinearLayout content = tv.line(false);
        scroll.addView(content, WRAP, FILL);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(FILL, px(height));
        lp.topMargin = px(gap);
        body.addView(scroll, lp);
        return content;
    }

    @android.annotation.TargetApi(21)
    private static final class Rounded {
        static void clip(View view) { view.setClipToOutline(true); }
    }

    private ImageView image(String url, int radius) {
        ImageView image = new ImageView(host);
        tv.paint(image, colors.surface, radius);
        if (android.os.Build.VERSION.SDK_INT >= 21) Rounded.clip(image);
        image.setScaleType(ImageView.ScaleType.CENTER_CROP);
        covers.show(image, url, -1, -1);
        return image;
    }

    private FrameLayout cover(Video v) {
        FrameLayout art = new FrameLayout(host);
        art.addView(image(v.image, 14), FILL, FILL);
        if (v.duration > 0) {
            TextView badge = tv.label(Video.time(v.duration), 16, Color.WHITE, true);
            tv.paint(badge, 0xb0000000, 6);
            badge.setPadding(px(7), px(2), px(7), px(2));
            FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(WRAP, WRAP, Gravity.RIGHT | Gravity.BOTTOM);
            lp.setMargins(0, 0, px(10), px(10));
            art.addView(badge, lp);
        }
        return art;
    }

    void creator(int author, int follow) {
        if (!info.face.isEmpty()) creator.addView(image(info.face, 20), px(40), px(40));
        String name = info.author.isEmpty() ? "UP 主空间" : info.author;
        chip(creator, 0, name + "  ›", author, () -> choose.pick(author));
        chip(creator, 0, "＋ 关注", follow, () -> choose.pick(follow));
    }

    void description(Runnable read) {
        if (creator.getChildCount() == 0) {
            if (info.author.isEmpty()) creator.setVisibility(View.GONE);
            else creator.addView(tv.label(info.author, 18, colors.text, true));
        }
        if (info.description.isEmpty()) return;
        LinearLayout line = tv.line(false);
        TextView preview = tv.label(info.description, 16, colors.muted, false);
        preview.setMaxLines(2);
        preview.setPadding(0, 0, px(12), 0);
        line.addView(preview, Tv.flex(false));
        chip(line, 0, "简介 ﹀", -1, read);
        copy.addView(line, FILL, px(62));
    }

    void action(String label, int index) {
        chip(actions, 1, label, index, () -> choose.pick(index));
    }

    void more(Runnable open) {
        chip(actions, 1, "•••  更多", -1, open);
    }

    private void chip(LinearLayout group, int line, String text, int index, Runnable action) {
        boolean main = group == actions;
        TextView pill = tv.label(text, main ? 17 : 16, colors.text, line != 2);
        pill.setGravity(Gravity.CENTER);
        int side = px(main ? 19 : 14);
        pill.setPadding(side, 0, side, 0);
        pill.setMaxWidth(px(main ? 320 : 285));
        tv.paint(pill, colors.panel, 28);
        pill.setOnFocusChangeListener((v, active) -> {
            tv.paint(v, active ? colors.accent : colors.panel, 28);
            pill.setTextColor(active ? colors.onAccent : colors.text);
        });
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(WRAP, px(main ? 44 : 36));
        lp.rightMargin = px(12);
        group.addView(pill, lp);
        bind(pill, line, action);
        if (index == selected) restore = pill;
    }

    private void bind(View view, int line, Runnable action) {
        rows.get(line).add(view);
        view.setFocusable(true);
        view.setFocusableInTouchMode(true);
        view.setOnClickListener(v -> {
            if (!isShowing()) return;
            dismiss();
            action.run();
        });
    }

    void open(Executor workers, Video part, int tagIndex, int relatedIndex, Pick<String> search,
              Pick<Video> openVideo, Runnable back) {
        chip(tags, 2, "视频 TAG", tagIndex, () -> choose.pick(tagIndex));
        chip(tags, 2, "全部推荐  ›", relatedIndex, () -> choose.pick(relatedIndex));
        setOnCancelListener(d -> back.run());
        tv.show(this, request.net::cancel);
        if (!isShowing()) return;
        if (restore == null) restore = actions.getChildAt(actions.getChildCount() - 1);
        for (int i = 0; i < rows.size(); i++)
            if (rows.get(i).contains(restore)) focus(i, rows.get(i).indexOf(restore));
        if (info.relatedPreview != null) showRelated(info.relatedPreview, openVideo);
        else workers.execute(() -> {
            try {
                List<Video> list = request.related(info.video);
                host.runOnUiThread(() -> {
                    if (isShowing()) showRelated(list, openVideo);
                });
            } catch (Exception e) {
                host.runOnUiThread(() -> {
                    if (isShowing()) related.setText("相关推荐   ·   选择「全部推荐」重试");
                });
            }
        });
        if (info.tagPreview != null) showTags(info.tagPreview, search);
        else workers.execute(() -> {
            try {
                List<String> list = request.tags(part);
                host.runOnUiThread(() -> {
                    if (isShowing()) showTags(list, search);
                });
            } catch (Exception ignored) { /* The manual TAG entry remains available. */ }
        });
    }

    private void showTags(List<String> list, Pick<String> search) {
        info.tagPreview = list;
        for (int i = 0; i < Math.min(10, list.size()); i++) {
            String tag = list.get(i);
            chip(tags, 2, "#" + tag, -1, () -> search.pick(tag));
        }
    }

    private void showRelated(List<Video> list, Pick<Video> openVideo) {
        info.relatedPreview = list;
        related.setText(list.isEmpty() ? "暂无相关推荐" : "相关推荐    " + list.size());
        for (int i = 0; i < 4; i++) {
            LinearLayout.LayoutParams lp = Tv.flex(false);
            if (i != 0) lp.leftMargin = px(14);
            LinearLayout box = tv.line(true);
            cards.addView(box, lp);
            if (i >= list.size()) continue;
            Video video = list.get(i);
            int edge = px(4);
            box.setPadding(edge, edge, edge, edge);
            box.addView(cover(video), Tv.flex(true));
            TextView title = tv.label(video.title, 17, colors.text, true);
            TextView author = tv.label(video.author, 15, colors.muted, false);
            title.setPadding(px(6), 0, px(6), 0);
            author.setPadding(px(6), 0, px(6), 0);
            box.addView(title, FILL, px(30));
            box.addView(author, FILL, px(25));
            box.setOnFocusChangeListener((v, active) -> {
                tv.paint(v, active ? colors.accent : colors.bg, 15);
                title.setTextColor(active ? colors.onAccent : colors.text);
                author.setTextColor(active ? colors.onAccent : colors.muted);
            });
            bind(box, 3, () -> openVideo.pick(video));
        }
    }

    private void focus(int next, int position) {
        if (next < 0 || next >= rows.size() || rows.get(next).isEmpty()) return;
        row = next;
        column = Math.max(0, Math.min(rows.get(row).size() - 1, position));
        rows.get(row).get(column).requestFocus();
    }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int key = event.getKeyCode();
        if (Tv.systemBack(key) || (!Tv.arrow(key) && !Tv.ok(key) && !Tv.back(key)))
            return super.dispatchKeyEvent(event);
        if (Tv.arrow(key)) {
            if (event.getAction() != KeyEvent.ACTION_DOWN) return true;
            pressed = -1;
            if (key == KeyEvent.KEYCODE_DPAD_LEFT) focus(row, column - 1);
            else if (key == KeyEvent.KEYCODE_DPAD_RIGHT) focus(row, column + 1);
            else focus(row + (key == KeyEvent.KEYCODE_DPAD_UP ? -1 : 1), column);
        } else if (event.getAction() == KeyEvent.ACTION_DOWN) {
            if (event.getRepeatCount() == 0) pressed = key;
        } else if (event.getAction() == KeyEvent.ACTION_UP && pressed == key) {
            pressed = -1;
            if (event.isCanceled()) return true;
            if (Tv.back(key)) cancel();
            else rows.get(row).get(column).performClick();
        }
        return true;
    }
}
