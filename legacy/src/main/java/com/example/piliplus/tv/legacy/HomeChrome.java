package com.example.piliplus.tv.legacy;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.graphics.LinearGradient;
import android.graphics.Shader;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

import static com.example.piliplus.tv.legacy.Shelf.*;
import static com.example.piliplus.tv.legacy.Tv.*;

/** A fixed content inset keeps thumbnails in place when the rail opens. */
final class HomeChrome {
    static final int RAIL_WIDTH = 80, HEADER_HEIGHT = 84;
    final LinearLayout rail;
    private final LinearLayout strip;
    private final Tv tv;
    private final HomeSections sections;
    private final Tv.Choice switchTab;
    private final View[] rows = new View[TITLES.length];
    private final TextView[] labels = new TextView[TITLES.length];
    private final Glyph[] icons = new Glyph[TITLES.length];
    private final TextView[] tabs = new TextView[TITLES.length];
    private final View[] lines = new View[TITLES.length];
    private int section = -1, active = -1, highlighted = -1;
    private boolean atTop;

    @SuppressWarnings("deprecation")
    static void backdrop(View root, Appearance theme) {
        if (theme.bg == Color.BLACK) root.setBackgroundColor(Color.BLACK);
        else root.setBackgroundDrawable(new GradientDrawable(GradientDrawable.Orientation.TL_BR,
                new int[]{Appearance.mix(theme.bg, theme.accent, 13), theme.bg, theme.bg}));
    }

    static LinearLayout header(Tv tv, View tabs) {
        LinearLayout bar = tv.line(false);
        bar.setPadding(tv.px(30), 0, tv.px(38), 0);
        TextView name = tv.label("PiliPlus", 28, tv.theme.text, true);
        name.setPadding(tv.px(2), 0, tv.px(7), 0);
        bar.addView(name, WRAP, FILL);
        TextView badge = tv.label("TV", 14, tv.theme.onAccent, true);
        badge.setIncludeFontPadding(false);
        badge.setGravity(Gravity.CENTER);
        tv.paint(badge, tv.theme.accent, 6);
        bar.addView(badge, tv.px(32 * tv.theme.font), tv.px(22 * tv.theme.font));
        View divider = new View(bar.getContext());
        divider.setBackgroundColor(Appearance.mix(tv.theme.bg, tv.theme.muted, 38));
        LinearLayout.LayoutParams dividerSize = new LinearLayout.LayoutParams(tv.px(1), tv.px(28));
        dividerSize.setMargins(tv.px(24), 0, tv.px(21), 0);
        bar.addView(divider, dividerSize);
        bar.addView(tabs, Tv.flex(false));
        TextView clock = tv.label("", 21, tv.theme.text, true);
        clock.setPadding(tv.px(12), 0, 0, 0);
        bar.addView(clock, WRAP, FILL);
        clock.addOnAttachStateChangeListener(new View.OnAttachStateChangeListener() {
            private final Runnable tick = new Runnable() {
                @Override public void run() {
                    long now = System.currentTimeMillis();
                    clock.setText(new SimpleDateFormat("HH:mm", Locale.US).format(new Date(now)));
                    clock.postDelayed(this, 60000 - now % 60000);
                }
            };
            @Override public void onViewAttachedToWindow(View v) { tick.run(); }
            @Override public void onViewDetachedFromWindow(View v) { v.removeCallbacks(tick); }
        });
        return bar;
    }

    HomeChrome(Tv tv, HomeSections sections, Tv.Choice switchTab, Tv.Choice open) {
        this.tv = tv;
        this.sections = sections;
        this.switchTab = switchTab;
        strip = tv.line(false);
        rail = tv.line(true);
        rail.setGravity(Gravity.CENTER_HORIZONTAL);
        rail.setClickable(true);
        rail.setFocusable(false);
        rail.addView(new TvMark(rail), tv.px(44), tv.px(HEADER_HEIGHT));
        for (int group : sections.rail) {
            LinearLayout row = tv.line(false);
            rows[group] = row;
            Glyph icon = icons[group] = new Glyph(tv, group, rail);
            row.addView(icon, tv.px(54), FILL);
            TextView label = labels[group] = tv.label(HomeSections.name(group), 21, tv.theme.text, true);
            row.addView(label, Tv.flex(false));
            row.setContentDescription(HomeSections.name(group));
            row.setOnClickListener(v -> open.pick(group));
            row.setFocusable(false);
            FrameLayout slot = new FrameLayout(rail.getContext());
            FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(FILL, tv.px(53), Gravity.CENTER);
            lp.setMargins(tv.px(13), 0, tv.px(13), 0);
            slot.addView(row, lp);
            if (group == SETTINGS) rail.addView(slot, FILL, tv.px(106));
            else {
                LinearLayout.LayoutParams size = Tv.flex(true);
                if (sections.rail.size() < 7) size = new LinearLayout.LayoutParams(FILL, tv.px(87));
                rail.addView(slot, size);
                if (sections.rail.size() < 7 && group == sections.rail.get(sections.rail.size()-2))
                    rail.addView(new View(rail.getContext()), Tv.flex(true));
            }
        }
    }

