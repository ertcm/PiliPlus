package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.text.TextUtils;
import android.util.DisplayMetrics;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.widget.BaseAdapter;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import android.widget.Toast;

final class Tv {
    static final int BG = 0xff141312, PANEL = 0xff25211f, SURFACE = 0xff322d29;
    static final int TEXT = 0xfffff9f4, MUTED = 0xffc8bcb2, PEACH = 0xffffcca2, DARK = 0xff372519;
    static final int FILL = ViewGroup.LayoutParams.MATCH_PARENT, WRAP = ViewGroup.LayoutParams.WRAP_CONTENT;
    private final Activity host;
    private final float scale;
    private Toast toast;
    private final java.util.Set<Dialog> windows = new java.util.HashSet<>();
    private Runnable unregisterBack;
    private boolean closed;

    Tv(Activity host) {
        this.host = host;
        DisplayMetrics d = host.getResources().getDisplayMetrics();
        scale = Math.min(d.widthPixels / 1280f, d.heightPixels / 720f);
    }

    void bindBack(Runnable action) {
        if (android.os.Build.VERSION.SDK_INT >= 33)
            unregisterBack = BackGesture.register(host, action);
    }

    void show(Dialog dialog) {
        if (closed || host.isFinishing()) return;
        windows.add(dialog);
        dialog.setOnDismissListener(d -> windows.remove(dialog));
        dialog.show();
    }

    void close() {
        closed = true;
        for (Dialog dialog : windows.toArray(new Dialog[0])) {
            if (dialog.isShowing()) dialog.dismiss();
        }
        windows.clear();
        if (unregisterBack != null) unregisterBack.run();
        unregisterBack = null;
        if (toast != null) toast.cancel();
    }

    // Keep the newer window classes out of the bytecode loaded on Dalvik.
    @android.annotation.TargetApi(33)
    private static final class BackGesture {
        static Runnable register(Activity host, Runnable action) {
            android.window.OnBackInvokedDispatcher dispatcher = host.getOnBackInvokedDispatcher();
            android.window.OnBackInvokedCallback callback = action::run;
            dispatcher.registerOnBackInvokedCallback(
                    android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback);
            return () -> dispatcher.unregisterOnBackInvokedCallback(callback);
        }
    }

    int px(float unit) { return Math.max(1, Math.round(scale * unit)); }

    static boolean ok(int key) {
        return key == KeyEvent.KEYCODE_DPAD_CENTER || key == KeyEvent.KEYCODE_ENTER ||
                key == KeyEvent.KEYCODE_NUMPAD_ENTER || key == KeyEvent.KEYCODE_BUTTON_A;
    }

    static boolean back(int key) {
        return key == KeyEvent.KEYCODE_BACK || key == KeyEvent.KEYCODE_ESCAPE ||
                key == KeyEvent.KEYCODE_BUTTON_B;
    }

    static boolean arrow(int key) {
        return key == KeyEvent.KEYCODE_DPAD_UP || key == KeyEvent.KEYCODE_DPAD_DOWN ||
                key == KeyEvent.KEYCODE_DPAD_LEFT || key == KeyEvent.KEYCODE_DPAD_RIGHT;
    }

    LinearLayout line(boolean vertical) {
        LinearLayout box = new LinearLayout(host);
        box.setOrientation(vertical ? LinearLayout.VERTICAL : LinearLayout.HORIZONTAL);
        box.setGravity(Gravity.CENTER_VERTICAL);
        return box;
    }

    static LinearLayout.LayoutParams flex(boolean vertical) {
        return new LinearLayout.LayoutParams(vertical ? FILL : 0, vertical ? 0 : FILL, 1f);
    }

    TextView label(String value, int size, int color, boolean bold) {
        TextView text = new TextView(host);
        text.setTextColor(color);
        text.setTextSize(TypedValue.COMPLEX_UNIT_PX, px(size));
        text.setText(value);
        text.setMaxLines(1);
        text.setGravity(Gravity.CENTER_VERTICAL);
        text.setEllipsize(TextUtils.TruncateAt.END);
        if (bold) text.setTypeface(Typeface.DEFAULT_BOLD);
        return text;
    }

