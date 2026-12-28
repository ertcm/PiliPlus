package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.Window;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executor;

import static com.example.piliplus.tv.legacy.SearchKeys.*;
import static com.example.piliplus.tv.legacy.Tv.*;

/** D-pad input remains usable without a TV IME or a working suggestion service. */
final class SearchKeyboard extends Dialog {
    interface Input { void accept(String value); }
    private final Tv tv;
    private final SearchKeys keys;
    private final TextView[][] cells = new TextView[ROWS][COLUMNS];
    private final TextView display, hint;
    private final List<String> options = new ArrayList<>();
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Preferences prefs;
    private final Input submit, system;
    private Input direct;
    SearchKeyboard directVideo(Input action) { direct=action; paint(6,0); return this; }
    private final Executor worker;
    private final Runnable request = this::suggest;
    private Catalog pending;
    private final boolean local, filter, cloud;

    SearchKeyboard(Activity host, Tv tv, Preferences prefs, String initial, Executor worker,
                   Input submit, Input system, boolean local) {
        this(host,tv,prefs,initial,worker,submit,system,local,false);
    }

    SearchKeyboard(Activity host, Tv tv, Preferences prefs, String initial, Executor worker,
                   Input submit, Input system, boolean local, boolean filter) {
        this(host,tv,prefs,initial,worker,submit,system,local,filter,false);
    }

    SearchKeyboard(Activity host, Tv tv, Preferences prefs, String initial, Executor worker,
                   Input submit, Input system, boolean local, boolean filter, boolean cloud) {
        this(host,tv,prefs,initial,worker,submit,system,local,filter,cloud,"搜索云端观看记录");
    }

    SearchKeyboard(Activity host,Tv tv,Preferences prefs,String initial,Executor worker,
                   Input submit,Input system,boolean local,boolean filter,boolean cloud,String cloudTitle) {
        super(host);
        this.cloud=cloud;
        mention=cloud && cloudTitle.startsWith("@用户");
        this.filter = filter;
        this.local = local;
        this.tv = tv;
        this.prefs = prefs;
        this.submit = submit;
        this.system = system;
        this.worker = worker;
        keys = new SearchKeys(initial);
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        getWindow().setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        getWindow().setWindowAnimations(0);
        LinearLayout panel = tv.line(true);
        panel.setPadding(tv.px(26), tv.px(19), tv.px(26), tv.px(16));
        tv.paint(panel, tv.theme.panel, 20);
        offline=local && "搜索离线缓存".equals(cloudTitle);
        panel.addView(tv.label(cloud || offline ? cloudTitle : filter ? "添加屏蔽词" : local ? "搜索本机记录" : "搜索视频", 30, tv.theme.text, true), FILL, tv.px(44));
        display = tv.label("", 26, tv.theme.text, true);
        display.setPadding(tv.px(16), 0, tv.px(16), 0);
        display.setEllipsize(TextUtils.TruncateAt.START);
        tv.paint(display, tv.theme.bg, 10);
        display.setOnClickListener(v -> openIme());
        display.setFocusable(false);
        panel.addView(display, FILL, tv.px(56));
        hint = tv.label("", 20, tv.theme.muted, false);
        panel.addView(hint, FILL, tv.px(45));
        for (int row = 0; row < ROWS; row++) {
            LinearLayout strip = tv.line(false);
            panel.addView(strip, FILL, tv.px(57));
            for (int col = 0; col < COLUMNS; col++) {
                int x = col, y = row;
                boolean side = col == 6;
                TextView key = cells[row][col] = tv.label("", side || row == 6 ? 22 : 26, tv.theme.text, true);
                key.setGravity(side ? Gravity.CENTER_VERTICAL : Gravity.CENTER);
                if (side) key.setPadding(tv.px(16), 0, tv.px(14), 0);
                key.setOnClickListener(v -> {
                    if (x == 6 && y > options.size()) return;
                    keys.x = x;
                    keys.y = y;
                    press();
                });
                key.setFocusable(false);
                LinearLayout.LayoutParams size = side ? flex(false) :
                        new LinearLayout.LayoutParams(tv.px(95), FILL);
                size.setMargins(tv.px(side ? 18 : 4), tv.px(4), tv.px(4), tv.px(4));
                strip.addView(key, size);
            }
        }
        setContentView(panel);
        refresh();
    }

    @Override protected void onStart() {
        super.onStart();
        getWindow().setLayout(tv.px(1080), WRAP);
    }

    @Override protected void onStop() {
        cancelRequest();
        super.onStop();
    }

    private void cancelRequest() {
        ui.removeCallbacks(request);
        if (pending != null) pending.net.cancel();
        pending = null;
    }

    private void refresh() {
        cancelRequest();
        options.clear();
        boolean empty = keys.value().isEmpty();
        boolean suggest = !local && !prefs.paused() && keys.canSuggest();
        if (!local && empty) options.add("搜索发现  ·  热搜榜");
        if (!local && empty && !prefs.paused()) {
            for (String item : prefs.searches()) {
                if (options.size() == ROWS - 1) break;
                options.add(item);
            }
        }
        display.setText(empty ? (offline ? "标题、合集、作者、分 P 或 BV 号" : mention ? "输入用户昵称" : filter ? "输入屏蔽词" : local ? "标题、作者、分 P 或 BV 号" : "输入拼音、关键词或 BV 号") : keys.value());
        display.setTextColor(empty ? tv.theme.muted : tv.theme.text);
        hint.setText(cloud ? "确定后向哔哩哔哩查询，不保存本机搜索历史    菜单键搜索" : filter ? "不区分大小写，最多 40 字符    菜单键保存" : local ? "仅在本机查找，不记录关键词     菜单键搜索" : prefs.paused() ? "记录已暂停，联想已关闭     菜单键搜索" :
                !options.isEmpty() ? "右侧为搜索发现与最近搜索     菜单键搜索" :
                "左右选择字母     输入法可输入中文     菜单键搜索");
        if (suggest) ui.postDelayed(request, 400);
        keys.move(0, 0, options.size());
        render();
    }