    LinearLayout bar() { return header(tv, strip); }

    private void populate(int group) {
        section = group;
        strip.removeAllViews();
        for (int id : sections.tabs(group)) {
            FrameLayout box = new FrameLayout(strip.getContext());
            TextView label = tabs[id] = tv.label(TITLES[id], 21, tv.theme.text, false);
            label.setGravity(Gravity.CENTER);
            label.setPadding(tv.px(20), 0, tv.px(20), 0);
            label.setOnClickListener(v -> switchTab.pick(id));
            label.setFocusable(false);
            box.addView(label, new FrameLayout.LayoutParams(WRAP, tv.px(49), Gravity.CENTER));
            View line = lines[id] = new View(strip.getContext());
            tv.paint(line, tv.theme.accent, 2);
            FrameLayout.LayoutParams pos = new FrameLayout.LayoutParams(tv.px(24), tv.px(4),
                    Gravity.CENTER_HORIZONTAL | Gravity.BOTTOM);
            pos.bottomMargin = tv.px(17);
            box.addView(line, pos);
            strip.addView(box, WRAP, FILL);
        }
    }

    void paint(int tab, boolean top, int focus) {
        if (tab == active && atTop == top && highlighted == focus) return;
        active = tab;
        atTop = top;
        highlighted = focus;
        boolean expanded = focus >= 0;
        int group = HomeSections.group(tab);
        if (group != section) populate(group);
        Appearance a = tv.theme;
        rail.setBackgroundColor(expanded ? a.panel : Appearance.mix(a.bg, a.panel, 43));
        if (rail.getLayoutParams() != null) {
            int width = tv.px(expanded ? 223 : RAIL_WIDTH);
            if (rail.getLayoutParams().width != width) {
                rail.getLayoutParams().width = width;
                rail.requestLayout();
            }
        }
        for (int id : sections.rail) {
            boolean hot = focus == id, here = id == group;
            int ink = hot ? a.onAccent : here ? a.accent : a.muted;
            icons[id].ink(ink);
            labels[id].setTextColor(ink);
            labels[id].setVisibility(expanded ? View.VISIBLE : View.GONE);
            rows[id].setSelected(hot);
            tv.paint(rows[id], hot ? a.accent : here ? Appearance.mix(a.panel, a.accent, 17) :
                    Color.TRANSPARENT, 18);
        }
        for (int id : sections.tabs(section)) {
            boolean selected = id == tab, focused = selected && top && !expanded;
            tabs[id].setSelected(focused);
            tabs[id].setTypeface(selected ? Typeface.DEFAULT_BOLD : Typeface.DEFAULT);
            tabs[id].setTextColor(selected ? a.text : a.muted);
            tv.paint(tabs[id], focused ? a.selector : Color.TRANSPARENT, 18);
            lines[id].setVisibility(selected ? View.VISIBLE : View.INVISIBLE);
        }
    }

    // The legacy launcher PNG predates the TV icon. Draw the same paths as
    // mipmap-anydpi-v24/ic_launcher.xml, including on systems without vectors.
    private static final class TvMark extends View {
        final Paint ink = new Paint(Paint.ANTI_ALIAS_FLAG);
        final RectF rect = new RectF(0,0,108,108);
        final Path screen = new Path(), aerial = new Path();
        final Shader gradient = new LinearGradient(33,37,76,78,0xff70ffe3,0xff38aeff, Shader.TileMode.CLAMP);
        TvMark(View parent) {
            super(parent.getContext());
            ink.setStrokeJoin(Paint.Join.ROUND);
            ink.setStrokeCap(Paint.Cap.ROUND);
            aerial.moveTo(41,31); aerial.lineTo(50,40); aerial.lineTo(62,28);
            screen.setFillType(Path.FillType.EVEN_ODD);
            screen.moveTo(35,37); screen.lineTo(69,37); screen.quadTo(80,37,80,48);
            screen.lineTo(80,57); screen.lineTo(72,57); screen.quadTo(65,57,65,64);
            screen.lineTo(64,65); screen.quadTo(57,65,57,72); screen.lineTo(57,76);
            screen.lineTo(35,76); screen.quadTo(24,76,24,65); screen.lineTo(24,48);
            screen.quadTo(24,37,35,37); screen.close();
            screen.moveTo(45,48); screen.quadTo(42,46,42,50); screen.lineTo(42,63);
            screen.quadTo(42,67,45,65); screen.lineTo(57,58); screen.quadTo(60,56.5f,57,55);
            screen.close();
        }
        @Override protected void onDraw(Canvas c) {
            c.translate(0,(getHeight()-getWidth())*.5f);
            c.scale(getWidth()/108f, getWidth()/108f);
            ink.setColor(0xff101b35);
            ink.setStyle(Paint.Style.FILL);
            c.drawRoundRect(rect,26,26,ink);
            c.scale(1.35f,1.35f,54,54);
            ink.setColor(0xfff3faff);
            ink.setStyle(Paint.Style.STROKE);
            ink.setStrokeWidth(5.5f);
            c.drawPath(aerial,ink);
            ink.setShader(gradient);
            ink.setStyle(Paint.Style.FILL);
            c.drawPath(screen,ink);
            ink.setShader(null);
            ink.setColor(0xffffdb65);
            ink.setStrokeWidth(8);
            c.drawLine(72,64,72,80,ink);
            c.drawLine(64,72,80,72,ink);
        }
    }

