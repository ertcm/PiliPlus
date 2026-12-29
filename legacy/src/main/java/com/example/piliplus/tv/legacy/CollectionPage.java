package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.util.List;

import static com.example.piliplus.tv.legacy.Tv.*;

/** A catalog occupies the content pane; only secondary choices use a drawer.
 * Indices passed to the existing actions remain unchanged, including paging. */
final class CollectionPage extends Dialog {
    private final Tv tv;
    private final Tv.Choice choose;
    private final TextView[] buttons;
    private final TextView footer;
    private final List<VideoGrid.Tile> media;
    private final VideoGrid grid;
    private final int start, end, columns;
    private int at, remembered, pressed = -1, backKey = -1;

    CollectionPage(Activity host, Tv tv, Preferences prefs, String title, String subtitle, String[] labels,
                   int start, List<VideoGrid.Tile> media, int initial, Tv.Choice choose, Runnable back) {
        super(host);
        this.tv = tv;
        this.choose = choose;
        this.media = media;
        this.start = start;
        end = start + media.size();
        at = Math.max(0, Math.min(initial,labels.length-1));
        remembered = start;
        buttons = new TextView[labels.length];
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        Window w = getWindow();
        w.setWindowAnimations(0);
        w.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        w.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        w.setGravity(Gravity.RIGHT | Gravity.TOP);
        tv.onBack(this, back);
        LinearLayout pane = tv.line(true);
        HomeChrome.backdrop(pane, tv.theme);
        LinearLayout bar = tv.line(false);
        TextView label = tv.label(title,22,tv.theme.text,true);
        bar.addView(label, Tv.flex(false));
        pane.addView(HomeChrome.header(tv,bar), FILL, tv.px(HomeChrome.HEADER_HEIGHT));
        LinearLayout main = tv.line(true);
        main.setPadding(tv.px(25), 0, tv.px(32), tv.px(8));
        main.setGravity(Gravity.TOP);
        pane.addView(main, Tv.flex(true));

        boolean directory = media.isEmpty();
        grid = directory ? null : new VideoGrid(host,tv,prefs,i -> pick(start+i));
        columns = directory ? (labels.length > 12 ? 4 : 3) : grid.columns;
        LinearLayout line = null;
        int n = 0;
        if (directory) {
            TextView summary = tv.label(subtitle,19,tv.theme.muted,false);
            summary.setPadding(tv.px(8),0,0,tv.px(16));
            main.addView(summary,FILL,tv.px(56));
        }
        for (int i=0; i<labels.length; i++) {
            if (i >= start && i < end) continue;
            if (directory && n % columns == 0) {
                line = tv.line(false);
                main.addView(line,FILL,tv.px(94));
            }
            TextView b = buttons[i] = tv.label(labels[i], directory ? 21 : 18, tv.theme.text, true);
            b.setGravity(Gravity.CENTER);
            int index = i;
            b.setOnClickListener(v -> pick(index));
            b.setFocusable(false);
            LinearLayout.LayoutParams lp;
            if (directory) {
                lp = Tv.flex(false);
                lp.setMargins(tv.px(8),tv.px(8),tv.px(8),tv.px(8));
                line.addView(b,lp);
            } else {
                b.setPadding(tv.px(18),0,tv.px(18),0);
                lp = new LinearLayout.LayoutParams(WRAP,tv.px(45));
                lp.leftMargin = tv.px(10);
                bar.addView(b,lp);
            }
            n++;
        }
        if (directory) {
            for (int i=n; i % columns != 0; i++) line.addView(new View(host),Tv.flex(false));
            main.addView(new View(host),Tv.flex(true));
        } else main.addView(grid, Tv.flex(true));
        footer = tv.label("",16,tv.theme.muted,false);
        footer.setPadding(tv.px(8),0,tv.px(8),0);
        main.addView(footer,FILL,tv.px(36));
        if (!directory) footer.setText(subtitle);
        setContentView(pane);
    }

