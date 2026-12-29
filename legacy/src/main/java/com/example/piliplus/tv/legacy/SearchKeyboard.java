package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.Dialog;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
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
    SearchKeyboard directVideo(Input action) { direct=action; return this; }
    private final Executor worker;
    private final Runnable request = this::suggest;
    private Catalog pending;
    private final boolean filter, cloud;
    private final Board board;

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
        this.tv = tv;
        this.prefs = prefs;
        this.submit = submit;
        this.system = system;
        this.worker = worker;
        keys = new SearchKeys(initial);
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        getWindow().setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        getWindow().setWindowAnimations(0);
        offline=local && "搜索离线缓存".equals(cloudTitle);
        boolean global=!local && !cloud && !filter;
        display = tv.label("", global ? 22 : 26, tv.theme.text, true);
        display.setPadding(tv.px(16), 0, tv.px(16), 0);
        display.setEllipsize(TextUtils.TruncateAt.START);
        display.setOnClickListener(v -> openIme());
        display.setFocusable(false);
        hint = tv.label("", global ? 16 : 20, tv.theme.muted, false);
        if(global) {
            getWindow().clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            getWindow().setGravity(Gravity.RIGHT|Gravity.TOP);
            board=new Board(host);
            refresh();
            return;
        }
        board=null;
        LinearLayout panel = tv.line(true);
        panel.setPadding(tv.px(26), tv.px(19), tv.px(26), tv.px(16));
        tv.paint(panel, tv.theme.panel, 20);
        panel.addView(tv.label(cloud || offline ? cloudTitle : filter ? "添加屏蔽词" : local ? "搜索本机记录" : "搜索视频", 30, tv.theme.text, true), FILL, tv.px(44));
        tv.paint(display, tv.theme.bg, 10);
        panel.addView(display, FILL, tv.px(56));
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
                    if (x == 6 && y > 0) return;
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
        if(board==null) getWindow().setLayout(tv.px(1080), WRAP);
        else {
            int width=getContext().getResources().getDisplayMetrics().widthPixels;
            getWindow().setLayout(width-tv.px(HomeChrome.RAIL_WIDTH),FILL);
            board.start();
        }
    }

    @Override protected void onStop() {
        cancelRequest();
        if(board!=null) board.stop();
        super.onStop();
    }

    private void cancelRequest() {
        ui.removeCallbacks(request);
        if (pending != null) pending.net.cancel();
        pending = null;
    }

    private void refresh() {
        boolean empty = keys.value().isEmpty();
        if(board!=null) {
            cancelRequest();
            options.clear();
            display.setText(empty ? "输入关键词或 BV 号    ·    确认打开系统输入法" : keys.value());
            board.edit();
            if(!prefs.paused() && keys.canSuggest()) ui.postDelayed(request,400);
            return;
        }
        // Every scoped input, including cloud history, stays offline until submission.
        display.setText(empty ? (offline ? "标题、合集、作者、分 P 或 BV 号" : mention ? "输入用户昵称" :
                filter ? "输入屏蔽词" : "标题、作者、分 P 或 BV 号") : keys.value());
        display.setTextColor(empty ? tv.theme.muted : tv.theme.text);
        hint.setText(cloud ? "确定后向哔哩哔哩查询，不保存本机搜索历史    菜单键搜索" :
                filter ? "不区分大小写，最多 40 字符    菜单键保存" :
                "仅在本机查找，不记录关键词     菜单键搜索");
        keys.move(0, 0, 0);
        render();
    }

    private void suggest() {
        if (board==null || !isShowing() || prefs.paused() || !keys.canSuggest()) return;
        String term = keys.value().trim();
        Catalog task = pending = new Catalog();
        worker.execute(() -> {
            try {
                List<String> result = task.suggest(term);
                ui.post(() -> {
                    if (!isShowing() || pending != task || prefs.paused()) return;
                    pending = null;
                    options.addAll(result);
                    board.matches();
                });
            } catch (Exception ignored) {
                // Optional suggestions never block normal search.
                ui.post(() -> { if(pending == task) pending=null; });
            }
        });
    }

    private void paint(int x, int y) {
        TextView v = cells[y][x];
        boolean focused = keys.x == x && keys.y == y;
        boolean visible = x != 6 || y == 0;
        v.setText(x != 6 ? keys.label(y * 6 + x) : y == 0 ? (filter ? "保存" : "搜索") : "");
        v.setTextColor(focused ? tv.theme.onAccent : x == 6 && y == 0 ? tv.theme.accent : tv.theme.text);
        tv.paint(v, focused ? tv.theme.accent : visible ? tv.theme.surface : tv.theme.panel, 9);
    }

    private void render() {
        for (int y = 0; y < ROWS; y++)
            for (int x = 0; x < COLUMNS; x++) paint(x, y);
    }

    private final boolean offline;
    private boolean mention;

    private static final int CATEGORIES=42, VIDEO=43;
    private static final int[][] KEYBOARD={
            {CLEAR,DELETE}, {0,1,2,3,4,5}, {6,7,8,9,10,11}, {12,13,14,15,16,17},
            {18,19,20,21,22,23}, {24,25,26,27,28,29}, {30,31,32,33,34,35},
            {SHIFT,SPACE,BV,SYSTEM}, {CATEGORIES,VIDEO}
    };

    // Public ranking only. Never cache terms, history or suggestions across dialogs.
    private static List<String> cachedTop;
    private static long cachedAt;

    /** The full search page is separate from local, history, mention and filter input. */
    private final class Board {
        final MenuKeyPress menu=new MenuKeyPress(display,SearchKeyboard.this::video,SearchKeyboard.this::openIme);
        final TextView[][] pad=new TextView[KEYBOARD.length][];
        final Column middle, hot;
        private int column, row, key;
        private TextView last;
        private Catalog loading;
        private boolean clearable;

        Board(Activity host) {
            LinearLayout panel=tv.line(true);
            HomeChrome.backdrop(panel,tv.theme);
            FrameLayout tab=new FrameLayout(host);
            TextView title=tv.label("搜索",21,tv.theme.text,true);
            title.setGravity(Gravity.CENTER);
            tab.addView(title,new FrameLayout.LayoutParams(tv.px(80),FILL));
            View line=new View(host);
            tv.paint(line,tv.theme.accent,2);
            FrameLayout.LayoutParams mark=new FrameLayout.LayoutParams(tv.px(24),tv.px(4),Gravity.BOTTOM|Gravity.LEFT);
            mark.leftMargin=tv.px(28);
            mark.bottomMargin=tv.px(17);
            tab.addView(line,mark);
            panel.addView(HomeChrome.header(tv,tab),FILL,tv.px(HomeChrome.HEADER_HEIGHT));

            LinearLayout page=tv.line(true);
            page.setPadding(tv.px(30),tv.px(4),tv.px(38),tv.px(14));
            panel.addView(page,flex(true));
            page.addView(display,FILL,tv.px(58));
            style(display,false,true);
            LinearLayout body=tv.line(false);
            body.setPadding(0,tv.px(12),0,tv.px(9));
            page.addView(body,flex(true));
            hint.setGravity(Gravity.CENTER);
            page.addView(hint,FILL,tv.px(30));

            LinearLayout keyboard=tv.line(true);
            body.addView(keyboard,new LinearLayout.LayoutParams(0,FILL,12));
            for(int r=0;r<pad.length;r++) {
                LinearLayout strip=tv.line(false);
                keyboard.addView(strip,flex(true));
                pad[r]=new TextView[KEYBOARD[r].length];
                for(int i=0;i<pad[r].length;i++) {
                    int y=r, x=i, command=KEYBOARD[y][x];
                    TextView tile=pad[y][x]=tv.label(label(command),command<SHIFT?22:19,tv.theme.text,true);
                    tile.setGravity(Gravity.CENTER);
                    tile.setOnClickListener(v->{column=0;row=y;key=x;activate();});
                    tile.setFocusable(false);
                    style(tile,false,command>=CATEGORIES);
                    LinearLayout.LayoutParams box=flex(false);
                    int margin=tv.px(3);
                    box.setMargins(margin,margin,margin,margin);
                    strip.addView(tile,box);
                }
            }
            row=keys.value().isEmpty()?1:pad.length-1;
            middle=new Column(body,1,10);
            hot=new Column(body,2,11);
            hot.heading.setText("热搜榜");
            hot.empty=prefs.paused()?"确认加载热搜榜":"加载中…";
            setContentView(panel);
        }

        String label(int command) {
            switch(command) {
                case CATEGORIES: return "分类搜索";
                case VIDEO: return "搜索视频";
                case DELETE: return "退格";
                default: return keys.label(command);
            }
        }

        void style(TextView view,boolean focused,boolean primary) {
            view.setTextColor(focused?tv.theme.onAccent:primary?tv.theme.accent:tv.theme.text);
            tv.paint(view,focused?tv.theme.accent:primary?
                    Appearance.mix(tv.theme.bg,tv.theme.accent,16):tv.theme.panel,13);
        }

        void start() {
            if(cachedTop!=null && SystemClock.elapsedRealtime()-cachedAt<300000L) {
                hot.words.addAll(cachedTop);
                matches();
            } else if(!prefs.paused()) load();
        }

        void stop() {
            menu.cancel();
            if(loading!=null) loading.net.cancel();
            loading=null;
        }

        void load() {
            if(loading!=null) return;
            Catalog task=loading=new Catalog();
            hot.empty="加载中…";
            hot.draw();
            worker.execute(()->{
                try {
                    List<String> result=task.trending();
                    if(result.isEmpty()) throw new Transport.Failure("暂无热搜");
                    ui.post(()->{
                        if(loading!=task || !isShowing()) return;
                        loading=null;
                        cachedTop=result;
                        cachedAt=SystemClock.elapsedRealtime();
                        hot.words.addAll(result);
                        matches();
                    });
                } catch(Exception ignored) {
                    ui.post(()->{
                        if(loading!=task || !isShowing()) return;
                        loading=null;
                        hot.empty="加载失败，确认重试";
                        hot.draw();
                    });
                }
            });
        }

        void edit() {
            middle.index=middle.first=0;
            column=0;
            matches();
        }

        void matches() {
            String query=keys.value().toLowerCase(Locale.US);
            List<String> words=middle.words;
            // Discovery may arrive after the user has reached the last action.
            // Keep that action selected instead of submitting a newly inserted term.
            boolean onClear=column==1 && clearable && middle.index==words.size();
            words.clear();
            if(!prefs.paused()) for(String s:prefs.searches()) {
                if(!s.isEmpty() && s.toLowerCase(Locale.US).contains(query) && !words.contains(s)) words.add(s);
            }
            int local=words.size();
            clearable=local>0 && query.isEmpty();
            if(query.isEmpty()) {
                // Reuse the next group of ranked terms as discovery so the two
                // columns don't mirror each other or require another endpoint.
                int first=hot.words.size()>hot.rows.length?hot.rows.length:0;
                for(int i=first;i<hot.words.size() && words.size()<local+8;i++) {
                    String word=hot.words.get(i);
                    if(!words.contains(word)) words.add(word);
                }
            } else {
                for(String word:options) if(!words.contains(word)) words.add(word);
            }
            middle.heading.setText(!query.isEmpty()?"搜索建议":local>0?"历史与发现":"搜索发现");
            middle.empty=prefs.paused()?"记录与联想已暂停":query.isEmpty()?"暂无内容":"暂无搜索建议";
            if(onClear && clearable) middle.index=words.size();
            if(column==1 && words.isEmpty()) column=0;
            draw();
        }

        void draw() {
            TextView current=column!=0?null:row<0?display:pad[row][key];
            if(last!=current) {
                if(last!=null) style(last,false,last==display || last==pad[8][0] || last==pad[8][1]);
                if(current!=null) style(current,true,false);
                last=current;
            }
            middle.draw();
            hot.draw();
            String preview=column==1?middle.word():column==2?hot.word():null;
            hint.setText(preview!=null?preview:"菜单键  视频搜索      ·      长按菜单键  中文输入      ·      返回  退出搜索");
        }

        boolean key(int code,boolean repeat) {
            if(ok(code) || code==KeyEvent.KEYCODE_MEDIA_PLAY || code==KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE) {
                if(!repeat) {
                    if(ok(code) || column!=0) activate(); else video();
                }
                return true;
            }
            boolean page=code==KeyEvent.KEYCODE_PAGE_UP || code==KeyEvent.KEYCODE_PAGE_DOWN;
            if(!arrow(code) && !page) return false;
            int dx=code==KeyEvent.KEYCODE_DPAD_LEFT?-1:code==KeyEvent.KEYCODE_DPAD_RIGHT?1:0;
            int dy=code==KeyEvent.KEYCODE_DPAD_UP || code==KeyEvent.KEYCODE_PAGE_UP?-1:
                    code==KeyEvent.KEYCODE_DPAD_DOWN || code==KeyEvent.KEYCODE_PAGE_DOWN?1:0;
            if(column==0) {
                int width=row<0?1:pad[row].length;
                if(dx<0 && key==0) {
                    if(!repeat) cancel();
                    return true;
                }
                if(dx>0 && key==width-1) column=middle.words.isEmpty()?2:1;
                else if(dx!=0) key+=dx;
                else if(!page) {
                    row=Math.max(-1,Math.min(pad.length-1,row+dy));
                    int next=row<0?1:pad[row].length;
                    key=width==1?0:Math.round((float)key*(next-1)/(width-1));
                }
            } else if(dx<0) {
                column=column==2 && !middle.words.isEmpty()?1:0;
            } else if(dx>0) column=2;
            else {
                Column list=column==1?middle:hot;
                list.index+=dy*(page?list.rows.length:1);
            }
            draw();
            return true;
        }

        void activate() {
            if(column!=0) {
                Column list=column==1?middle:hot;
                String word=list.word();
                if(word!=null) send(word);
                else if(column==2) load();
                else if(clearable) {
                    tv.menu("清空搜索历史？","仅清除此设备保存的搜索历史。",new String[]{"取消","清空"},0,i->{
                        if(i==1 && isShowing()) {
                            prefs.clear(Preferences.SEARCHES);
                            middle.index=middle.first=0;
                            matches();
                        }
                    });
                }
                return;
            }
            int command=row<0?SYSTEM:KEYBOARD[row][key];
            if(command==SYSTEM) openIme();
            else if(command==CATEGORIES) send(keys.value());
            else if(command==VIDEO) video();
            else if(command==SHIFT) {
                keys.edit(SHIFT);
                for(int r=1;r<=6;r++) for(int c=0;c<6;c++) pad[r][c].setText(label(KEYBOARD[r][c]));
                pad[7][0].setText(label(SHIFT));
                draw();
            } else {
                keys.edit(command);
                refresh();
            }
        }

        // Keep a fixed number of visible views. Held keys scroll immediately,
        // with no ListView focus animation or per-result view allocation.
        final class Column {
            final int id;
            final List<String> words=new ArrayList<>();
            final TextView heading, counter;
            final TextView[] rows=new TextView[8];
            int first, index;
            String empty;

            Column(LinearLayout body,int id,int weight) {
                this.id=id;
                LinearLayout box=tv.line(true);
                tv.paint(box,Appearance.mix(tv.theme.bg,tv.theme.text,5),22);
                box.setPadding(tv.px(11),tv.px(12),tv.px(11),tv.px(12));
                LinearLayout.LayoutParams slot=new LinearLayout.LayoutParams(0,FILL,weight);
                slot.setMargins(tv.px(18),tv.px(3),0,tv.px(3));
                body.addView(box,slot);
                LinearLayout head=tv.line(false);
                head.setPadding(tv.px(11),0,tv.px(11),0);
                heading=tv.label("",20,tv.theme.text,true);
                counter=tv.label("",15,tv.theme.muted,false);
                head.addView(heading,flex(false));
                head.addView(counter,WRAP,FILL);
                box.addView(head,FILL,tv.px(44));
                for(int i=0;i<rows.length;i++) {
                    int pos=i;
                    TextView option=rows[i]=tv.label("",19,tv.theme.text,false);
                    option.setPadding(tv.px(12),0,tv.px(12),0);
                    option.setOnClickListener(v->{
                        if(first+pos>=count()) return;
                        column=id;
                        index=first+pos;
                        Board.this.draw();
                        activate();
                    });
                    option.setFocusable(false);
                    LinearLayout.LayoutParams lp=flex(true);
                    lp.setMargins(0,tv.px(3),0,tv.px(3));
                    box.addView(option,lp);
                }
            }

            int count() {
                return id==2?Math.max(1,words.size()):words.size()+(clearable?1:0);
            }

            String word() { return index>=0 && index<words.size()?words.get(index):null; }

            void draw() {
                index=Math.max(0,Math.min(index,count()-1));
                first=Math.max(0,Math.min(Math.max(0,count()-rows.length),
                        Math.max(index-rows.length+1,Math.min(first,index))));
                String status=words.isEmpty()?"":Math.min(index+1,words.size())+" / "+words.size();
                if(!status.contentEquals(counter.getText())) counter.setText(status);
                for(int i=0;i<rows.length;i++) {
                    int pos=first+i;
                    boolean active=column==id && pos==index;
                    boolean clear=id==1 && clearable && pos==words.size();
                    TextView v=rows[i];
                    String text;
                    if(pos<words.size()) text=(id==2?(pos+1)+"   ":"")+words.get(pos);
                    else text=clear?"清空搜索历史":pos==0?empty:"";
                    if(!text.contentEquals(v.getText())) v.setText(text);
                    if(active!=v.isSelected()) {
                        v.setSelected(active);
                        if(active) tv.paint(v,tv.theme.accent,12);
                        else v.setBackgroundColor(Color.TRANSPARENT);
                    }
                    int color=active?tv.theme.onAccent:clear || (id==2 && pos<3)?tv.theme.accent:
                            words.isEmpty()?tv.theme.muted:tv.theme.text;
                    if(color!=v.getCurrentTextColor()) v.setTextColor(color);
                }
            }
        }
    }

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
        if (keys.x == 6) send(keys.value());
        else if (index == SYSTEM) openIme();
        else if (index == SHIFT) {
            keys.edit(SHIFT);
            render();
        } else {
            keys.edit(index);
            refresh();
        }
    }

    private void video() {
        if(direct!=null && !keys.value().trim().isEmpty()) {
            dismiss();
            direct.accept(keys.value());
        } else send(keys.value());
    }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        if(board!=null && board.menu.handle(event)) return true;
        return super.dispatchKeyEvent(event);
    }

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if(!focused && board!=null) board.menu.cancel();
    }

    @Override public boolean onKeyDown(int code, KeyEvent event) {
        if (back(code)) {
            if (event.getRepeatCount() == 0) cancel();
        } else if(board!=null && board.key(code,event.getRepeatCount()>0)) {
            return true;
        } else if (arrow(code)) {
            int x = keys.x, y = keys.y;
            keys.move(code == KeyEvent.KEYCODE_DPAD_RIGHT ? 1 : code == KeyEvent.KEYCODE_DPAD_LEFT ? -1 : 0,
                    code == KeyEvent.KEYCODE_DPAD_DOWN ? 1 : code == KeyEvent.KEYCODE_DPAD_UP ? -1 : 0,
                    0);
            paint(x, y);
            paint(keys.x, keys.y);
        } else if (code == KeyEvent.KEYCODE_MENU || code == KeyEvent.KEYCODE_SEARCH) {
            if (event.getRepeatCount() == 0) video();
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