    /** Simple strokes also render on Android 4 without vector drawable support. */
    private static final class Glyph extends View {
        final int id;
        final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Path path = new Path();
        final RectF rect = new RectF();

        Glyph(Tv tv, int id, View parent) {
            super(parent.getContext());
            this.id = id;
            p.setStrokeWidth(2.3f);
            p.setStrokeJoin(Paint.Join.ROUND);
            p.setStrokeCap(Paint.Cap.ROUND);
            p.setColor(tv.theme.muted);
        }

        void ink(int color) { p.setColor(color); invalidate(); }

        @Override protected void onDraw(Canvas c) {
            int saved = c.save();
            c.translate(getWidth() * .5f, getHeight() * .5f);
            float s = Math.min(getWidth(), getHeight()) / 53f;
            c.scale(s, s);
            p.setStyle(Paint.Style.STROKE);
            path.reset();
            switch (id) {
                case SEARCH:
                    c.drawCircle(-2,-2,6.8f,p);
                    c.drawLine(3,3,9,9,p);
                    break;
                case HomeSections.HOME:
                    path.moveTo(-10,0); path.lineTo(0,-9); path.lineTo(10,0);
                    path.lineTo(7,0); path.lineTo(7,9); path.lineTo(3,9);
                    path.lineTo(3,2); path.lineTo(-3,2); path.lineTo(-3,9);
                    path.lineTo(-7,9); path.lineTo(-7,0); path.close();
                    p.setStyle(Paint.Style.FILL_AND_STROKE);
                    c.drawPath(path,p);
                    break;
                case PGC:
                case LIVE:
                    rect.set(-11,-8,11,9);
                    c.drawRoundRect(rect,2,2,p);
                    if (id == PGC) {
                        c.drawLine(-10,-3,10,-3,p);
                        for (int i=-7;i<=6;i+=6) c.drawLine(i,-8,i+3,-3,p);
                    } else {
                        c.drawLine(-5,-12,-1,-8,p);
                        c.drawLine(5,-12,1,-8,p);
                    }
                    float mid = id == PGC ? 3 : .5f;
                    path.moveTo(-2,mid-3); path.lineTo(3,mid); path.lineTo(-2,mid+3); path.close();
                    p.setStyle(Paint.Style.FILL);
                    c.drawPath(path,p);
                    break;
                case OFFLINE:
                    c.drawLine(0,-10,0,3,p);
                    c.drawLine(-5,-2,0,3,p); c.drawLine(0,3,5,-2,p);
                    path.moveTo(-10,3); path.lineTo(-10,9); path.lineTo(10,9); path.lineTo(10,3);
                    c.drawPath(path,p);
                    break;
                case HomeSections.MINE:
                    c.drawCircle(0,-5,4,p);
                    path.moveTo(-9,9); path.cubicTo(-9,0,9,0,9,9); path.close();
                    c.drawPath(path,p);
                    break;
                case SETTINGS:
                    c.drawCircle(0,0,3,p);
                    for (int i=0;i<32;i++) {
                        double angle = i * Math.PI / 16;
                        float r = (i+1) % 4 < 2 ? 11.5f : 9;
                        float x = r * (float)Math.cos(angle), y = r * (float)Math.sin(angle);
                        if (i==0) path.moveTo(x,y); else path.lineTo(x,y);
                    }
                    path.close();
                    c.drawPath(path,p);
                    break;
            }
            c.restoreToCount(saved);
        }
    }
}