    void open() {
        tv.show(this, () -> { if (grid != null) grid.covers.close(); });
        if (!isShowing()) return;
        int width = getContext().getResources().getDisplayMetrics().widthPixels;
        getWindow().setLayout(width-tv.px(HomeChrome.RAIL_WIDTH),FILL);
        render();
    }

    private void pick(int index) {
        if (!isShowing() || index < 0 || index >= buttons.length) return;
        dismiss();
        choose.pick(index);
    }

    private boolean onCard() { return at >= start && at < end; }

    private void render() {
        boolean card = onCard();
        if (card) remembered = at;
        if (grid != null) grid.tiles(media, remembered-start, card);
        else {
            String hint = (at + 1) + " / " + buttons.length + "    ·    方向键选择    ·    确认进入    ·    返回上一级";
            footer.setText(hint);
        }
        for (int i=0; i<buttons.length; i++) {
            TextView button = buttons[i];
            if (button==null) continue;
            button.setSelected(at==i);
            button.setTextColor(i==at ? tv.theme.onAccent : tv.theme.text);
            tv.paint(button,i==at ? tv.theme.accent : tv.theme.panel,grid==null ? 17 : 23);
        }
    }

    private void move(int key) {
        boolean left = key == KeyEvent.KEYCODE_DPAD_LEFT;
        if (grid!=null && !onCard()) {
            if (key == KeyEvent.KEYCODE_DPAD_DOWN) at = remembered;
            else if (left || key == KeyEvent.KEYCODE_DPAD_RIGHT) {
                int i = at + (left ? -1 : 1);
                if (i>=start && i<end) i = left ? start-1 : end;
                if (i>=0 && i<buttons.length) at=i;
            }
        } else {
            int first = grid==null ? 0 : start;
            int limit = grid==null ? buttons.length : end;
            int local = at-first;
            int step = key == KeyEvent.KEYCODE_PAGE_UP || key == KeyEvent.KEYCODE_PAGE_DOWN
                    ? columns*2 : columns;
            if (left && local % columns != 0) at--;
            else if (key==KeyEvent.KEYCODE_DPAD_RIGHT && (local+1)%columns!=0 && at+1<limit) at++;
            else if (key==KeyEvent.KEYCODE_DPAD_UP || key==KeyEvent.KEYCODE_PAGE_UP) {
                if (local>=columns) at=Math.max(first,at-step);
                else if (grid!=null && start>0) at=0;
                else if (grid!=null && limit<buttons.length) at=end;
            } else if (key==KeyEvent.KEYCODE_DPAD_DOWN || key==KeyEvent.KEYCODE_PAGE_DOWN) {
                if (at-local%columns+columns<limit) at=Math.min(limit-1,at+step);
                else if (limit<buttons.length) at=end;
            }
        }
        render();
    }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int key = event.getKeyCode();
        if (Tv.arrow(key) || key==KeyEvent.KEYCODE_PAGE_DOWN || key==KeyEvent.KEYCODE_PAGE_UP) {
            pressed = -1;
            if (event.getAction()==KeyEvent.ACTION_DOWN) move(key);
            return true;
        }
        if (Tv.back(key) && !Tv.systemBack(key)) {
            if (event.getAction()==KeyEvent.ACTION_DOWN && event.getRepeatCount()==0) backKey=key;
            if (event.getAction()==KeyEvent.ACTION_UP && backKey==key) {
                backKey=-1;
                if (!event.isCanceled()) cancel();
            }
            return true;
        }
        if (Tv.ok(key)) {
            if (event.getAction()==KeyEvent.ACTION_DOWN && event.getRepeatCount()==0) pressed=at;
            else if (event.getAction()==KeyEvent.ACTION_UP) {
                if (pressed==at && !event.isCanceled()) pick(at);
                pressed=-1;
            }
            return true;
        }
        if (key==KeyEvent.KEYCODE_MENU && grid!=null) {
            int last = buttons.length-1;
            if (buttons[last]!=null && "刷新".contentEquals(buttons[last].getText())) {
                if (event.getAction()==KeyEvent.ACTION_DOWN && event.getRepeatCount()==0) pick(last);
                return true;
            }
        }
        return super.dispatchKeyEvent(event);
    }
}