    private void discover() {
        cancelRequest();
        Catalog task = pending = new Catalog();
        Runnable stop = () -> { if (pending == task) cancelRequest(); };
        Tv.MenuDialog panel = tv.menu("搜索发现", "正在获取热搜榜…", new String[]{"返回"},0,i -> stop.run(),stop);
        worker.execute(() -> {
            try {
                List<String> words = task.trending();
                if (words.isEmpty()) throw new Transport.Failure("暂无热搜");
                String[] labels = new String[words.size()];
                for (int i = 0; i < labels.length; i++) labels[i] = (i + 1) + "    " + words.get(i);
                ui.post(() -> {
                    if (!isShowing() || !panel.isShowing() || pending != task) return;
                    panel.update("热搜榜    按确定搜索", labels, i -> send(words.get(i)));
                    panel.focusFirst();
                });
            } catch (Exception e) {
                ui.post(() -> {
                    if (pending == task && panel.isShowing())
                        panel.update(Transport.explain(e), new String[]{"重试","返回"}, i -> {
                            if (i == 0) discover(); else stop.run();
                        });
                });
            }
        });
    }

    private void suggest() {
        if (!isShowing()) return;
        String term = keys.value().trim();
        Catalog task = pending = new Catalog();
        worker.execute(() -> {
            try {
                List<String> result = task.suggest(term);
                ui.post(() -> {
                    if (!isShowing() || pending != task || result.isEmpty()) return;
                    pending = null;
                    options.addAll(result);
                    hint.setText("右侧为搜索建议     菜单键搜索");
                    render();
                });
            } catch (Exception ignored) {
                // Optional suggestions never block normal search.
            }
        });
    }

    private void paint(int x, int y) {
        TextView v = cells[y][x];
        boolean focused = keys.x == x && keys.y == y;
        boolean visible = x != 6 || y <= options.size();
        v.setText(x != 6 ? keys.label(y * 6 + x) : y == 0 ? (filter ? "保存" : direct!=null?"分类搜索":"搜索") :
                visible ? options.get(y - 1) : "");
        v.setTextColor(focused ? tv.theme.onAccent : x == 6 && y == 0 ? tv.theme.accent : tv.theme.text);
        tv.paint(v, focused ? tv.theme.accent : visible ? tv.theme.surface : tv.theme.panel, 9);
    }

    private void render() {
        for (int y = 0; y < ROWS; y++)
            for (int x = 0; x < COLUMNS; x++) paint(x, y);
    }

    private final boolean offline;
    private boolean mention;

    private void openIme() {
        dismiss();
        system.accept(keys.value());
    }

    private void send(String value) {
        if (value.trim().isEmpty()) {
            tv.note(filter ? "请输入屏蔽词" : "请输入关键词或 BV 号");
            return;
        }
        dismiss();
        submit.accept(value);
    }

    private void press() {
        int index = keys.y * 6 + keys.x;
        if (!local && keys.x == 6 && keys.y == 1 && keys.value().isEmpty()) discover();
        else if (keys.x == 6) send(keys.y == 0 ? keys.value() : options.get(keys.y - 1));
        else if (index == SYSTEM) openIme();
        else if (index == SHIFT) {
            keys.edit(SHIFT);
            render();
        } else {
            keys.edit(index);
            refresh();
        }
    }

    @Override public boolean onKeyDown(int code, KeyEvent event) {
        if (back(code)) {
            if (event.getRepeatCount() == 0) cancel();
        } else if (arrow(code)) {
            int x = keys.x, y = keys.y;
            keys.move(code == KeyEvent.KEYCODE_DPAD_RIGHT ? 1 : code == KeyEvent.KEYCODE_DPAD_LEFT ? -1 : 0,
                    code == KeyEvent.KEYCODE_DPAD_DOWN ? 1 : code == KeyEvent.KEYCODE_DPAD_UP ? -1 : 0,
                    options.size());
            paint(x, y);
            paint(keys.x, keys.y);
        } else if (code == KeyEvent.KEYCODE_MENU || code == KeyEvent.KEYCODE_SEARCH) {
            if (event.getRepeatCount() == 0) {
                if(direct!=null && !keys.value().trim().isEmpty()) {
                    dismiss();
                    direct.accept(keys.value());
                } else send(keys.value());
            }
        } else if (ok(code)) {
            if (event.getRepeatCount() == 0) press();
        } else if (code == KeyEvent.KEYCODE_DEL) {
            keys.edit(DELETE);
            refresh();
        } else {
            int c = event.getUnicodeChar();
            if (c == 0 && code >= KeyEvent.KEYCODE_0 && code <= KeyEvent.KEYCODE_9)
                c = '0' + code - KeyEvent.KEYCODE_0;
            if (c < 32 || c > 126) return super.onKeyDown(code, event);
            if (keys.append(String.valueOf((char) c))) refresh();
        }
        return true;
    }
}
