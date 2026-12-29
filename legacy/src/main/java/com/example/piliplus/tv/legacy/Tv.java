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
    Appearance theme;
    static final int FILL = ViewGroup.LayoutParams.MATCH_PARENT, WRAP = ViewGroup.LayoutParams.WRAP_CONTENT;
    private final Activity host;
    private final Preferences preferences;
    private final float scale;
    private Toast toast;
    private final java.util.Set<Dialog> windows = new java.util.HashSet<>();
    private Runnable unregisterBack;
    private boolean closed;

    private final boolean player;

    Tv(Activity host, Preferences prefs) { this(host,prefs,false); }

    Tv(Activity host,Preferences prefs,boolean player) {
        this.player=player;
        this.host = host;
        preferences=prefs;
        applyTheme(prefs);
        DisplayMetrics d = host.getResources().getDisplayMetrics();
        scale = Math.min(d.widthPixels / 1280f, d.heightPixels / 720f);
    }

    void applyTheme(Preferences prefs) {
        int mode = prefs.option("appearance",0);
        int palette = prefs.option("accent",Appearance.BROWN);
        int seed = palette < Appearance.SEEDS.length ? Appearance.SEEDS[palette] : prefs.customColor();
        if (palette == Appearance.SYSTEM && android.os.Build.VERSION.SDK_INT >= 31)
            seed = SystemPalette.accent(host);
        int config = host.getResources().getConfiguration().uiMode;
        boolean night = (config & android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
                android.content.res.Configuration.UI_MODE_NIGHT_YES;
        theme = new Appearance(mode,night,seed,prefs.option("fontScale",1));
    }

    private static class SystemPalette {
        @android.annotation.TargetApi(31)
        static int accent(Activity host) {
            return host.getColor(android.R.color.system_accent1_500);
        }
    }

    static boolean systemBack(int key) {
        return android.os.Build.VERSION.SDK_INT >= 33 && key == KeyEvent.KEYCODE_BACK;
    }

    void bindBack(Runnable action) {
        if (android.os.Build.VERSION.SDK_INT >= 33)
            unregisterBack = BackGesture.register(host, action);
    }

    boolean showingDialog() {
        for(Dialog dialog:windows) if(dialog.isShowing()) return true;
        return false;
    }

    void show(Dialog dialog) { show(dialog,null); }

    void show(Dialog dialog,Runnable cleanup) {
        if (closed || host.isFinishing()) return;
        // A child menu leaves settings visible underneath. Its return callback
        // builds a new panel with up-to-date labels and theme.
        if (dialog instanceof SettingsPanel) {
            for (Dialog previous : windows.toArray(new Dialog[0]))
                if (previous instanceof SettingsPanel && previous.isShowing()) previous.dismiss();
        }
        windows.add(dialog);
        dialog.setOnDismissListener(d -> { windows.remove(dialog); if(cleanup!=null) cleanup.run(); });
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
        text.setTextSize(TypedValue.COMPLEX_UNIT_PX, px(size * theme.font));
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

    void interaction(String message,VideoAction.Kind kind) {
        if(closed || host.isFinishing()) return;
        if(kind==null || preferences.light()) { note(message); return; }
        if(toast!=null) toast.cancel();
        toast=InteractionNote.create(this,host,kind,message);
        toast.show();
    }

    interface Choice { void pick(int position); }

    // Only a genuine cancellation goes back a level. Dismissing a menu to
    // apply a selection, start video, or destroy the host must not reopen it.
    void onBack(Dialog dialog, Runnable back) {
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
        final ListView list;
        private final TextView description;
        private TextView footer;
        private android.widget.ProgressBar meter;
        private String[] rows;
        private Choice choice;
        private MenuKeyPress menuKey;
        boolean stayOpen;
        private final Tv tv;

        MenuDialog(Tv tv, String[] options, Choice choice) {
            super(tv.host);
            this.tv = tv;
            rows = options;
            this.choice = choice;
            list = new ListView(tv.host);
            description = tv.label("", 20, tv.theme.muted, false);
            description.setMaxLines(3);
            description.setPadding(0, tv.px(7), 0, 0);
        }

        void progress(int percent) {
            if(!isShowing()) return;
            if(meter==null) {
                meter=new android.widget.ProgressBar(tv.host,null,android.R.attr.progressBarStyleHorizontal);
                meter.setIndeterminate(false);
                meter.setMax(100);
                android.graphics.drawable.ClipDrawable fill=new android.graphics.drawable.ClipDrawable(
                        tv.shape(tv.theme.accent,6),Gravity.START,android.graphics.drawable.ClipDrawable.HORIZONTAL);
                android.graphics.drawable.LayerDrawable layers=new android.graphics.drawable.LayerDrawable(
                        new android.graphics.drawable.Drawable[]{tv.shape(tv.theme.selector,6),fill});
                layers.setId(0,android.R.id.background);
                layers.setId(1,android.R.id.progress);
                meter.setProgressDrawable(layers);
                meter.setPadding(0,0,0,0);
                LinearLayout parent=(LinearLayout)description.getParent();
                LinearLayout.LayoutParams box=new LinearLayout.LayoutParams(FILL,tv.px(12));
                box.topMargin=tv.px(12);
                parent.addView(meter,parent.indexOfChild(list),box);
            }
            meter.setProgress(percent);
        }

        void richDescription(CharSequence text) { description.setText(text); }

        private void hint(int index) {
            if (footer == null) return;
            String prefix = rows.length > 7
                    ? (Math.max(0, index) + 1) + " / " + rows.length + "    ↑↓ 选择    ←→ 翻页"
                    : "↑↓ 选择";
            footer.setText(prefix + "    确认 应用    返回 关闭");
        }

        // Leave the discussion list's right-key preview and long press handling alone.
        private boolean page(int key, KeyEvent event) {
            if (footer == null) return false;
            boolean left = key == KeyEvent.KEYCODE_DPAD_LEFT;
            boolean previous = left || key == KeyEvent.KEYCODE_PAGE_UP;
            if (!previous && key != KeyEvent.KEYCODE_DPAD_RIGHT && key != KeyEvent.KEYCODE_PAGE_DOWN)
                return false;
            if (rows.length <= 7) {
                if (left && event.getAction() == KeyEvent.ACTION_UP && !event.isCanceled()) cancel();
            } else if (event.getAction() == KeyEvent.ACTION_DOWN) {
                int count = Math.max(1, list.getLastVisiblePosition() - list.getFirstVisiblePosition());
                int next = Math.max(0, Math.min(rows.length - 1,
                        list.getSelectedItemPosition() + (previous ? -count : count)));
                list.setSelectionFromTop(next, Math.max(0, (list.getHeight() - tv.px(68)) / 2));
            }
            return true;
        }

        private void describe(String subtitle) {
            boolean visible = subtitle != null && !subtitle.isEmpty();
            description.setVisibility(visible ? View.VISIBLE : View.GONE);
            if (visible && !subtitle.contentEquals(description.getText())) description.setText(subtitle);
        }

        void focusFirst() { focusAt(0); }

        void onMenuHold(Runnable action) {
            menuKey = new MenuKeyPress(list, null, () -> {
                if (isShowing() && list.hasWindowFocus()) action.run();
            });
        }

        @Override public void onWindowFocusChanged(boolean focused) {
            if (!focused && menuKey != null) menuKey.cancel();
            super.onWindowFocusChanged(focused);
        }

        void focusAt(int index) {
            list.post(() -> {
                if (!isShowing()) return;
                list.requestFocusFromTouch();
                list.setSelection(index);
            });
        }

        void update(String subtitle, String[] options, Choice handler) {
            if (!isShowing()) return;
            if (handler != null) choice = handler;
            describe(subtitle);
            if (java.util.Arrays.equals(rows, options)) return;
            int old = list.getSelectedItemPosition();
            int next = stayOpen ? Math.min(old, options.length - 1) : menuSelection(rows, old, options);
            View selected = list.getSelectedView();
            int y = selected == null ? 0 : Math.max(0, selected.getTop() - list.getPaddingTop());
            int visible = Math.min(6, rows.length);
            rows = options;
            hint(next);
            list.setVerticalScrollBarEnabled(footer == null && rows.length > 6);
            if (footer == null && visible != Math.min(6, rows.length)) {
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
        return menu(title,subtitle,options,initial,choice,back,null,null);
    }

    @SuppressWarnings("deprecation")
    private TextView drawerRow() {
        TextView row = label("", 19, theme.text, false);
        int[][] states = {{android.R.attr.state_selected}, {android.R.attr.state_pressed}, {}};
        int[] colors = {theme.onAccent, theme.onAccent, theme.text};
        row.setTextColor(new android.content.res.ColorStateList(states, colors));
        android.graphics.drawable.StateListDrawable tiles = new android.graphics.drawable.StateListDrawable();
        tiles.addState(states[0], shape(theme.accent, 13));
        tiles.addState(states[1], shape(theme.accent, 13));
        tiles.addState(states[2], shape(theme.surface, 13));
        row.setBackgroundDrawable(tiles);
        row.setMinHeight(px(60));
        row.setMaxLines(2);
        row.setPadding(px(17), px(5), px(17), px(5));
        return row;
    }

    MenuDialog menu(String title, String subtitle, String[] options, int initial, Choice choice, Runnable back,
                    ReplyPage page,ReplyPage.Post root) {
        boolean discussion=page!=null;
        // A confirmation or a progress report needs room for longer explanatory text.
        boolean drawer = !discussion && options.length > 1 &&
                !(options.length == 2 && ("取消".equals(options[0]) || (title != null && title.endsWith("？"))));
        boolean wide = (title != null && title.length() > 24) || (subtitle != null && subtitle.length() > 42);
        for (String option : options) if (option != null && option.length() > 28) { wide = true; break; }
        ReplyMedia media=discussion?new ReplyMedia():null;
        MenuDialog dialog = new MenuDialog(this, options, choice);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        Window window = dialog.getWindow();
        window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        window.setWindowAnimations(0);
        if (drawer) {
            window.setGravity(Gravity.RIGHT | Gravity.CENTER_VERTICAL);
            if (player) window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            else window.setDimAmount(.54f);
        } else if (player) {
            window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            window.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
            android.view.WindowManager.LayoutParams params = window.getAttributes();
            params.x = px(36);
            window.setAttributes(params);
        }
        LinearLayout panel = line(true);
        if (drawer) {
            panel.setPadding(px(32), px(36), px(32), px(24));
            panel.setBackgroundColor(theme.panel);
            dialog.description.setMaxLines(4);
            dialog.description.setTextSize(TypedValue.COMPLEX_UNIT_PX, px(17 * theme.font));
        } else {
            panel.setPadding(px(24), px(18), px(24), px(18));
            paint(panel, theme.panel, 20);
            if (player) ((GradientDrawable) panel.getBackground()).setStroke(px(2), theme.accent);
        }
        TextView header = label(title, drawer ? 28 : 30, theme.text, true);
        header.setMaxLines(2);
        panel.addView(header, FILL, WRAP);
        dialog.describe(subtitle);
        panel.addView(dialog.description, FILL, WRAP);
        final ListView list = dialog.list;
        list.setCacheColorHint(Color.TRANSPARENT);
        list.setDivider(drawer ? new ColorDrawable(Color.TRANSPARENT) : null);
        if (drawer) list.setDividerHeight(px(7));
        list.setVerticalScrollBarEnabled(!drawer && options.length > 6);
        list.setScrollbarFadingEnabled(false);
        list.setSelector(drawer ? new ColorDrawable(Color.TRANSPARENT) : shape(theme.selector, 11));
        list.setPadding(0, px(drawer ? 21 : 14), 0, px(4));
        list.setAdapter(new BaseAdapter() {
            public int getCount() { return dialog.rows.length; }
            public Object getItem(int i) { return dialog.rows[i]; }
            public long getItemId(int i) { return i; }
            public View getView(int i, View view, ViewGroup parent) {
                TextView text = view != null ? (TextView) view :
                        drawer ? drawerRow() : label("", 24, theme.text, false);
                text.setText(dialog.rows[i]);
                if(drawer) return text;
                if(discussion) {
                    media.bind(text,page.postAt(root,i));
                    text.setMinHeight(px(84));
                    text.setMaxLines(2);
                    text.setEllipsize(android.text.TextUtils.TruncateAt.END);
                } else text.setHeight(px(56));
                text.setPadding(px(16), 0, px(16), 0);
                return text;
            }
        });
        list.setOnItemClickListener((parent, view, position, id) -> {
            if (position < 0 || position >= dialog.rows.length) return;
            if (!dialog.stayOpen) dialog.dismiss();
            dialog.choice.pick(position);
        });
        if (drawer) {
            panel.addView(list, flex(true));
            dialog.footer = label("", 15, theme.muted, false);
            dialog.footer.setGravity(Gravity.CENTER);
            panel.addView(dialog.footer, FILL, px(36));
            dialog.hint(initial);
            list.setOnItemSelectedListener(new android.widget.AdapterView.OnItemSelectedListener() {
                public void onItemSelected(android.widget.AdapterView<?> parent, View view, int pos, long id) {
                    dialog.hint(pos);
                }
                public void onNothingSelected(android.widget.AdapterView<?> parent) {}
            });
        } else {
            panel.addView(list, FILL, px(18 + Math.min(discussion?4:6, options.length) * (discussion?84:56)));
        }
        dialog.setContentView(panel);
        onBack(dialog, back);
        dialog.setOnKeyListener((d, key, event) -> {
            if (dialog.menuKey != null && dialog.menuKey.handle(event)) return true;
            if (dialog.page(key, event)) return true;
            // Some TV remotes deliver FLAG_LONG_PRESS before ListView's own timer.
            if(event.getAction()==KeyEvent.ACTION_DOWN && event.isLongPress() &&
                    (key==KeyEvent.KEYCODE_DPAD_CENTER || key==KeyEvent.KEYCODE_ENTER ||
                     key==KeyEvent.KEYCODE_BUTTON_A) && dialog.list.hasFocus()) {
                android.widget.AdapterView.OnItemLongClickListener listener=dialog.list.getOnItemLongClickListener();
                int selected=dialog.list.getSelectedItemPosition();
                if(listener!=null && selected>=0 && listener.onItemLongClick(dialog.list,
                        dialog.list.getSelectedView(),selected,dialog.list.getSelectedItemId())) return true;
            }
            if (dialog.stayOpen && key == KeyEvent.KEYCODE_MENU) {
                if (event.getAction() == KeyEvent.ACTION_DOWN) dialog.focusFirst();
                return true;
            }
            if (key != KeyEvent.KEYCODE_BUTTON_B && key != KeyEvent.KEYCODE_ESCAPE) return false;
            if (event.getAction() == KeyEvent.ACTION_UP && !event.isCanceled()) dialog.cancel();
            return true;
        });
        show(dialog,discussion?media::close:null);
        if(root!=null) media.bind(dialog.description,root);
        int drawerWidth = wide ? 734 : Math.round(490 * Math.max(1f, theme.font));
        window.setLayout(px(drawer ? drawerWidth : player ? 654 : 766), drawer ? FILL : WRAP);
        dialog.focusAt(Math.max(0, Math.min(initial, options.length - 1)));
        return dialog;
    }

    void about(Runnable back) { about(0, back); }

    private void about(int selected, Runnable back) {
        String[] names = {"使用说明", "源码与第三方组件", "GNU GPL 3.0", "FFmpeg · LGPL 2.1",
                "Apache 2.0", "Conscrypt"};
        String[] files = {"", "Components.txt", "GPL-3.0.txt", "LGPL-2.1.txt", "Apache-2.0.txt", "Conscrypt.txt"};
        menu("PiliPlus TV 兼容版  " + BuildConfig.VERSION_NAME,
                "面向旧版 Android 电视。独立存储，支持扫码登录与单文件 MP4 播放。", names, selected, i -> {
            String text;
            if (i == 0) {
                text = "左右切换栏目，下键浏览视频。长按确定可查看详情、播放或收藏。返回键回到顶栏，菜单键刷新当前栏目或管理本机记录。在本机或云端观看记录中，长按菜单键可直接搜索。搜索支持拼音联想，也可使用输入法。\n\n" +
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
            panel.setBackgroundColor(theme.panel);
            panel.addView(label(names[i] + "    ·    上下滚动，返回关闭", 24, theme.accent, true), FILL, px(50));
            android.widget.ScrollView scroll = new android.widget.ScrollView(host);
            TextView body = label(text, 21, theme.text, false);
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

    void gallery(ReplyPage.Post post) { gallery(post.images,false); }

    void privatePhoto(String url) { gallery(java.util.Collections.singletonList(url),true); }

    private void gallery(java.util.List<String> images,boolean secure) {
        if(images==null || images.isEmpty() || images.get(0)==null || images.get(0).isEmpty()) {
            note("暂无可查看的图片");
            return;
        }
        Dialog box=new Dialog(host);
        box.requestWindowFeature(Window.FEATURE_NO_TITLE);
        LinearLayout panel=line(true);
        panel.setBackgroundColor(Color.BLACK);
        android.widget.ImageView image=new android.widget.ImageView(host);
        image.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
        panel.addView(image,flex(true));
        TextView hint=label("",20,Color.WHITE,false);
        hint.setGravity(Gravity.CENTER);
        panel.addView(hint,FILL,px(46));
        box.setContentView(panel);
        if(secure) box.getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE);
        ReplyMedia.Gallery viewer=new ReplyMedia.Gallery(image,hint,images);
        box.setOnKeyListener((d,key,event)->{
            if(!arrow(key) && !ok(key)) return false;
            if(event.getAction()==KeyEvent.ACTION_DOWN) {
                int dx=key==KeyEvent.KEYCODE_DPAD_LEFT?1:key==KeyEvent.KEYCODE_DPAD_RIGHT?-1:0;
                int dy=key==KeyEvent.KEYCODE_DPAD_UP?1:key==KeyEvent.KEYCODE_DPAD_DOWN?-1:0;
                if(ok(key)) { if(event.getRepeatCount()==0) viewer.confirm(); }
                else if(viewer.zoom) viewer.move(dx,dy);
                else if(dx!=0 && images.size()>1 && event.getRepeatCount()==0) viewer.show(viewer.at-dx);
            }
            return true;
        });
        box.getWindow().setBackgroundDrawable(new ColorDrawable(Color.BLACK));
        box.getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        box.getWindow().setDimAmount(1f);
        box.getWindow().setFlags(android.view.WindowManager.LayoutParams.FLAG_FULLSCREEN,
                android.view.WindowManager.LayoutParams.FLAG_FULLSCREEN);
        show(box,viewer::close);
        box.getWindow().setLayout(FILL,FILL);
        viewer.show(0);
    }

    void readPost(ReplyPage.Post post,Runnable back) {
        reader(post.author+"    "+post.date+"    "+post.likes+" 赞",post.text,post,null,back);
    }

    Dialog reader(String title,String text,ReplyPage.Post post,Runnable chapters,Runnable back) {
        Dialog dialog=new Dialog(host);
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE);
        LinearLayout panel=line(true);
        panel.setPadding(px(28),px(22),px(28),px(22));
        panel.setBackgroundColor(theme.panel);
        panel.addView(label(title,22,theme.accent,true),FILL,px(50));
        android.widget.ScrollView scroll=new android.widget.ScrollView(host);
        TextView body=label(text,21,theme.text,false);
        body.setMaxLines(Integer.MAX_VALUE);
        body.setEllipsize(null);
        body.setGravity(Gravity.TOP);
        ReplyMedia media=new ReplyMedia();
        scroll.addView(body,FILL,WRAP);
        panel.addView(scroll,FILL,px(360));
        if(chapters!=null) {
            panel.addView(label("上下滚动    确定查看分段跳转",21,theme.accent,true),FILL,px(46));
            dialog.setOnKeyListener((d,key,event)->{
                if(!ok(key)) return false;
                if(event.getAction()==KeyEvent.ACTION_UP && !event.isCanceled()) {
                    dialog.dismiss();
                    chapters.run();
                }
                return true;
            });
        } else if(post!=null && !post.livePhotos.isEmpty() && preferences.option("livePhoto",1)==1) {
            String info=(post.images.isEmpty()?"":"图片 "+post.images.size()+" 张    ")+"Live Photo "+post.livePhotos.size()+" 张";
            panel.addView(label("确定查看    "+info,21,theme.accent,true),FILL,px(46));
            dialog.setOnKeyListener((d,key,event)->{
                if(!ok(key)) return false;
                if(event.getAction()==KeyEvent.ACTION_UP && !event.isCanceled()) {
                    if(post.images.isEmpty()) new LivePhoto(host,this,post.livePhotos).open();
                    else menu("查看媒体",info,new String[]{"查看图片","Live Photo"},0,i->{
                        if(i==0) gallery(post);
                        else new LivePhoto(host,this,post.livePhotos).open();
                    });
                }
                return true;
            });
        } else if(post!=null && !post.images.isEmpty()) {
            panel.addView(label("确定查看图片    共 "+post.images.size()+" 张",21,theme.accent,true),FILL,px(46));
            dialog.setOnKeyListener((d,key,event)->{
                if(!ok(key)) return false;
                if(event.getAction()==KeyEvent.ACTION_UP && !event.isCanceled()) gallery(post);
                return true;
            });
        }
        dialog.setContentView(panel);
        onBack(dialog,back);
        show(dialog,media::close);
        if(post!=null) media.bind(body,post);
        dialog.getWindow().setLayout(px(918),WRAP);
        scroll.requestFocus();
        return dialog;
    }

    private void userMenu(Preferences prefs, Runnable back) {
        Runnable again = () -> userMenu(prefs, back);
        menu("空降助手用户 ID", "请勿公开或截屏分享。更换前请保管原 ID。当前服务 "+prefs.communityService().name,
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

    void commentsMenu(Preferences prefs, Runnable update, Runnable reload, Runnable filter, Runnable back) {
        commentsMenu(prefs, 0, update, reload, filter, back);
    }

    private void commentsMenu(Preferences prefs, int selected, Runnable update, Runnable reload, Runnable filter, Runnable back) {
        CommentStyle.Option[] settings = CommentStyle.Option.values();
        boolean canReload = reload != null && prefs.danmaku();
        String[] entries = new String[settings.length + (canReload ? 4 : 3)];
        entries[0] = "弹幕    " + (prefs.danmaku() ? "已开启" : "已关闭");
        for (int i = 0; i < settings.length; i++) {
            CommentStyle.Option option = settings[i];
            entries[i + 1] = option.title + "    " + option.labels[prefs.commentOption(option)];
        }
        entries[settings.length + 1] = "弹幕屏蔽";
        entries[settings.length + 2] = "恢复默认样式";
        if (canReload) entries[entries.length - 1] = "重新加载弹幕";
        String hint = prefs.light() ? "精简模式默认最多 4 行。" : "标准模式默认最多 8 行。";
        menu("弹幕设置", hint + "显示范围和字号也会影响行数。播放中可按绿键开关弹幕。",
                entries, selected, i -> {
            Runnable again = () -> commentsMenu(prefs, i, update, reload, filter, back);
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
                filterMenu(prefs,filter,again,0);
            } else if (i == settings.length + 2) {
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

    private void filterMenu(Preferences prefs, Runnable apply, Runnable back, int selected) {
        CommentFilter rules = prefs.filter();
        String[] labels = new String[3 + rules.keywords.size()];
        labels[0] = "屏蔽彩色弹幕    " + (rules.colors ? "开" : "关");
        labels[1] = "合并重复弹幕    " + (rules.duplicates ? "开" : "关");
        labels[2] = "添加屏蔽词    " + rules.keywords.size() + " / " + CommentFilter.LIMIT;
        for (int n = 0; n < rules.keywords.size(); n++) labels[n+3] = "移除    " + rules.keywords.get(n);
        menu("弹幕屏蔽","合并 10 秒内的相同内容。关键词按原文匹配，不区分大小写。",labels,selected,i -> {
            Runnable again = () -> filterMenu(prefs,apply,back,i);
            Runnable changed = () -> {
                if (apply != null) apply.run();
                again.run();
            };
            if (i < 2) {
                String key = i == 0 ? "blockColors" : "blockRepeat";
                prefs.set(key,1-prefs.option(key,0));
                changed.run();
            } else if (i == 2) {
                SearchKeyboard.Input add = value -> {
                    if (CommentFilter.add(rules.keywords,value)) {
                        prefs.blockedWords(rules.keywords);
                        changed.run();
                    } else {
                        note("关键词为空、过长、已存在或已达到数量上限");
                        again.run();
                    }
                };
                SearchKeyboard keyboard = new SearchKeyboard(host,this,prefs,"",Runnable::run,add,text -> {
                    android.widget.EditText field = new android.widget.EditText(host);
                    field.setSingleLine(true);
                    field.setText(text);
                    field.setSelection(text.length());
                    field.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(40)});
                    Dialog dialog = new android.app.AlertDialog.Builder(host).setTitle("添加屏蔽词")
                            .setView(field).setPositiveButton("保存",(d,j) -> add.accept(field.getText().toString()))
                            .setNegativeButton("取消",(d,j) -> again.run()).create();
                    onBack(dialog,again);
                    show(dialog);
                },true,true);
                onBack(keyboard,again);
                show(keyboard);
            } else {
                menu("移除屏蔽词？", rules.keywords.get(i-3),new String[]{"取消","移除"},0,answer -> {
                    if (answer == 1) {
                        rules.keywords.remove(i-3);
                        prefs.blockedWords(rules.keywords);
                        changed.run();
                    } else again.run();
                },again);
            }
        },back);
    }

    void remote(Preferences prefs,int selected,Runnable back) {
        String[] seek = {"5 秒","10 秒","15 秒","30 秒","60 秒"};
        String[] hide = {"2 秒","4.2 秒","6 秒","10 秒","15 秒"};
        String[] actions = {"左右快进步长    " + seek[prefs.option("seekSeconds",1)],
                "长按快进逐级加速    " + (prefs.option("accelerate",1) == 1 ? "开" : "关"),
                "播放时上下键    " + Preferences.UP_DOWN[prefs.option("upDown",0)],
                "控件自动隐藏    " + hide[prefs.option("hideMs",1)],
                "首页页签首尾循环    " + (prefs.option("wrapTabs",0) == 1 ? "开" : "关")};
        menu("遥控器","播放时菜单键始终打开设置，绿键切换弹幕，红键标记空降片段。",actions,selected,i -> {
            Runnable again = () -> remote(prefs,i,back);
            if (i == 1 || i == 4) {
                String key = i == 1 ? "accelerate" : "wrapTabs";
                prefs.set(key,1-prefs.option(key,i == 1 ? 1 : 0));
                again.run();
                return;
            }
            String key = i == 0 ? "seekSeconds" : i == 2 ? "upDown" : "hideMs";
            String[] options = i == 0 ? seek : i == 2 ? Preferences.UP_DOWN : hide;
            menu(i == 0 ? "左右快进步长" : i == 2 ? "播放时上下键" : "控件自动隐藏",
                    "",options,prefs.option(key,i == 2 ? 0 : 1),n -> {
                prefs.set(key,n);
                again.run();
            },again);
        },back);
    }

    void loudness(Preferences prefs,Runnable apply,Runnable back,int focus,String status) {
        int mode=prefs.option("loudMode",0),target=prefs.option("loudTarget",1),limit=prefs.option("loudLimit",2);
        String[] rows={"模式    "+Loudness.MODES[mode],"目标响度    "+Loudness.TARGETS[target]+" dB",
                "软解最大增益    +"+Loudness.LIMITS[limit]+" dB"};
        menu("音量均衡",status,rows,focus,i->{
            Runnable here=()->loudness(prefs,apply,back,i,status);
            String[] choices=Loudness.MODES;
            if(i>0) {
                int[] values=i==1?Loudness.TARGETS:Loudness.LIMITS;
                choices=new String[values.length];
                for(int j=0;j<values.length;j++) choices[j]=values[j]+" dB";
            }
            menu(i==0?"模式":i==1?"目标响度":"软解最大增益","系统解码仅降低过响音轨。动态均衡需兼容软解。",choices,
                i==0?mode:i==1?target:limit,n->{
                    prefs.set(i==0?"loudMode":i==1?"loudTarget":"loudLimit",n);
                    if(apply!=null) apply.run();
                    here.run();
                },here);
        },back);
    }

    void playbackDisplay(Preferences prefs, Runnable apply, Runnable back, int selected) {
        String[] keys = {"thinProgress", "commentHeat", "systemClock", "viewerCount"};
        String[] labels = {"进度条常驻", "弹幕热力峰图", "系统时间", "在线人数","音量均衡"};
        for (int i = 0; i < keys.length; i++)
            labels[i] += prefs.option(keys[i],0) == 1 ? "    已开启" : "    已关闭";
        menu("播放界面", "热力图根据已加载弹幕统计。在线人数每分钟更新一次。",labels,selected,i -> {
            if(i==4) {
                loudness(prefs,apply,()->playbackDisplay(prefs,apply,back,i),0,"片源均衡依赖响度数据，动态均衡使用兼容软解。");
                return;
            }
            prefs.set(keys[i],1-prefs.option(keys[i],0));
            if (apply != null) apply.run();
            playbackDisplay(prefs,apply,back,i);
        },back);
    }

    private void communityAddress(Preferences prefs,Runnable apply,Runnable back) {
        CommunityEndpoint current=prefs.communityService();
        Runnable again=()->communityAddress(prefs,apply,back);
        MenuDialog panel=menu("服务器地址",current.base+"\n切换后使用独立的空降助手用户 ID。返回原地址可继续使用原 ID。",
                new String[]{"返回","自定义 HTTPS 地址","恢复默认    bsb.prts.cc","服务器状态"},0,i->{
            if(i==0) { back.run(); return; }
            if(i==3) { communityInfo(current,null,again); return; }
            if(i==2) { confirmAddress(prefs,CommunityEndpoint.DEFAULT,apply,again); return; }
            android.widget.EditText input=new android.widget.EditText(host);
            input.setSingleLine(true);
            input.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_URI |
                    android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
            input.setText(current.base);
            input.selectAll();
            android.app.AlertDialog dialog=new android.app.AlertDialog.Builder(host)
                    .setTitle("服务器地址 · HTTPS")
                    .setView(input).setNegativeButton("取消",(d,n)->again.run()).setPositiveButton("下一步",null).create();
            onBack(dialog,again);
            show(dialog);
            if(!dialog.isShowing()) return;
            View nextButton=dialog.getButton(android.content.DialogInterface.BUTTON_POSITIVE);
            input.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_DONE);
            input.setNextFocusDownId(nextButton.getId());
            input.setOnEditorActionListener((v,action,event)->{
                if(action!=android.view.inputmethod.EditorInfo.IME_ACTION_DONE && (event==null || event.getKeyCode()!=KeyEvent.KEYCODE_ENTER))
                    return false;
                if(event==null || event.getAction()==KeyEvent.ACTION_UP) nextButton.performClick();
                return true;
            });
            input.setOnFocusChangeListener((v,focused)->{
                if(!focused) {
                    android.view.inputmethod.InputMethodManager keyboard=(android.view.inputmethod.InputMethodManager)
                            host.getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
                    if(keyboard!=null) keyboard.hideSoftInputFromWindow(input.getWindowToken(),0);
                }
            });
            nextButton.setOnClickListener(v->{
                CommunityEndpoint next=CommunityEndpoint.parse(input.getText().toString());
                if(next==null) { input.setError("请填 HTTPS 地址，不含用户名、密码、查询参数或片段"); return; }
                dialog.dismiss();
                confirmAddress(prefs,next,apply,again);
            });
        },back);
        panel.description.setMaxLines(7);
    }

    private void confirmAddress(Preferences prefs,CommunityEndpoint next,Runnable apply,Runnable back) {
        if(prefs.communityService().base.equals(next.base)) { note("已在使用该服务器"); back.run(); return; }
        MenuDialog prompt=menu("切换空降助手服务器？",next.base+
                "\n开启时会发送视频编号和分 P 编号。查询贡献或提交操作会附带该站用户 ID。请仅使用可信服务。",
                new String[]{"取消","确认切换"},0,i->{
            if(i==0) back.run();
            else { prefs.communityService(next); apply.run(); }
        },back);
        prompt.description.setMaxLines(10);
    }

    private void communityStats(Preferences prefs,Runnable back) {
        CommunityEndpoint server=prefs.communityService();
        MenuDialog ask=menu("您的信息",server.base+"\n仅在确认后向该服务器发送空降助手用户 ID，查询贡献统计。",
                new String[]{"取消","查询贡献统计"},0,i->{
            if(i==0 || !server.base.equals(prefs.communityService().base)) { back.run(); return; }
            communityInfo(server,prefs.communityUser(server),back);
        },back);
        ask.description.setMaxLines(9);
    }

    private void communityInfo(CommunityEndpoint server,String user,Runnable back) {
        Community task=new Community(server);
        MenuDialog panel=menu(user==null?"服务器状态":"您的信息",user==null?"正在查询服务器状态…":"正在查询贡献统计…",
                new String[]{"取消"},0,n->back.run(),back);
        panel.setOnDismissListener(dialog->{ windows.remove(panel); task.net.cancel(); });
        new Thread(()->{
            String result;
            try { result=user==null?task.status():task.stats(user); }
            catch(Exception | OutOfMemoryError error) { result=Transport.explain(error); }
            String text=result;
            host.runOnUiThread(()->{
                if(closed || !panel.isShowing()) return;
                panel.description.setMaxLines(6);
                panel.update(text,new String[]{"返回"},null);
            });
        },"LegacyCommunityInfo").start();
    }

    private String blockRoute() {
        switch(CommunityRoutes.mode()) {
            case PROXY: return "HTTP 代理";
            case ONLY_FOUR: return "仅 IPv4";
            case PREFER_SIX: return "优先 IPv6，IPv4 备用";
            default: return "自动";
        }
    }

    private void diagnoseCommunity(CommunityEndpoint server,Runnable back) {
        Transport net = new Transport();
        boolean proxy=CommunityRoutes.mode()==CommunityRoutes.Mode.PROXY;
        boolean onlyFour=CommunityRoutes.mode()==CommunityRoutes.Mode.ONLY_FOUR;
        String[] rows = proxy?new String[]{"代理检测中…","目标地址由代理解析"}:
                new String[]{"IPv4 检测中…",onlyFour?"已开启仅使用 IPv4，未测试 IPv6":"IPv6 检测中…"};
        String hint = "仅查询固定测试视频，不发送用户 ID 或投票。HTTP 404 表示已连通但未找到片段。";
        Runnable leave = () -> { net.cancel(); back.run(); };
        String[] options={"返回","查看完整线路耗时"};
        MenuDialog panel = menu("空降助手 · 连接诊断", hint + "\n" + rows[0] + "\n" + rows[1],
                options,0,i->{},leave);
        panel.description.setMaxLines(7);
        panel.stayOpen=true;
        panel.update(hint+"\n"+rows[0]+"\n"+rows[1],options,i->{
            if(i==0) { panel.dismiss(); leave.run(); }
            else {
                String recent=CommunityRoutes.recent.lines();
                reader("空降助手 · 线路耗时",rows[0]+"\n\n"+rows[1]+
                        (recent.isEmpty()?"":"\n\n最近请求（最新在前）\n"+recent),null,null,null);
            }
        });
        panel.setOnDismissListener(dialog -> {
            windows.remove(panel);
            net.cancel();
        });
        for (int i = 0; i < (proxy||onlyFour?1:2); i++) {
            final int index = i;
            new Thread(() -> {
                String report = CommunityRoutes.probe(net, index == 1,server);
                host.runOnUiThread(() -> {
                    if (closed || !panel.isShowing()) return;
                    rows[index] = report;
                    panel.update(hint + "\n" + rows[0] + "\n" + rows[1],
                            options,null);
                });
            }, "LegacyCommunityProbe").start();
        }
    }

    void sponsorMenu(Preferences prefs, Runnable changed, Runnable back) {
        sponsorMenu(prefs, 0, changed, back);
    }

    private void sponsorMenu(Preferences prefs, int selected, Runnable changed, Runnable back) {
        int[] modes = prefs.modes();
        String[] options = new String[1 + (prefs.sponsor() ? modes.length + 7 : 0)];
        options[0] = "空降助手    " + (prefs.sponsor() ? "已开启" : "已关闭");
        if (prefs.sponsor()) {
            options[1] = "最短片段时长    " + Preferences.MINIMUM[prefs.option("segmentLimit", 0)];
            options[2] = "用户 ID    修改或随机生成";
            options[3] = "统一设置处理方式";
            options[options.length - 4] = "网络线路    "+blockRoute();
            options[options.length - 3] = "您的信息    贡献统计";
            options[options.length - 2] = "服务器地址    "+prefs.communityService().name;
            options[options.length - 1] = "连接诊断    "+blockRoute();
            for (int i = 0; i < modes.length; i++)
                options[i + 4] = SponsorBlock.LABELS[i] + "    " +
                        ((i == 2 || i == 4) && modes[i] != SponsorBlock.OFF ? "仅显示" :
                        SponsorBlock.MODES[modes[i]]);
        }
        menu("空降助手", "开启后向 "+prefs.communityService().name+" 查询视频和分 P 标记。播放时按菜单键可查看片段。", options, selected, pos -> {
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
            } else if (pos == options.length - 4) {
                if(Transport.routing.mode==2) { note("当前由 HTTP 代理解析目标地址"); again.run(); return; }
                menu("空降助手网络线路","仅影响空降助手。优先 IPv6 时若无可用地址或 250 毫秒未连通，会同时尝试 IPv4。",
                        new String[]{Transport.ipv4Only?"跟随网络设置（仅 IPv4）":"跟随网络设置（自动）",
                        "优先 IPv6，IPv4 备用"},CommunityRoutes.preferSix?1:0,n->{
                    CommunityRoutes.preferSix=n==1;
                    prefs.set("communityIPv6",n);
                    again.run();
                },again);
            } else if (pos == options.length - 3) {
                communityStats(prefs,again);
            } else if (pos == options.length - 2) {
                communityAddress(prefs,apply,again);
            } else if (pos == options.length - 1) {
                diagnoseCommunity(prefs.communityService(),again);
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
