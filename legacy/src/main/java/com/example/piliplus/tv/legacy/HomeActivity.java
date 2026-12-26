package com.example.piliplus.tv.legacy;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.Intent;
import android.os.Bundle;
import android.os.SystemClock;
import android.text.InputFilter;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import static com.example.piliplus.tv.legacy.Shelf.*;
import static com.example.piliplus.tv.legacy.Tv.*;

public final class HomeActivity extends Activity {
    private final ExecutorService workers = Executors.newFixedThreadPool(3);
    private final Shelf[] shelves = new Shelf[TITLES.length];
    private final TextView[] tabs = new TextView[TITLES.length];
    private Tv tv;
    private Preferences prefs;
    private FrameLayout body;
    private VideoGrid grid;
    private TextView message, title, hint, count;
    private Shelf current;
    private boolean top = true, destroyed, browseAfterLoad;
    private int paintedTab = -1;
    private boolean paintedTop;
    private long backAt;
    private Video pressed;
    private int pressedKey;
    private boolean held;
    private Catalog details;
    private Dialog loading;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        tv = new Tv(this);
        tv.bindBack(this::navigateBack);
        prefs = new Preferences(this);
        for (int i = 0; i < shelves.length; i++) shelves[i] = new Shelf(i);
        int tab = state == null ? POPULAR : state.getInt("tab", POPULAR);
        current = shelves[Math.max(0, Math.min(tab, shelves.length - 1))];
        if (state != null) shelves[SEARCH].query = state.getString("query", "");
        LinearLayout root = tv.line(true);
        root.setBackgroundColor(BG);
        root.setPadding(tv.px(38), tv.px(19), tv.px(38), tv.px(13));
        LinearLayout header = tv.line(false);
        TextView logo = tv.label("PiliPlus TV", 33, PEACH, true);
        logo.setPadding(tv.px(6), 0, 0, 0);
        header.addView(logo, tv.px(220), FILL);
        for (int i = 0; i < tabs.length; i++) {
            int tabId = i;
            TextView t = tabs[i] = tv.label(TITLES[i], 25, TEXT, true);
            t.setGravity(Gravity.CENTER);
            t.setOnClickListener(v -> switchTab(tabId, true));
            header.addView(t, Tv.flex(false));
        }
        root.addView(header, FILL, tv.px(56));
        LinearLayout sub = tv.line(false);
        sub.setPadding(tv.px(7), 0, tv.px(7), 0);
        title = tv.label("", 20, MUTED, false);
        count = tv.label("", 20, PEACH, true);
        sub.addView(title, Tv.flex(false));
        sub.addView(count, WRAP, FILL);
        root.addView(sub, FILL, tv.px(48));
        body = new FrameLayout(this);
        message = tv.label("", 26, MUTED, false);
        message.setGravity(Gravity.CENTER);
        message.setMaxLines(5);
        message.setPadding(tv.px(42), 0, tv.px(42), 0);
        tv.paint(message, PANEL, 14);
        message.setOnClickListener(v -> confirm());
        root.addView(body, Tv.flex(true));
        hint = tv.label("", 19, MUTED, false);
        hint.setPadding(tv.px(6), tv.px(5), 0, 0);
        root.addView(hint, FILL, tv.px(40));
        setContentView(root);
        buildGrid();
        switchTab(current.type, false);
    }

    private void buildGrid() {
        if (grid != null) grid.covers.close();
        body.removeAllViews();
        grid = new VideoGrid(this, tv, prefs, index -> {
            if (index >= current.items.size()) return;
            current.selected = index;
            top = false;
            select();
            open(current.items.get(index));
        });
        body.addView(grid, FILL, FILL);
        body.addView(message, FILL, FILL);
    }

    private void switchTab(int type, boolean activate) {
        top = true;
        browseAfterLoad = false;
        boolean same = current.type == type;
        current = shelves[type];
        if (type == SETTINGS) {
            bind();
            if (activate) settings(0);
            return;
        }
        if (same && activate && type != SEARCH) current.retryIfSlow();
        if (current.local()) reloadLocal();
        else if (current.needData() || (same && activate && type != SEARCH)) load(current, 1);
        bind();
        if (activate && type == SEARCH) search();
    }

    private void reloadLocal() {
        current.replaceLocal(prefs.videos(current.type == STARS ? Preferences.STARS : Preferences.HISTORY));
    }

    private void load(Shelf shelf, int page) {
        if (shelf.loading) return;
        shelf.loading = true;
        shelf.error = null;
        Catalog request = shelf.task = new Catalog();
        message.postDelayed(() -> {
            if (!destroyed && shelf.markSlow(request) && shelf == current) select();
        }, 6000);
        if (shelf == current) select();
        String keyword = shelf.query;
        int selection = shelf.selected;
        boolean first = page == 1 && shelf.publicFeed() && shelf.items.isEmpty();
        workers.execute(() -> {
            try {
                PublicFeedCache cache = page == 1 && shelf.publicFeed()
                        ? new PublicFeedCache(getCacheDir(), shelf.type) : null;
                if (first && cache != null) {
                    List<Video> preview = cache.read(System.currentTimeMillis());
                    if (!preview.isEmpty()) runOnUiThread(() -> {
                        if (destroyed || shelf.task != request) return;
                        shelf.preview(preview);
                        if (shelf != current) return;
                        if (browseAfterLoad) top = false;
                        browseAfterLoad = false;
                        bind();
                    });
                }
                List<Video> items;
                if (shelf.type == SEARCH) items = request.search(keyword, page);
                else if (shelf.type == RANK) items = request.ranking();
                else items = request.popular(page);
                if (cache != null) {
                    if (items.isEmpty()) throw new Transport.Failure("未获取到新视频，请稍后重试");
                    if (!request.net.closed()) cache.write(items);
                }
                runOnUiThread(() -> {
                    if (destroyed || shelf.task != request) return;
                    shelf.stop();
                    // A cold launch may already be displaying a cached page.
                    // Never swap the card a user just focused for another video.
                    if (first && shelf.cached && (shelf.selected != selection || (shelf == current && !top))) {
                        if (shelf == current) select();
                        return;
                    }
                    boolean advance = shelf == current && !top && selection == shelf.selected;
                    int keep = shelf.selected;
                    shelf.loaded(page, items);
                    if (page > 1 && !advance) shelf.selected = keep;
                    if (shelf == current) {
                        if (browseAfterLoad && !shelf.items.isEmpty()) top = false;
                        browseAfterLoad = false;
                        bind();
                    }
                });
            } catch (Exception | OutOfMemoryError e) {
                runOnUiThread(() -> {
                    if (destroyed || shelf.task != request) return;
                    shelf.stop();
                    shelf.error = Transport.explain(e);
                    if (shelf == current) {
                        browseAfterLoad = false;
                        if (!shelf.items.isEmpty()) tv.note(shelf.error);
                        select();
                    }
                });
            }
        });
    }

    private void bind() {
        grid.bind(current, !top);
        select();
    }

    private void select() {
        boolean empty = current.items.isEmpty();
        if (empty) top = true;
        if (paintedTab != current.type || paintedTop != top) {
            for (int i = 0; i < tabs.length; i++) {
                boolean selected = i == current.type;
                tabs[i].setTextColor(selected ? (top ? DARK : PEACH) : TEXT);
                tv.paint(tabs[i], selected ? (top ? PEACH : SURFACE) : BG, 13);
            }
            paintedTab = current.type;
            paintedTop = top;
        }
        grid.setVisibility(empty ? View.GONE : View.VISIBLE);
        message.setVisibility(empty ? View.VISIBLE : View.GONE);
        grid.select(current, !top);
        int page = current.selected / grid.capacity;
        String caption = current.type == SEARCH ? (current.query.isEmpty() ? "搜索视频" : "搜索  “" + current.query + "”")
                : current.local() ? "仅保存在这台设备上" : (prefs.light() ? "兼容版   ·   精简模式" : "兼容版");
        if (!top && !empty) {
            Video selected = current.items.get(current.selected);
            caption = selected.title + (selected.part.isEmpty() ? "" : "    ·    " + selected.label());
        } else if (current.cached) caption = "上次加载的内容   ·   菜单键刷新";
        if (!empty && current.error != null)
            caption = (current.cached ? "上次加载的内容" : "已保留列表") + "   ·   " + current.error;
        title.setText(current.loading && !empty ? (current.slow ?
                "加载较慢，可继续浏览或按菜单键重试" : "正在加载，当前内容仍可浏览…") : caption);
        count.setText(empty ? "" : (page + 1) + " / " +
                ((current.items.size() - 1) / grid.capacity + 1) + (current.end ? "" : "  +"));
        if (empty) {
            String text;
            if (current.type == SETTINGS) text = "按确定进入设置\n运行模式、画质、弹幕、空降助手与本机记录";
            else if (current.loading) text = "正在加载" + TITLES[current.type] + "…" +
                    (current.slow ? "\n加载较慢，可切换栏目或按菜单键重试" : "");
            else if (current.error != null) text = current.error + (current.type == SEARCH
                    ? "\n确定修改关键词，菜单键重试" : "\n按确定重试");
            else if (current.type == HISTORY && prefs.paused()) text = "观看记录已暂停，可在「本机记录与隐私」中恢复";
            else if (current.type == HISTORY) text = "还没有观看记录\n播放后会自动记录进度";
            else if (current.type == STARS) text = "还没有收藏\n在视频详情页选择「收藏」";
            else if (current.searchEmpty()) text = "按确定输入关键词或 BV 号";
            else text = "暂无结果" + (current.type == SEARCH ? "，按确定重新搜索" : "，按确定刷新");
            message.setText(text);
        }
        hint.setText(current.type == SETTINGS ? "左键返回观看记录     确定进入设置" :
                top ? "左右切换栏目     下键浏览     确定" +
                (current.type == SEARCH ? "搜索" : current.type == SETTINGS ? "进入" : "刷新") + "     菜单键" +
                (current.local() ? "管理" : "刷新") + "     设置在最右侧" :
                (prefs.option("direct", 0) == 1 ? "确定直接播放" : "确定查看详情") +
                "     长按确定更多     返回到顶栏     菜单键" + (current.local() ? "管理" : "刷新"));
    }

    private void moveGrid(int key) {
        int now = current.selected, next = now;
        int cols = grid.columns, total = current.items.size();
        if (key == KeyEvent.KEYCODE_DPAD_LEFT) {
            if (now % cols != 0) next--;
        } else if (key == KeyEvent.KEYCODE_DPAD_RIGHT) {
            if ((now + 1) % cols != 0 && now + 1 < total) next++;
        } else if (key == KeyEvent.KEYCODE_DPAD_UP || key == KeyEvent.KEYCODE_PAGE_UP) {
            if (now < cols) top = true;
            else next = Math.max(0, now - (key == KeyEvent.KEYCODE_PAGE_UP ? grid.capacity : cols));
        } else {
            int row = (now / cols + 1) * cols;
            if (row >= total && !current.end) {
                load(current, current.fetched + 1);
                return;
            }
            if (row < total)
                next = Math.min(total - 1, now + (key == KeyEvent.KEYCODE_PAGE_DOWN ? grid.capacity : cols));
        }
        current.selected = next;
        select();
    }

    private void confirm() {
        if (!top && !current.items.isEmpty()) open(current.items.get(current.selected));
        else if (current.type == SEARCH) search();
        else refresh();
    }

    private void refresh() {
        current.retryIfSlow();
        if (current.type == SETTINGS) settings(0);
        else if (current.local()) {
            reloadLocal();
            bind();
        } else if (current.searchEmpty()) search();
        else load(current, 1);
    }

    @Override public boolean onKeyDown(int key, KeyEvent event) {
        boolean repeat = event.getRepeatCount() != 0;
        if (ok(key) && !top && !current.items.isEmpty()) {
            if (!repeat) {
                pressed = current.items.get(current.selected);
                pressedKey = key;
                held = false;
            }
            if (event.isLongPress()) held = true;
            return true;
        }
        pressed = null;
        if (arrow(key) || key == KeyEvent.KEYCODE_PAGE_DOWN || key == KeyEvent.KEYCODE_PAGE_UP) {
            backAt = 0;
            if (top) {
                if (key == KeyEvent.KEYCODE_DPAD_RIGHT && !repeat && current.type < SETTINGS) switchTab(current.type + 1, false);
                else if (key == KeyEvent.KEYCODE_DPAD_LEFT && !repeat && current.type > 0)
                    switchTab(current.type - 1, false);
                else if (key == KeyEvent.KEYCODE_DPAD_DOWN && current.type == SETTINGS && !repeat) settings(0);
                else if (key == KeyEvent.KEYCODE_DPAD_DOWN && current.loading && current.items.isEmpty())
                    browseAfterLoad = true;
                else if (key == KeyEvent.KEYCODE_DPAD_UP) browseAfterLoad = false;
                else if (key == KeyEvent.KEYCODE_DPAD_DOWN && !current.items.isEmpty()) {
                    top = false;
                    select();
                }
            } else moveGrid(key);
            return true;
        }
        if (ok(key) || key == KeyEvent.KEYCODE_MENU || key == KeyEvent.KEYCODE_SEARCH || back(key)) {
            if (repeat) return true;
            if (back(key)) navigateBack();
            else if (ok(key)) confirm();
            else if (key == KeyEvent.KEYCODE_SEARCH) switchTab(SEARCH, true);
            else if (current.local() && !current.items.isEmpty()) manageLocal();
            else refresh();
            return true;
        }
        return super.onKeyDown(key, event);
    }

    @Override public boolean onKeyUp(int key, KeyEvent event) {
        if (pressed == null || key != pressedKey) return super.onKeyUp(key, event);
        Video video = pressed;
        pressed = null;
        // A refresh or a focus change during a press must not open a different card.
        if (event.isCanceled() || top || current.items.isEmpty() ||
                current.items.get(current.selected) != video) return true;
        if (held || event.getEventTime() - event.getDownTime() >=
                android.view.ViewConfiguration.getLongPressTimeout()) options(video);
        else open(video);
        return true;
    }

    @Override public void onWindowFocusChanged(boolean focused) {
        if (!focused) pressed = null;
        super.onWindowFocusChanged(focused);
    }

    private void options(Video video) {
        boolean saved = prefs.find(Preferences.STARS, video.bvid, 0) != null;
        String[] options = {"查看详情", "直接播放", saved ? "取消收藏" : "收藏到本机",
                current.local() ? "管理本机记录" : "刷新当前栏目"};
        tv.menu(video.title, video.author, options, 0, i -> {
            if (i < 2) open(video, i == 1);
            else if (i == 2) toggleStar(video, saved);
            else if (current.local()) manageLocal();
            else refresh();
        });
    }

    private void toggleStar(Video video, boolean saved) {
        boolean ok = prefs.save(Preferences.STARS, video, saved);
        tv.note(ok ? (saved ? "已取消收藏" : "已收藏到本机") : "收藏已满（500 条），请先移除不再需要的视频");
        if (current.type == STARS) refresh();
    }

    private void navigateBack() {
        browseAfterLoad = false;
        if (!top) {
            top = true;
            select();
        } else if (SystemClock.elapsedRealtime() - backAt < 2000 && backAt != 0) finish();
        else {
            backAt = SystemClock.elapsedRealtime();
            tv.note("再按一次返回退出");
        }
    }

    private void search() {
        tv.show(new SearchKeyboard(this, tv, prefs, shelves[SEARCH].query,
                workers, this::submit, this::input));
    }

    private void input(String text) {
        EditText field = new EditText(this);
        field.setSingleLine(true);
        field.setFilters(new InputFilter[]{new InputFilter.LengthFilter(SearchKeys.LIMIT)});
        field.setHint("关键词或 BV 号");
        field.setText(text);
        field.selectAll();
        field.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle("搜索视频")
                .setView(field).setPositiveButton("搜索", (d, i) -> submit(field.getText().toString()))
                .setNegativeButton("取消", null).create();
        field.setOnEditorActionListener((v, action, event) -> {
            if (action != EditorInfo.IME_ACTION_SEARCH && action != EditorInfo.IME_ACTION_DONE &&
                    (event == null || event.getKeyCode() != KeyEvent.KEYCODE_ENTER)) return false;
            dialog.dismiss();
            submit(field.getText().toString());
            return true;
        });
        dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE);
        tv.show(dialog);
        field.requestFocus();
    }

    private void submit(String input) {
        String keyword = input.trim();
        if (keyword.isEmpty()) { tv.note("请输入关键词"); return; }
        prefs.remember(keyword);
        current = shelves[SEARCH];
        current.stop();
        current.query = keyword;
        current.items.clear();
        current.selected = 0;
        current.fetched = 0;
        current.end = false;
        top = true;
        browseAfterLoad = true;
        load(current, 1);
        bind();
    }

    private void manageLocal() {
        boolean stars = current.type == STARS;
        String name = stars ? Preferences.STARS : Preferences.HISTORY;
        Video selected = current.items.get(current.selected);
        tv.menu(selected.title, null, new String[]{stars ? "取消收藏" : "删除这条记录", "清空" + TITLES[current.type]}, 0, pos -> {
            if (pos == 0) {
                prefs.save(name, selected, true);
                refresh();
            } else tv.menu("清空" + TITLES[current.type] + "？", "此操作只影响本机", new String[]{"取消", "清空"}, 0, sure -> {
                if (sure == 1) { prefs.clear(name); refresh(); }
            });
        });
    }

    private void open(Video video) { open(video, prefs.option("direct", 0) == 1); }

    private void open(Video video, boolean direct) {
        if (details != null) return;
        if (direct) {
            // A card may contain only the first cid. Explicit history entries
            // still open their own part, even if another part was watched later.
            Video recent = current.type == HISTORY ? null :
                    prefs.find(Preferences.HISTORY, video.bvid, 0);
            if (recent != null && recent.cid > 0 && recent.position > 0) {
                start(recent);
                return;
            }
            if (video.cid > 0) {
                play(video);
                return;
            }
        }
        Catalog request = details = new Catalog();
        loading = tv.menu(video.title, "正在加载详情…",
                video.cid > 0 ? new String[]{"直接播放", "取消"} : new String[]{"取消"}, 0, pos -> {
            cancelDetail();
            if (pos == 0 && video.cid > 0) play(video);
        });
        loading.setOnCancelListener(dialog -> cancelDetail());
        workers.execute(() -> {
            try {
                Catalog.Detail result = request.details(video);
                runOnUiThread(() -> {
                    if (destroyed || request != details) return;
                    cancelDetail();
                    if (direct) play(result.pages.get(0));
                    else detail(result, video);
                });
            } catch (Exception | OutOfMemoryError e) {
                runOnUiThread(() -> {
                    if (destroyed || request != details) return;
                    cancelDetail();
                    String[] retry = video.cid > 0 ? new String[]{"直接播放", "重试详情"} : new String[]{"重试详情"};
                    tv.menu(video.title, Transport.explain(e), retry, 0, index -> {
                        if (video.cid > 0 && index == 0) play(video); else open(video, direct);
                    });
                });
            }
        });
    }

    private void cancelDetail() {
        if (details != null) details.net.cancel();
        details = null;
        if (loading != null) loading.dismiss();
        loading = null;
    }

    private void detail(Catalog.Detail info, Video origin) { detail(info, origin, 0); }

    private void detail(Catalog.Detail info, Video origin, int selected) {
        Video item = info.video;
        Video past = prefs.find(Preferences.HISTORY, item.bvid, current.type == HISTORY ? origin.cid : 0);
        int lastIndex = 0;
        for (int i = 0; i < info.pages.size(); i++) {
            if (past != null && info.pages.get(i).cid == past.cid) lastIndex = i;
        }
        final int last = lastIndex;
        boolean saved = prefs.find(Preferences.STARS, item.bvid, 0) != null;
        Video part = info.pages.get(last);
        boolean resume = past != null && past.cid == part.cid && past.position > 0;
        String label = (resume ? "继续播放    " + Video.time(past.position / 1000) : "播放") +
                (info.pages.size() > 1 ? "    P" + (last + 1) : "");
        List<String> actions = new ArrayList<>();
        actions.add(label);
        if (resume) actions.add("从头播放");
        if (info.pages.size() > 1) actions.add("选集    共 " + info.pages.size() + " 集");
        actions.add(saved ? "取消收藏" : "收藏");
        tv.menu(item.title, item.author + "   ·   " + item.bvid + "\n" + info.description,
                actions.toArray(new String[0]), selected, pos -> {
            if (pos == 0) play(part);
            else if (pos == actions.size() - 1) {
                toggleStar(item, saved);
                detail(info, origin, pos);
            } else if (resume && pos == 1) start(part.progress(0));
            else {
                String[] entries = new String[info.pages.size()];
                for (int i = 0; i < entries.length; i++) entries[i] = info.pages.get(i).label();
                tv.menu("选集", item.title, entries, last, index -> play(info.pages.get(index)),
                        () -> detail(info, origin, pos));
            }
        });
    }

    private void play(Video video) {
        Video seen = prefs.find(Preferences.HISTORY, video.bvid, video.cid);
        start(video.resumeFrom(seen));
    }

    private void start(Video video) {
        startActivity(new Intent(this, PlaybackActivity.class).putExtra("video", video.json().toString()));
    }

    private void settings(int selected) {
        String[] items = {
            "运行模式    " + Preferences.LOAD[prefs.option("load", 0)] + "  ·  当前" + (prefs.light() ? "精简" : "标准"),
            "默认画质    " + Preferences.QUALITY[prefs.option("quality", 0)],
            "点击视频    " + (prefs.option("direct", 0) == 1 ? "直接播放" : "进入详情页"),
            "弹幕设置    " + (prefs.danmaku() ? "已开启" : "已关闭"),
            "空降助手    " + (prefs.sponsor() ? "已开启" : "已关闭"),
            "解码器    " + SoftwarePlayer.MODES[prefs.option("decoder", 0)],
            "本机记录与隐私",
            "关于兼容版与开源许可"
        };
        tv.menu("设置", "PiliPlus TV 兼容版  " + BuildConfig.VERSION_NAME + "    Android " +
                android.os.Build.VERSION.RELEASE + "    API " + prefs.sdk + "    应用内存 " + prefs.memory + " MB",
                items, selected, pos -> {
            Runnable back = () -> settings(pos);
            switch (pos) {
                case 0:
                    tv.menu("运行模式", "精简模式降低图片分辨率、封面并发与弹幕密度，默认选择 360P。", Preferences.LOAD,
                            prefs.option("load", 0), i -> {
                        prefs.set("load", i);
                        buildGrid();
                        bind();
                        settings(pos);
                    }, back);
                    break;
                case 1:
                    tv.menu("默认画质", "受设备解码和游客画质限制，以实际可用的 MP4 为准。", Preferences.QUALITY,
                            prefs.option("quality", 0), i -> {
                        prefs.set("quality", i);
                        settings(pos);
                    }, back);
                    break;
                case 2:
                    prefs.set("direct", 1 - prefs.option("direct", 0));
                    settings(pos);
                    break;
                case 3:
                    tv.commentsMenu(prefs, null, null, back);
                    break;
                case 4:
                    tv.sponsorMenu(prefs, null, back);
                    break;
                case 5:
                    tv.menu("解码器", SoftwarePlayer.HELP, SoftwarePlayer.MODES,
                            prefs.option("decoder", 0), decoder -> {
                                prefs.set("decoder", decoder);
                                settings(pos);
                            }, back);
                    break;
                case 7:
                    tv.about(back);
                    break;
                default: privacy(0, back);
            }
        });
    }

    private void privacy(int selected, Runnable back) {
        tv.menu("本机记录与隐私", "兼容版仅使用游客模式，收藏与进度不会同步到账号。空降助手草稿仅在你确认提交时发送。",
                new String[]{prefs.paused() ? "恢复观看与搜索记录" : "暂停观看与搜索记录",
                        "清空观看记录", "清空搜索历史", "清空本机收藏", "清空空降助手草稿"}, selected, i -> {
            Runnable again = () -> privacy(i, back);
            if (i == 0) {
                prefs.set("pauseRecords", prefs.paused() ? 0 : 1);
                tv.note(prefs.paused() ? "已暂停，不再记录新进度和搜索词" : "已恢复记录");
                again.run();
                return;
            }
            String[] groups = {Preferences.HISTORY, Preferences.SEARCHES, Preferences.STARS};
            String[] names = {"观看记录", "搜索历史", "本机收藏", "空降助手草稿"};
            tv.menu("确定清空" + names[i - 1] + "吗？", "清空后无法找回。", new String[]{"取消", "清空"}, 0, sure -> {
                if (sure == 1) {
                    if (i == 4) prefs.clearDrafts();
                    else prefs.clear(groups[i - 1]);
                    tv.note("已清空" + names[i - 1]);
                }
                again.run();
            }, again);
        }, back);
    }

    @Override protected void onResume() {
        super.onResume();
        boolean redraw = grid.resume();
        if (current.local()) refresh();
        else if (redraw) bind();
    }

    @Override protected void onStop() {
        grid.pause(prefs.memory <= 32);
        super.onStop();
    }

    @Override public void onTrimMemory(int level) {
        super.onTrimMemory(level);
        if (grid != null && level >= TRIM_MEMORY_RUNNING_LOW) grid.covers.trim();
    }

    @Override protected void onSaveInstanceState(Bundle out) {
        out.putInt("tab", current.type);
        if (!prefs.paused()) out.putString("query", shelves[SEARCH].query);
        super.onSaveInstanceState(out);
    }

    @Override protected void onDestroy() {
        destroyed = true;
        tv.close();
        cancelDetail();
        for (Shelf shelf : shelves) shelf.stop();
        if (grid != null) grid.covers.close();
        workers.shutdownNow();
        super.onDestroy();
    }
}