    GradientDrawable shape(int color, int radius) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(px(radius));
        return d;
    }

    @SuppressWarnings("deprecation")
    void paint(View view, int color, int radius) {
        view.setBackgroundDrawable(shape(color, radius));
    }

    void note(String message) {
        if (toast != null) toast.cancel();
        toast = Toast.makeText(host, message, Toast.LENGTH_SHORT);
        toast.show();
    }

    interface Choice { void pick(int position); }

    // Only a genuine cancellation goes back a level. Dismissing a menu to
    // apply a selection, start video, or destroy the host must not reopen it.
    private void onBack(Dialog dialog, Runnable back) {
        if (back != null) dialog.setOnCancelListener(d -> {
            if (!closed && !host.isFinishing()) back.run();
        });
    }

    // Keep the same window, scroll offset and remote selection when a network
    // result arrives after the viewer has already opened a playback menu.
    static int menuSelection(String[] before, int old, String[] updated) {
        if (old < 0 || old >= before.length || updated.length == 0) return -1;
        if (old < updated.length && before[old].equals(updated[old])) return old;
        for (int i = 0; i < updated.length; i++)
            if (before[old].equals(updated[i])) return i;
        return Math.min(old, updated.length - 1);
    }

    static final class MenuDialog extends Dialog {
        private final ListView list;
        private final TextView description;
        private String[] rows;
        private Choice choice;
        private final Tv tv;

        MenuDialog(Tv tv, String[] options, Choice choice) {
            super(tv.host);
            this.tv = tv;
            rows = options;
            this.choice = choice;
            list = new ListView(tv.host);
            description = tv.label("", 20, MUTED, false);
            description.setMaxLines(3);
            description.setPadding(0, tv.px(7), 0, 0);
        }

        private void describe(String subtitle) {
            boolean visible = subtitle != null && !subtitle.isEmpty();
            description.setVisibility(visible ? View.VISIBLE : View.GONE);
            if (visible && !subtitle.contentEquals(description.getText())) description.setText(subtitle);
        }

        void update(String subtitle, String[] options, Choice handler) {
            if (!isShowing()) return;
            if (handler != null) choice = handler;
            describe(subtitle);
            if (java.util.Arrays.equals(rows, options)) return;
            int old = list.getSelectedItemPosition();
            int next = menuSelection(rows, old, options);
            View selected = list.getSelectedView();
            int y = selected == null ? 0 : Math.max(0, selected.getTop() - list.getPaddingTop());
            int visible = Math.min(6, rows.length);
            rows = options;
            list.setVerticalScrollBarEnabled(rows.length > 6);
            if (visible != Math.min(6, rows.length)) {
                ViewGroup.LayoutParams params = list.getLayoutParams();
                params.height = tv.px(18 + Math.min(6, rows.length) * 56);
                list.setLayoutParams(params);
                y = 0;
            }
            ((BaseAdapter) list.getAdapter()).notifyDataSetChanged();
            if (next >= 0) list.setSelectionFromTop(next, y);
        }
    }

    MenuDialog menu(String title, String subtitle, String[] options, int initial, Choice choice) {
        return menu(title, subtitle, options, initial, choice, null);
    }

    MenuDialog menu(String title, String subtitle, String[] options, int initial, Choice choice, Runnable back) {
        MenuDialog dialog = new MenuDialog(this, options, choice);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        Window window = dialog.getWindow();
        window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        window.setWindowAnimations(0);
        boolean player = host instanceof PlaybackActivity;
        if (player) {
            window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            window.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
            android.view.WindowManager.LayoutParams params = window.getAttributes();
            params.x = px(36);
            window.setAttributes(params);
        }
        LinearLayout panel = line(true);
        panel.setPadding(px(24), px(18), px(24), px(18));
        paint(panel, PANEL, 20);
        if (player) ((GradientDrawable) panel.getBackground()).setStroke(px(2), 0xff8b7361);
        TextView header = label(title, 30, TEXT, true);
        header.setMaxLines(2);
        panel.addView(header, FILL, WRAP);
        dialog.describe(subtitle);
        panel.addView(dialog.description, FILL, WRAP);
        final ListView list = dialog.list;
        list.setCacheColorHint(Color.TRANSPARENT);
        list.setDivider(null);
        list.setVerticalScrollBarEnabled(options.length > 6);
        list.setScrollbarFadingEnabled(false);
        list.setSelector(shape(0xff755039, 11));
        list.setPadding(0, px(14), 0, px(4));
        list.setAdapter(new BaseAdapter() {
            public int getCount() { return dialog.rows.length; }
            public Object getItem(int i) { return dialog.rows[i]; }
            public long getItemId(int i) { return i; }
            public View getView(int i, View view, ViewGroup parent) {
                TextView text = view == null ? label("", 24, TEXT, false) : (TextView) view;
                text.setText(dialog.rows[i]);
                text.setHeight(px(56));
                text.setPadding(px(16), 0, px(16), 0);
                return text;
            }
        });
        list.setOnItemClickListener((parent, view, position, id) -> {
            if (position < 0 || position >= dialog.rows.length) return;
            dialog.dismiss();
            dialog.choice.pick(position);
        });
        panel.addView(list, FILL, px(18 + Math.min(6, options.length) * 56));
        dialog.setContentView(panel);
        onBack(dialog, back);
        dialog.setOnKeyListener((d, key, event) -> {
            if (key != KeyEvent.KEYCODE_BUTTON_B && key != KeyEvent.KEYCODE_ESCAPE) return false;
            if (event.getAction() == KeyEvent.ACTION_UP && !event.isCanceled()) dialog.cancel();
            return true;
        });
        show(dialog);
        window.setLayout(px(player ? 654 : 766), WRAP);
        list.requestFocus();
        list.setSelection(Math.max(0, Math.min(initial, options.length - 1)));
        return dialog;
    }

    void about(Runnable back) { about(0, back); }

    private void about(int selected, Runnable back) {
        String[] names = {"使用说明", "源码与第三方组件", "GNU GPL 3.0", "FFmpeg · LGPL 2.1",
                "Apache 2.0", "Conscrypt"};
        String[] files = {"", "Components.txt", "GPL-3.0.txt", "LGPL-2.1.txt", "Apache-2.0.txt", "Conscrypt.txt"};
        menu("PiliPlus TV 兼容版  " + BuildConfig.VERSION_NAME,
                "面向旧版 Android 电视。独立存储，仅支持游客可访问的 MP4 视频。", names, selected, i -> {
            String text;
            if (i == 0) {
                text = "左右切换栏目，下键浏览视频。长按确定可查看详情、播放或收藏。返回键回到顶栏，菜单键刷新当前栏目或管理本机记录。搜索支持拼音联想，也可使用输入法。\n\n" +
                        "播放时左右键快进、快退，长按可加速。上下键或菜单键可调整画质、解码器、弹幕和空降助手。\n\n" +
                        "黑屏时可试 360P 和「兼容软解 · 画布」。播放地址由视频平台提供，有些视频需要更新的设备、登录或其他播放格式。\n\n" +
                        "在空降助手菜单或用遥控器红键标记起点和终点。草稿保存在本机，确认提交或投票后才会发送空降助手用户 ID。关闭后不会查询片段。";
            } else {
                try (java.io.InputStream in = host.getAssets().open("notices/" + files[i])) {
                    text = new String(Transport.bounded(in, 128 * 1024), "UTF-8");
                } catch (java.io.IOException e) {
                    note("无法读取开源许可");
                    about(i, back);
                    return;
                }
            }
            Dialog dialog = new Dialog(host);
            dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
            LinearLayout panel = line(true);
            panel.setPadding(px(28), px(22), px(28), px(22));
            panel.setBackgroundColor(PANEL);
            panel.addView(label(names[i] + "    ·    上下滚动，返回关闭", 24, PEACH, true), FILL, px(50));
            android.widget.ScrollView scroll = new android.widget.ScrollView(host);
            TextView body = label(text, 21, TEXT, false);
            body.setMaxLines(Integer.MAX_VALUE);
            body.setEllipsize(null);
            body.setGravity(Gravity.TOP);
            scroll.addView(body, FILL, WRAP);
            panel.addView(scroll, FILL, px(455));
            dialog.setContentView(panel);
            onBack(dialog, () -> about(i, back));
            show(dialog);
            dialog.getWindow().setLayout(px(918), WRAP);
            scroll.requestFocus();
        }, back);
    }

    private void userMenu(Preferences prefs, Runnable back) {
        Runnable again = () -> userMenu(prefs, back);
        menu("空降助手用户 ID", "贡献和投票关联此 ID，请勿公开或截屏分享。切换前请保管原 ID。",
                new String[]{"返回", "查看或修改用户 ID", "随机生成用户 ID"}, 0, option -> {
            if (option == 2) {
                changeUser(prefs, java.util.UUID.randomUUID().toString().replace("-", ""), again);
            } else if (option == 1) {
                android.widget.EditText input = new android.widget.EditText(host);
                input.setSingleLine(true);
                input.setInputType(android.text.InputType.TYPE_CLASS_TEXT |
                        android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
                input.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(128)});
                input.setText(prefs.communityUser());
                input.selectAll();
                Dialog dialog = new android.app.AlertDialog.Builder(host).setTitle("空降助手用户 ID · 请勿公开")
                        .setView(input).setNegativeButton("取消", (d, i) -> again.run())
                        .setPositiveButton("下一步", (d, i) -> {
                            String id = input.getText().toString().trim();
                            if (!Community.validUser(id)) {
                                note("需输入 30 至 128 位字母或数字");
                                again.run();
                            } else if (!id.equals(prefs.communityUser())) changeUser(prefs, id, again);
                            else again.run();
                        }).create();
                onBack(dialog, again);
                show(dialog);
            } else back.run();
        }, back);
    }

    private void changeUser(Preferences prefs, String id, Runnable back) {
        menu("更换用户 ID？", "贡献和投票不会转移到新 ID，请先自行保存原 ID。",
                new String[]{"取消", "确认更换"}, 0, i -> {
            if (i == 1) {
                prefs.changeUser(id);
                note("用户 ID 已更新");
            }
            back.run();
        }, back);
    }

    void commentsMenu(Preferences prefs, Runnable update, Runnable reload, Runnable back) {
        commentsMenu(prefs, 0, update, reload, back);
    }

    private void commentsMenu(Preferences prefs, int selected, Runnable update, Runnable reload, Runnable back) {
        CommentStyle.Option[] settings = CommentStyle.Option.values();
        boolean canReload = reload != null && prefs.danmaku();
        String[] entries = new String[settings.length + (canReload ? 3 : 2)];
        entries[0] = "弹幕    " + (prefs.danmaku() ? "已开启" : "已关闭");
        for (int i = 0; i < settings.length; i++) {
            CommentStyle.Option option = settings[i];
            entries[i + 1] = option.title + "    " + option.labels[prefs.commentOption(option)];
        }
        entries[settings.length + 1] = "恢复默认样式";
        if (canReload) entries[entries.length - 1] = "重新加载弹幕";
        String hint = prefs.light() ? "精简模式默认最多 4 行。" : "标准模式默认最多 8 行。";
        menu("弹幕设置", hint + "显示范围和字号也会影响行数。播放中可按绿键开关弹幕。",
                entries, selected, i -> {
            Runnable again = () -> commentsMenu(prefs, i, update, reload, back);
            if (i == 0) {
                prefs.set("danmaku", prefs.danmaku() ? 0 : 1);
                if (reload != null) reload.run();
                again.run();
            } else if (i <= settings.length) {
                CommentStyle.Option option = settings[i - 1];
                String subtitle = option == CommentStyle.Option.SPEED ? "新速度从下一条滚动弹幕开始生效。" :
                        option == CommentStyle.Option.ROWS ? "老设备出现卡顿时可减少行数。" : "";
                menu(option.title, subtitle, option.labels, prefs.commentOption(option), choice -> {
                    prefs.set(option.key, choice);
                    if (update != null) update.run();
                    again.run();
                }, again);
            } else if (i == settings.length + 1) {
                menu("恢复默认弹幕样式？", "保留弹幕开关。", new String[]{"取消", "恢复默认"}, 0, answer -> {
                    if (answer == 1) {
                        prefs.resetCommentStyle();
                        if (update != null) update.run();
                    }
                    again.run();
                }, again);
            } else if (reload != null) {
                reload.run();
                note("正在重新加载弹幕");
            }
        }, back);
    }

    void sponsorMenu(Preferences prefs, Runnable changed, Runnable back) {
        sponsorMenu(prefs, 0, changed, back);
    }

    private void sponsorMenu(Preferences prefs, int selected, Runnable changed, Runnable back) {
        int[] modes = prefs.modes();
        String[] options = new String[1 + (prefs.sponsor() ? modes.length + 3 : 0)];
        options[0] = "空降助手    " + (prefs.sponsor() ? "已开启" : "已关闭");
        if (prefs.sponsor()) {
            options[1] = "最短片段时长    " + Preferences.MINIMUM[prefs.option("segmentLimit", 0)];
            options[2] = "用户 ID    修改或随机生成";
            options[3] = "统一设置处理方式";
            for (int i = 0; i < modes.length; i++)
                options[i + 4] = SponsorBlock.LABELS[i] + "    " +
                        ((i == 2 || i == 4) && modes[i] != SponsorBlock.OFF ? "仅显示" :
                        SponsorBlock.MODES[modes[i]]);
        }
        menu("空降助手", "开启后向 bsb.prts.cc 查询当前视频和分 P 的社区标记。播放时按菜单键可查看片段。", options, selected, pos -> {
            Runnable again = () -> sponsorMenu(prefs, pos, changed, back);
            Runnable apply = () -> {
                if (changed != null) changed.run();
                again.run();
            };
            if (pos == 0) {
                prefs.set("sponsor", prefs.sponsor() ? 0 : 1);
                apply.run();
            } else if (pos == 1) {
                menu("最短片段时长", "忽略过短的跳过和静音片段，不影响精彩时刻与全片标记。",
                        Preferences.MINIMUM, prefs.option("segmentLimit", 0), n -> {
                    prefs.set("segmentLimit", n);
                    apply.run();
                }, again);
            } else if (pos == 2) {
                userMenu(prefs, again);
            } else if (pos == 6 || pos == 8) {
                int index = pos - 4;
                menu(SponsorBlock.LABELS[index], "此类标记不自动跳转。", new String[]{"仅显示", "禁用"},
                        modes[index] == SponsorBlock.OFF ? 1 : 0, n -> {
                    prefs.set("segment." + SponsorBlock.KEYS[index], n == 0 ? SponsorBlock.MARK : SponsorBlock.OFF);
                    apply.run();
                }, again);
            } else {
                int index = pos - 4;
                menu(index < 0 ? "所有类型" : SponsorBlock.LABELS[index], "精彩时刻和全片标记只作提示，不会自动跳过整部视频。",
                        SponsorBlock.MODES, index < 0 ? SponsorBlock.ONCE : modes[index], mode -> {
                    for (int i = 0; i < modes.length; i++)
                        if (index < 0 || index == i) prefs.set("segment." + SponsorBlock.KEYS[i], mode);
                    apply.run();
                }, again);
            }
        }, back);
    }
}
