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
    private Tv tv;
    private LegacyUpdater updater;
    private Account account;
    private AvatarEditor avatar;

    private static final int OFFLINE_PLAYBACK=5710;
    private String lastOfflineKey;

    @Override protected void onActivityResult(int request,int result,android.content.Intent data) {
        super.onActivityResult(request,result,data);
        if(request==OFFLINE_PLAYBACK && result==RESULT_OK && data!=null) {
            lastOfflineKey=data.getStringExtra("offlineKey");
            if(resumeAfterPlayback==null) resumeAfterPlayback=()->offlineList(()->{});
        }
        if(request==AvatarEditor.PICK && avatar!=null) avatar.receive(result,data);
    }
    private Preferences prefs;
    private HomeSections sections;
    private HomeChrome chrome;
    private FeaturedPanel feature;
    private LinearLayout body;
    private View veil;
    private int railFocus = -1;
    private int previousShelf = -1;
    private boolean previousTop;
    private VideoGrid grid;
    private TextView message, hint;
    private Shelf current;
    private Navigation navigation;
    private boolean top = true, destroyed, browseAfterLoad;
    private long backAt;
    private Video pressed;
    private MenuKeyPress historyMenu;
    private int pressedKey;
    private boolean held;
    private Catalog details;
    private Tv.MenuDialog loading;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        prefs = new Preferences(this);
        tv = new Tv(this,prefs);
        account = new Account(this,tv,workers);
        avatar = new AvatarEditor(this,tv,workers);
        updater = new LegacyUpdater(this, tv, workers);
        tv.bindBack(this::navigateBack);
        for (int i = 0; i < shelves.length; i++) shelves[i] = new Shelf(i);
        navigation = prefs.navigation();
        HomeSections.groupOrder(navigation);
        int tab = state == null ? navigation.start : state.getInt("tab", navigation.start);
        current = shelves[navigation.tabs().contains(tab) ? tab : navigation.start];
        if (state != null) shelves[SEARCH].query = state.getString("query", "");
        buildHome();
        historyMenu = new MenuKeyPress(getWindow().getDecorView(), this::manageLocal, this::localSearch);
        switchTab(current.type, panel(current.type) || current.searchEmpty());
        if (prefs.option("autoUpdate",1) == 1) updater.daily();
    }

    private void buildHome() {
        FrameLayout root = new FrameLayout(this);
        HomeChrome.backdrop(root, tv.theme);
        sections = new HomeSections(navigation);
        chrome = new HomeChrome(tv, sections, id -> switchTab(id, true),
                group -> openSection(group, true));
        LinearLayout content = tv.line(true);
        content.setPadding(tv.px(HomeChrome.RAIL_WIDTH), 0, 0, tv.px(8));
        content.addView(chrome.bar(), FILL, tv.px(HomeChrome.HEADER_HEIGHT));
        body = tv.line(true);
        body.setPadding(tv.px(25), 0, tv.px(32), 0);
        content.addView(body, Tv.flex(true));
        message = tv.label("", 24, tv.theme.muted, false);
        message.setGravity(Gravity.CENTER);
        message.setMaxLines(5);
        message.setPadding(tv.px(42), 0, tv.px(42), 0);
        message.setOnClickListener(v -> confirm());
        message.setFocusable(false);
        hint = tv.label("", 16, tv.theme.muted, false);
        hint.setPadding(tv.px(33), 0, tv.px(40), 0);
        content.addView(hint, FILL, tv.px(36));
        root.addView(content, FILL, FILL);
        veil = new View(this);
        veil.setBackgroundColor(0x61000000);
        veil.setOnClickListener(v -> closeRail());
        veil.setFocusable(false);
        veil.setVisibility(View.GONE);
        root.addView(veil, FILL, FILL);
        root.addView(chrome.rail, tv.px(HomeChrome.RAIL_WIDTH), FILL);
        setContentView(root);
        buildGrid();
    }

    private void buildGrid() {
        if (grid != null) grid.covers.close();
        if (feature != null) feature.close();
        body.removeAllViews();
        feature = new FeaturedPanel(this, tv, prefs, () -> chooseFeature(false), () -> chooseFeature(true));
        body.addView(feature, FILL, tv.px(384));
        grid = new VideoGrid(this, tv, prefs, index -> {
            if (index >= current.items.size()) return;
            current.selected = index;
            top = false;
            select();
            open(current.items.get(index));
        });
        body.addView(grid, Tv.flex(true));
        body.addView(message, Tv.flex(true));
    }

    private void chooseFeature(boolean more) {
        if (sections.offset(current) == 0) return;
        current.selected = sections.slide(current);
        top = false;
        select();
        Video item = current.items.get(current.selected);
        if (more) options(item); else open(item);
    }

    private void focusRail() {
        historyMenu.cancel();
        pressed = null;
        browseAfterLoad = false;
        railFocus = HomeSections.group(current.type);
        select();
    }

    private static boolean panel(int type) {
        return type == SETTINGS || type == LIVE || type == PGC || type == OFFLINE;
    }

    // Full-height panels cover a shelf. Dismissing one must not leave an
    // empty activation prompt behind the rail or fetch the same feed twice.
    private void leavePanel() {
        int group = HomeSections.group(current.type);
        if (previousShelf >= 0 && navigation.visible(previousShelf)) {
            current = shelves[previousShelf];
            top = previousTop;
            if (current.local()) reloadLocal();
        }
        previousShelf = -1;
        railFocus = group;
        backAt = 0;
        bind();
    }

    private void closeRail() {
        railFocus = -1;
        select();
    }

    private void openSection(int group, boolean activate) {
        int tab = sections.target(group);
        switchTab(tab, activate || panel(tab) || (tab == SEARCH && shelves[SEARCH].searchEmpty()));
    }

    private boolean railKey(int key, boolean repeat) {
        if (key == KeyEvent.KEYCODE_DPAD_UP || key == KeyEvent.KEYCODE_DPAD_DOWN) {
            int pos = sections.rail.indexOf(railFocus) + (key == KeyEvent.KEYCODE_DPAD_UP ? -1 : 1);
            if (pos >= 0 && pos < sections.rail.size()) {
                railFocus = sections.rail.get(pos);
                chrome.paint(current.type, top, railFocus);
            }
        } else if (ok(key) || key == KeyEvent.KEYCODE_DPAD_RIGHT || key == KeyEvent.KEYCODE_MENU) {
            if (!repeat) openSection(railFocus, key != KeyEvent.KEYCODE_DPAD_RIGHT);
        } else if (back(key)) {
            if (!repeat) closeRail();
        } else if (key == KeyEvent.KEYCODE_SEARCH) {
            if (!repeat) switchTab(SEARCH, true);
        } else if (!arrow(key)) return false;
        return true;
    }

    private void switchTab(int type, boolean activate) {
        if (!panel(current.type) && !current.searchEmpty() && type != current.type) {
            previousShelf = current.type;
            previousTop = top;
        }
        historyMenu.cancel();
        backAt = 0;
        railFocus = -1;
        top = true;
        browseAfterLoad = false;
        boolean same = current.type == type;
        current = shelves[type];
        if(type==OFFLINE) {
            bind();
            if(activate) offlineList(this::leavePanel);
            return;
        }
        if(type==LIVE) {
            bind();
            if(activate) liveAreas(0);
            return;
        }
        if(type==PGC) {
            bind();
            if(activate) pgc(0);
            return;
        }
        if (type == SETTINGS) {
            bind();
            if (activate) settings(-1);
            return;
        }
        if (same && activate && type != SEARCH) current.retryIfSlow();
        if (current.local()) reloadLocal();
        else if (current.needData() || (same && activate && type != SEARCH)) load(current, 1);
        bind();
        if (activate && type == SEARCH) search();
    }

    private void reloadLocal() {
        current.replaceLocal(LocalLibrary.filter(
                prefs.videos(current.type == STARS ? Preferences.STARS : Preferences.HISTORY), current.query));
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
        int week=shelf.week;
        int selection = shelf.selected;
        boolean disk = prefs.option("diskCache",2) != 0;
        int generation = LibraryCache.generation();
        boolean first = page == 1 && shelf.publicFeed() && shelf.items.isEmpty();
        workers.execute(() -> {
            try {
                PublicFeedCache cache = disk && week==0 && generation == LibraryCache.generation() && page == 1 && shelf.publicFeed()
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
                else if (shelf.type == RECOMMEND) items = request.recommend(page);
                else if (shelf.type == WEEKLY) items = request.weekly(week);
                else if (shelf.type == PRECIOUS) items = request.precious();
                else items = request.popular(page);
                if (page == 1 && shelf.publicFeed()) {
                    if (items.isEmpty()) throw new Transport.Failure("未获取到新视频，请稍后重试");
                    if (cache != null && generation == LibraryCache.generation() && !request.net.closed()) cache.write(items);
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
                    prefs.log.record(shelf.type == SEARCH ? LocalLog.Area.SEARCH :
                            shelf.type == RANK ? LocalLog.Area.RANK : LocalLog.Area.FEED,e);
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

    private void bind() { render(true); }

    private void select() { render(false); }

    private void render(boolean rebind) {
        boolean empty = current.items.isEmpty();
        if (empty) top = true;
        sections.remember(current.type);
        boolean focus = !top && railFocus < 0;
        chrome.paint(current.type, top, railFocus);
        veil.setVisibility(railFocus < 0 ? View.GONE : View.VISIBLE);
        int offset = sections.offset(current);
        boolean featured = sections.showFeature(current, grid.columns);
        int slide = sections.slide(current);
        feature.display(featured ? current.items.get(slide) : null, slide, focus && current.selected < offset);
        grid.window(offset, featured);
        grid.setVisibility(empty ? View.GONE : View.VISIBLE);
        message.setVisibility(empty ? View.VISIBLE : View.GONE);
        if (rebind) grid.bind(current, focus);
        else grid.select(current, focus);
        if (empty) {
            String text;
            if (current.type == SETTINGS) text = "按确定进入设置\n运行模式、画质、弹幕、空降助手与本机记录";
            else if(current.type==OFFLINE) text="按确定查看离线缓存\n可播放已下载的视频、搜索合集或批量管理";
            else if(current.type==LIVE) text="按确定选择直播分区";
            else if(current.type==PGC) text="按确定进入番剧与影视索引\n番剧、国创、选集与关联系列";
            else if (current.loading) text = "正在加载" + TITLES[current.type] + "…" +
                    (current.slow ? "\n加载较慢，可切换栏目或按菜单键重试" : "");
            else if (current.error != null) text = current.error + (current.type == SEARCH
                    ? "\n确定修改关键词，菜单键重试" : current.type==WEEKLY ? "\n确定选择期数，菜单键重试" : "\n按确定重试");
            else if (current.local() && !current.query.isEmpty()) text = "没有匹配记录\n按确定重新搜索，返回清除筛选";
            else if (current.type == HISTORY && prefs.paused()) text = "观看记录已暂停，可在「本机记录与隐私」中恢复";
            else if (current.type == HISTORY) text = "还没有观看记录\n播放后会自动记录进度";
            else if (current.type == STARS) text = "还没有收藏\n在视频详情页选择「收藏」";
            else if (current.searchEmpty()) text = "按确定输入关键词或 BV 号";
            else text = "暂无结果" + (current.type == SEARCH ? "，按确定重新搜索" : "，按确定刷新");
            message.setText(text);
        }
        String caption = "";
        if (!empty && current.error != null) caption = "已保留列表    ·    " + current.error;
        else if (!empty && current.loading && current.slow) caption = "加载较慢，可继续浏览或按菜单键重试";
        else if (current.local() && !current.query.isEmpty())
            caption = "本机搜索  “" + current.query + "”    " + current.items.size() + " 条    回到顶栏按返回清除筛选";
        else if (current.local()) caption = "仅保存在这台设备上    ·    菜单键管理" +
                (current.type == HISTORY ? "    ·    长按菜单键搜索" : "    ·    搜索键筛选");
        else if (current.type == SEARCH && !current.query.isEmpty())
            caption = "搜索  “" + current.query + "”    ·    顶栏按确定修改关键词";
        else if (current.type == WEEKLY) caption = (current.week == 0 ? "最新一期" : "第 " + current.week + " 期") +
                "    ·    顶栏按确定选择期数";
        else if (current.cached && !current.loading) caption = "上次加载的内容    ·    菜单键刷新";
        else if (!empty && !featured) caption = "第 " + (grid.first() + 1) + " – " +
                Math.min(current.items.size(), grid.first() + grid.capacity) + " 条    ·    长按确认 更多    ·    菜单键刷新";
        hint.setText(caption);
        hint.setVisibility(caption.isEmpty() ? View.GONE : View.VISIBLE);
    }

    private void moveGrid(int key) {
        int next;
        if (key == KeyEvent.KEYCODE_DPAD_LEFT || key == KeyEvent.KEYCODE_DPAD_RIGHT) {
            next = sections.horizontal(current, grid.columns, key == KeyEvent.KEYCODE_DPAD_LEFT ? -1 : 1);
        } else {
            boolean up = key == KeyEvent.KEYCODE_DPAD_UP || key == KeyEvent.KEYCODE_PAGE_UP;
            boolean page = key == KeyEvent.KEYCODE_PAGE_UP || key == KeyEvent.KEYCODE_PAGE_DOWN;
            next = sections.vertical(current, grid.columns, (up ? -1 : 1) * (page ? grid.capacity : grid.columns));
        }
        if (next == HomeSections.RAIL) { focusRail(); return; }
        if (next == HomeSections.MORE) { load(current, current.fetched + 1); return; }
        if (next == HomeSections.HEADER) top = true;
        else current.selected = next;
        select();
    }

    private void confirm() {
        if (!top && !current.items.isEmpty()) open(current.items.get(current.selected));
        else if (current.type == SEARCH) search();
        else if(current.type==WEEKLY) {
            Shelf shelf=current;
            browse("每周必看",Catalog::weeks,issues->weekMenu(shelf,issues,Weekly.index(issues,shelf.week)),()->{});
        }
        else if (current.local() && current.items.isEmpty() && !current.query.isEmpty()) localSearch();
        else refresh();
    }

    private void weekMenu(Shelf shelf,List<Weekly> issues,int index) {
        int first=index/Weekly.PAGE*Weekly.PAGE;
        int end=Math.min(first+Weekly.PAGE,issues.size());
        List<String> rows=new ArrayList<>();
        if(first>0) rows.add("上一页 · 较新期数");
        int offset=rows.size();
        for(int i=first;i<end;i++) {
            Weekly issue=issues.get(i);
            boolean active=shelf.week==issue.number || (shelf.week==0 && i==0);
            rows.add((active ? "当前 · " : "")+(i==0 ? "最新 · " : "")+issue.label);
        }
        if(end<issues.size()) rows.add("下一页 · 更早期数");
        tv.menu("每周必看 · 选择期数","第 "+(first/Weekly.PAGE+1)+" / "+
                ((issues.size()-1)/Weekly.PAGE+1)+" 页    菜单键可在首页刷新当期",
                rows.toArray(new String[0]),index-first+offset,n->{
            int target=first+n-offset;
            if(target<first || target>=end) { weekMenu(shelf,issues,target); return; }
            Weekly issue=issues.get(target);
            int number=target==0 ? 0 : issue.number;
            if(shelf.week==number && !shelf.items.isEmpty() && !shelf.cached) {
                top=false;
                bind();
                return;
            }
            Runnable back=()->weekMenu(shelf,issues,target);
            this.<Video>browse(issue.label,c->c.weekly(issue.number),items->{
                shelf.stop();
                shelf.week=number;
                shelf.loaded(1,items);
                browseAfterLoad=false;
                top=false;
                bind();
            },back);
        });
    }

    private void refresh() {
        current.retryIfSlow();
        if(current.type==OFFLINE) offlineList(this::leavePanel);
        else if(current.type==LIVE) liveAreas(0);
        else if(current.type==PGC) pgc(0);
        else if (current.type == SETTINGS) settings(-1);
        else if (current.local()) {
            reloadLocal();
            bind();
        } else if (current.searchEmpty()) search();
        else load(current, 1);
    }

    @Override public boolean onKeyDown(int key, KeyEvent event) {
        if (Tv.systemBack(key)) return super.onKeyDown(key, event);
        if (railFocus >= 0 && railKey(key, event.getRepeatCount() != 0)) return true;
        if (current.type == HISTORY && historyMenu.handle(event)) {
            pressed = null;
            backAt = 0;
            return true;
        }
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
                if (!repeat && (key == KeyEvent.KEYCODE_DPAD_RIGHT || key == KeyEvent.KEYCODE_DPAD_LEFT)) {
                    int next = sections.neighbor(current.type,key == KeyEvent.KEYCODE_DPAD_RIGHT ? 1 : -1,
                            prefs.option("wrapTabs",0) == 1);
                    if (next != current.type) switchTab(next,false);
                    else if (key == KeyEvent.KEYCODE_DPAD_LEFT) focusRail();
                }
                else if (key == KeyEvent.KEYCODE_DPAD_UP && !repeat) focusRail();
                else if (key == KeyEvent.KEYCODE_DPAD_DOWN && current.searchEmpty() && !repeat) search();
                else if(key==KeyEvent.KEYCODE_DPAD_DOWN && current.type==OFFLINE && !repeat) offlineList(this::leavePanel);
                else if(key==KeyEvent.KEYCODE_DPAD_DOWN && current.type==LIVE && !repeat) liveAreas(0);
                else if(key==KeyEvent.KEYCODE_DPAD_DOWN && current.type==PGC && !repeat) pgc(0);
                else if (key == KeyEvent.KEYCODE_DPAD_DOWN && current.type == SETTINGS && !repeat) settings(-1);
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
            else if (key == KeyEvent.KEYCODE_SEARCH && current.type==OFFLINE) offlineSearch("",()->{},()->{});
            else if (key == KeyEvent.KEYCODE_SEARCH && current.local()) localSearch();
            else if (key == KeyEvent.KEYCODE_SEARCH) switchTab(SEARCH, true);
            else if (current.local()) manageLocal();
            else refresh();
            return true;
        }
        return super.onKeyDown(key, event);
    }

    @Override public boolean onKeyUp(int key, KeyEvent event) {
        if (railFocus >= 0 && (key == KeyEvent.KEYCODE_MENU || ok(key))) return true;
        if (current.type == HISTORY && historyMenu.handle(event)) return true;
        if (Tv.systemBack(key)) return super.onKeyUp(key, event);
        if (back(key)) return true;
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
        if (!focused) {
            pressed = null;
            if (historyMenu != null) historyMenu.cancel();
        }
        super.onWindowFocusChanged(focused);
    }

    private void options(Video video) {
        boolean saved = prefs.find(Preferences.STARS, video.bvid, 0) != null;
        String[] options = {"查看详情", "直接播放", saved ? "取消本机收藏" : "收藏到本机",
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
        tv.note(ok ? (saved ? "已取消本机收藏" : "已收藏到本机") : "收藏已满（500 条），请先移除不再需要的视频");
        if (current.type == STARS) refresh();
    }

    private void navigateBack() {
        browseAfterLoad = false;
        if (railFocus >= 0) { closeRail(); return; }
        if (!top) {
            top = true;
            select();
        } else if (current.local() && !current.query.isEmpty()) {
            current.query = "";
            refresh();
        } else if (SystemClock.elapsedRealtime() - backAt < 2000 && backAt != 0) finish();
        else {
            backAt = SystemClock.elapsedRealtime();
            tv.note("再按一次返回退出");
        }
    }

    private void search() {
        searchText(shelves[SEARCH].query);
    }

    private void searchText(String initial) {
        SearchKeyboard.Input choose=text->searchTypes(text.trim(),0);
        SearchKeyboard keyboard = new SearchKeyboard(this,tv,prefs,initial,workers,choose,
                text->input(text,choose,false,()->searchText(text),"搜索"),false).directVideo(this::submit);
        if (current.searchEmpty()) tv.onBack(keyboard, this::leavePanel);
        tv.show(keyboard);
    }

    private void searchTypes(String query,int focus) {
        if(query.isEmpty()) { tv.note("请输入关键词"); searchText(query); return; }
        if(Video.validId(query)) { submit(query); return; }
        SearchResults.Type[] types=SearchResults.Type.values();
        String[] labels=new String[types.length+1];
        for(int i=0;i<types.length;i++) labels[i]=types[i].label;
        labels[types.length]="修改关键词";
        tv.menu("分类搜索",query,labels,focus,i->{
            if(i==types.length) { searchText(query); return; }
            if(i==0) { submit(query); return; }
            prefs.remember(query);
            searchPage(query,types[i],1);
        },()->searchText(query));
    }

    private void searchPage(String query,SearchResults.Type type,int page) {
        this.<SearchResults>browse(type.label,c->java.util.Collections.singletonList(
                SearchResults.load(c,type,query,page)),rows->searchRows(query,type,page,rows.get(0),0),
                ()->searchTypes(query,type.ordinal()));
    }

    private void searchRows(String query,SearchResults.Type type,int page,SearchResults data,int focus) {
        List<String> labels=new ArrayList<>();
        for(SearchResults.Hit hit:data.rows) labels.add(hit.caption);
        int next=data.more?labels.size():-1;
        if(data.more) labels.add("下一页");
        int previous=page>1?labels.size():-1;
        if(page>1) labels.add("上一页");
        labels.add("切换分类");
        Runnable back=()->searchTypes(query,type.ordinal());
        tv.menu(type.label+" · 第 "+page+" 页",query+(data.rows.isEmpty()?"    暂无结果":""),
                labels.toArray(new String[0]),focus,i->{
            if(i==next || i==previous) { searchPage(query,type,i==next?page+1:page-1); return; }
            if(i==data.rows.size() || i==labels.size()-1) { back.run(); return; }
            SearchResults.Hit hit=data.rows.get(i);
            Runnable again=()->searchRows(query,type,page,data,i);
            if(type==SearchResults.Type.USER) authorMenu(new Catalog.Creator(hit.id,hit.title),again);
            else if(type==SearchResults.Type.ARTICLE) {
                Runnable read=()->HomeActivity.this.<ReplyPage.Post>browse("专栏正文",c->java.util.Collections.singletonList(
                        Article.read(c,hit)),rows->tv.readPost(rows.get(0),again),again);
                if(hit.summary.isEmpty()) read.run();
                else tv.menu(hit.title,"摘要    "+hit.summary,new String[]{"阅读正文","返回"},0,k->{
                    if(k==0) read.run(); else again.run();
                },again);
            } else if(type==SearchResults.Type.LIVE) {
                resumeAfterPlayback=again;
                startActivity(new Intent(this,LiveActivity.class).putExtra("room",hit.id).putExtra("title",hit.caption));
            } else HomeActivity.this.<Bangumi>browse("剧集详情",c->java.util.Collections.singletonList(
                    Bangumi.season(c,hit.id)),rows->pgcSeason(rows.get(0),rows.get(0).episodes.isEmpty()?0:1,again,0),again);
        },back);
    }

    private void localSearch() {
        SearchKeyboard.Input find = text -> {
            current.query = text.trim();
            current.selected = 0;
            reloadLocal();
            top = current.items.isEmpty();
            bind();
        };
        tv.show(new SearchKeyboard(this,tv,prefs,current.query,workers,find,
                text -> input(text,find,true),true));
    }

    private void input(String text, SearchKeyboard.Input accept, boolean local) {
        input(text,accept,local,null);
    }

    private void input(String text, SearchKeyboard.Input accept, boolean local,Runnable cloudBack) {
        input(text,accept,local,cloudBack,"搜索云端观看记录");
    }

    private void input(String text, SearchKeyboard.Input accept, boolean local,Runnable cloudBack,String cloudTitle) {
        EditText field = new EditText(this);
        field.setSingleLine(true);
        field.setFilters(new InputFilter[]{new InputFilter.LengthFilter(SearchKeys.LIMIT)});
        field.setHint(cloudTitle.startsWith("@用户") ? "输入用户昵称" : "关键词或 BV 号");
        field.setText(text);
        field.selectAll();
        field.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle(cloudBack!=null ? cloudTitle : local ? "搜索本机记录" : "搜索视频")
                .setView(field).setPositiveButton("搜索", (d, i) -> accept.accept(field.getText().toString()))
                .setNegativeButton("取消", (d,i)->{ if(cloudBack!=null) cloudBack.run(); }).create();
        if(cloudBack!=null) dialog.setOnCancelListener(d->cloudBack.run());
        field.setOnEditorActionListener((v, action, event) -> {
            if (action != EditorInfo.IME_ACTION_SEARCH && action != EditorInfo.IME_ACTION_DONE &&
                    (event == null || event.getKeyCode() != KeyEvent.KEYCODE_ENTER)) return false;
            dialog.dismiss();
            accept.accept(field.getText().toString());
            return true;
        });
        dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE);
        tv.show(dialog);
        field.requestFocus();
    }

    private void submit(String input) {
        String keyword = input.trim();
        if (keyword.isEmpty()) { tv.note("请输入关键词"); return; }
        detailParents.clear();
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
        String title = TITLES[current.type];
        Video item = current.items.isEmpty() ? null : current.items.get(current.selected);
        List<String> labels = new ArrayList<>();
        labels.add("搜索本机" + title);
        labels.add(stars ? "云端收藏夹" : "云端观看记录");
        if(stars) labels.add("我的订阅");
        labels.add("稍后再看");
        UploadQueue savedQueue=stars?null:prefs.queue();
        if(savedQueue!=null) labels.add("播放队列");
        if (!current.query.isEmpty()) labels.add("清除筛选");
        if (!stars) labels.add(prefs.paused() ? "恢复观看与搜索记录" : "暂停观看与搜索记录");
        if (item != null) {
            labels.add("批量管理");
            labels.add(stars ? "取消本机收藏" : "删除这条记录");
            if (current.query.isEmpty()) labels.add("清空本机" + title);
        }
        tv.menu(title, item == null ? "仅保存在本机" : item.title,
                labels.toArray(new String[0]), 0, pos -> {
            String action = labels.get(pos);
            if (pos == 0) localSearch();
            else if(action.equals("播放队列")) {
                tv.menu("投稿播放队列",savedQueue.current.title,new String[]{"继续播放","清除队列"},0,k->{
                    if(k==0) startQueue(savedQueue,this::manageLocal);
                    else { prefs.queue(null); manageLocal(); }
                },this::manageLocal);
            }
            else if(action.equals("我的订阅")) subscriptions(1,this::manageLocal);
            else if(action.equals("稍后再看")) later(null,this::manageLocal);
            else if(action.equals("云端观看记录")) cloudHistory();
            else if(action.equals("云端收藏夹")) favorites(null,this::manageLocal,0);
            else if (action.equals("清除筛选")) { current.query = ""; refresh(); }
            else if (action.equals("恢复观看与搜索记录") || action.equals("暂停观看与搜索记录")) {
                prefs.set("pauseRecords",prefs.paused() ? 0 : 1);
                tv.note(prefs.paused() ? "已暂停观看记录、搜索历史和搜索联想" : "已恢复记录和联想");
                refresh();
            } else if (action.equals("批量管理")) {
                batch(new LocalLibrary(current.items,stars),current.selected+2);
            } else if (action.startsWith("清空")) {
                tv.menu(action + "？","此操作只影响本机",new String[]{"取消","清空"},0,sure -> {
                    if (sure == 1) { prefs.clear(name); refresh(); }
                });
            } else if (item != null && action.equals(stars ? "取消本机收藏" : "删除这条记录")) {
                prefs.save(name,item,true);
                refresh();
            }
        });
    }

    private void favorites(Video video,Runnable back,int focus) {
        Account.Login who=Account.currentLogin();
        if(who==null) {
            tv.menu("云端收藏夹","扫码登录后查看账号创建的收藏夹。",new String[]{"扫码登录","返回"},0,i->{
                if(i==0) account.open(()->{ if(Account.loggedIn()) favorites(video,back,focus); else back.run(); });
                else back.run();
            },back);
            return;
        }
        this.<CloudFavorites.Folder>browse("云端收藏夹",c->CloudFavorites.folders(c,who,video==null?0:video.aid),folders->{
            if(who!=Account.currentLogin()) { back.run(); return; }
            String[] rows=new String[folders.size()];
            for(int n=0;n<rows.length;n++) {
                CloudFavorites.Folder f=folders.get(n);
                rows[n]=(video==null ? "" : f.state==1 ? "已收藏    " : f.state==0 ? "未收藏    " : "状态未知    ")+
                        f.title+"    "+f.count+" 条";
            }
            tv.menu("云端收藏夹",video==null ? "选择收藏夹浏览普通视频" : video.title,rows,
                    Math.min(focus,rows.length-1),n->{
                CloudFavorites.Folder folder=folders.get(n);
                Runnable reload=()->favorites(video,back,n);
                if(video==null) { new FavoritesScreen(who,folder,reload).load(1,0,"",reload); return; }
                if(folder.state!=0 && folder.state!=1) { tv.note("无法确认收藏状态"); back.run(); return; }
                String action=folder.state==1?"从此收藏夹移除":"添加到此收藏夹";
                tv.menu(action+"？",folder.title+"\n"+video.title,new String[]{"取消","确认"+action},0,i->{
                    if(i==0) { reload.run(); return; }
                    Catalog task=details=new Catalog();
                    Runnable cancel=()->{ cancelDetail(); tv.note("请重新查看收藏状态"); back.run(); };
                    loading=tv.menu(action,"正在提交",new String[]{"停止等待"},0,k->cancel.run(),cancel);
                    workers.execute(()->{
                        String message=null;
                        try { CloudFavorites.change(task.net,who,video.aid,folder); }
                        catch(Exception ex) { message=ex instanceof Transport.Failure ? ex.getMessage() :
                                "结果未确认，请刷新状态核对"; }
                        String error=message;
                        runOnUiThread(()->{
                            if(details!=task || destroyed) return;
                            cancelDetail();
                            if(error==null) { tv.note("已提交收藏变更"); reload.run(); }
                            else tv.menu(action,error,new String[]{"刷新状态","返回"},0,k->{
                                if(k==0) reload.run(); else back.run();
                            },back);
                        });
                    });
                },reload);
            },back);
        },back);
    }

    private void later(Video item,Runnable back) {
        Account.Login who=Account.currentLogin();
        if(who==null) {
            tv.menu("稍后再看","登录后可同步普通视频",new String[]{"扫码登录","返回"},0,i->{
                if(i==0) account.open(()->{ if(Account.loggedIn()) later(item,back); else back.run(); });
                else back.run();
            },back);
        } else if(item==null) new FavoritesScreen(who,null,back).load(1,0,"",back);
        else changeLater(who,item,true,back,back);
    }

    private void changeLater(Account.Login who,Video v,boolean add,Runnable back,Runnable refresh) {
        String title=add?"加入稍后再看":"移出稍后再看";
        tv.menu(title,v.title,new String[]{"取消","确认"+title},0,i->{
            if(i==0) { back.run(); return; }
            Catalog task=details=new Catalog();
            Runnable stop=()->{ cancelDetail(); tv.note("结果未知，请刷新列表核对"); back.run(); };
            loading=tv.menu(title,"正在提交",new String[]{"停止等待"},0,k->stop.run(),stop);
            workers.execute(()->{
                try {
                    CloudFavorites.submit(task.net,who,CloudFavorites.laterRequest(who,v.aid,add),"稍后再看");
                } catch(Exception e) {
                    runOnUiThread(()->{
                        if(destroyed || details!=task) return;
                        cancelDetail();
                        tv.note(e instanceof Transport.Failure?e.getMessage():"结果未知，请刷新列表核对");
                        back.run();
                    });
                    return;
                }
                runOnUiThread(()->{
                    if(destroyed || details!=task) return;
                    cancelDetail();
                    tv.note("已"+title);
                    refresh.run();
                });
            });
        },back);
    }

    private final class FavoritesScreen {
        final Account.Login who;
        final CloudFavorites.Folder folder;
        final Runnable back;
        final String title;
        final String[] sorts;
        FavoritesScreen(Account.Login who,CloudFavorites.Folder folder,Runnable back) {
            this.who=who; this.folder=folder;
            title=folder==null?"稍后再看":folder.title;
            sorts=folder==null?new String[]{"最新加入","最早加入"}:CloudFavorites.LABELS; this.back=back;
        }
        void load(int page,int order,String query,Runnable cancel) {
            HomeActivity.this.<CloudFavorites>browse(title,c->java.util.Collections.singletonList(
                    folder==null?CloudFavorites.later(c,who,page,order,query):CloudFavorites.load(c,who,folder,page,order,query)),results->
                    show(results.get(0),page,order,query,0),cancel);
        }
        void show(CloudFavorites data,int page,int order,String query,int focus) {
            if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); return; }
            List<String> rows=new ArrayList<>();
            for(Video v:data.videos) rows.add(v.title+"    "+v.author);
            int next=data.more ? rows.size() : -1;
            if(data.more) rows.add("下一页");
            int previous=page>1 ? rows.size() : -1;
            if(page>1) rows.add("上一页");
            int sort=rows.size();
            rows.add("排序    "+sorts[order]);
            rows.add("搜索"+title);
            if(!query.isEmpty()) rows.add("清除搜索");
            rows.add("刷新");
            tv.menu(title+" · 第 "+page+" 页",data.videos.isEmpty() ? "本页没有可播放的普通视频" :
                    query.isEmpty() ? "选择视频查看详情" : "搜索 “"+query+"”",rows.toArray(new String[0]),focus,i->{
                Runnable again=()->show(data,page,order,query,i);
                if(i<data.videos.size()) {
                    if(folder==null) {
                        Video v=data.videos.get(i);
                        List<String> choices=new ArrayList<>();
                        choices.add("视频详情");
                        if(v.position>0) choices.add("继续播放    "+Video.time(v.position/1000));
                        if(v.cid>0) choices.add("从头播放");
                        choices.add("移出稍后再看");
                        tv.menu(v.title,v.author,choices.toArray(new String[0]),0,k->{
                            if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); return; }
                            if(k==choices.size()-1) changeLater(who,v,false,again,
                                    ()->load(data.videos.size()==1 && !data.more && page>1?page-1:page,order,query,back));
                            else if(k==0) {
                                detailParents.clear();
                                detailParents.addLast(again);
                                openChild(v,false);
                            } else {
                                resumeAfterPlayback=again;
                                start(k==1?v:v.progress(0));
                            }
                        },again);
                        return;
                    }
                    detailParents.clear();
                    detailParents.addLast(again);
                    openChild(data.videos.get(i),false);
                } else if(i==next) load(page+1,order,query,again);
                else if(i==previous) load(page-1,order,query,again);
                else if(i==sort) tv.menu("排序",title,sorts,order,
                        k->load(1,k,query,again),again);
                else if(i==sort+1) {
                    SearchKeyboard.Input find=value->load(1,order,value.trim(),again);
                    SearchKeyboard keyboard=new SearchKeyboard(HomeActivity.this,tv,prefs,query,workers,find,
                            text->input(text,find,false,again,"搜索"+title),true,false,true,"搜索"+title);
                    keyboard.setOnCancelListener(d->again.run());
                    tv.show(keyboard);
                } else if(i==rows.size()-1) load(page,order,query,again);
                else load(1,order,"",again);
            },back);
        }
    }

    private void cloudHistory() {
        if(!Account.loggedIn()) {
            tv.menu("云端观看记录","扫码登录后查看视频、剧集、直播和专栏记录。",new String[]{"扫码登录","返回"},0,i->{
                if(i==0) account.open(()->{ if(Account.loggedIn()) cloudHistory(); else manageLocal(); });
                else manageLocal();
            },this::manageLocal);
        } else new HistoryScreen("").load(0,this::manageLocal);
    }

    private final class HistoryScreen {
        final String query;
        final boolean live;
        final Account.Login who=Account.currentLogin();
        final List<CloudHistory.Cursor> cursors=new ArrayList<>();
        HistoryScreen(String query) { this(query,false); }
        HistoryScreen(String query,boolean live) {
            this.live=live;
            this.query=query;
            cursors.add(new CloudHistory.Cursor(0,0));
        }
        void load(int index,Runnable cancel) {
            CloudHistory.Cursor cursor=cursors.get(index);
            HomeActivity.this.<CloudHistory>browse("云端观看记录",c->java.util.Collections.singletonList(
                    CloudHistory.fetch(c,who,query,index+1,cursor,live)),pages->show(pages.get(0),index,0),cancel);
        }
        void manage(CloudHistory page,Runnable back) {
            CloudHistory.Selection selection=new CloudHistory.Selection(page);
            List<String> items=new ArrayList<>();
            items.add("暂停 / 恢复云端观看记录");
            if(!selection.entries.isEmpty()) items.add("批量删除本页记录");
            items.add("清空全部云端观看记录");
            tv.menu("管理云端观看记录","影响账号的所有设备，不修改本机记录",items.toArray(new String[0]),0,i->{
                if(i==0) HomeActivity.this.<Boolean>browse("查询云端记录状态",task->
                        java.util.Collections.singletonList(CloudHistory.status(task.net,who)),state->
                        confirmWrite(state.get(0)?CloudHistory.Action.RESUME:CloudHistory.Action.PAUSE,
                                java.util.Collections.emptySet(),"此开关影响账号的所有设备，本机记录设置保持不变。",back),back);
                else if(i==items.size()-1) confirmWrite(CloudHistory.Action.CLEAR,java.util.Collections.emptySet(),
                        "将删除该账号所有设备、所有类型的云端观看记录，包括未显示和未匹配搜索的内容。无法撤销。",back);
                else selectRows(selection,back);
            },back);
        }

        void selectRows(CloudHistory.Selection selection,Runnable back) {
            String hint="确定勾选，菜单键回到顶部。同一云端记录的分 P 合并显示。";
            Tv.MenuDialog panel=tv.menu("批量删除云端观看记录",hint,selection.labels(),0,i->{},back);
            panel.stayOpen=true;
            panel.update(hint,selection.labels(),i->{
                if(i==0) {
                    if(selection.checked.isEmpty()) { tv.note("请先选择记录"); return; }
                    panel.dismiss();
                    confirmWrite(CloudHistory.Action.REMOVE,new java.util.LinkedHashSet<>(selection.checked),
                            "将从账号删除 "+selection.checked.size()+" 条云端记录，无法撤销。",()->selectRows(selection,back));
                } else {
                    selection.toggle(i);
                    panel.update(hint,selection.labels(),null);
                }
            });
        }

        void confirmWrite(CloudHistory.Action action,java.util.Set<String> ids,String hint,Runnable back) {
            if(who==null || who!=Account.currentLogin()) { tv.note("登录状态已变化"); return; }
            tv.menu(action.label,"UID "+who.uid+"    "+hint,new String[]{"取消","确认"+action.label},0,i->{
                if(i==0) { back.run(); return; }
                Catalog task=details=new Catalog();
                Runnable stop=()->{ cancelDetail(); tv.note("操作结果未知，请重新查看云端记录"); manageLocal(); };
                loading=tv.menu(action.label,"正在提交，请勿重复操作",new String[]{"停止等待"},0,k->stop.run(),stop);
                workers.execute(()->{
                    String message;
                    try {
                        ProgressSync.reset();
                        CloudFavorites.submit(task.net,who,CloudHistory.write(who,action,ids),"云端记录");
                        message=action.label+"成功";
                    } catch(Exception e) {
                        message=e instanceof Transport.Failure?e.getMessage():"结果未知，请重新核对状态";
                    }
                    String result=message;
                    runOnUiThread(()->{
                        if(destroyed || details!=task) return;
                        cancelDetail();
                        if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); return; }
                        tv.note(result);
                        new HistoryScreen(action==CloudHistory.Action.CLEAR?"":query,live).load(0,HomeActivity.this::manageLocal);
                    });
                });
            },back);
        }

        void search(Runnable back) {
            SearchKeyboard.Input find=value->new HistoryScreen(value.trim(),live).load(0,back);
            SearchKeyboard keyboard=new SearchKeyboard(HomeActivity.this,tv,prefs,query,workers,find,
                    text->input(text,find,false,back),true,false,true);
            keyboard.setOnCancelListener(d->back.run());
            tv.show(keyboard);
        }

        void show(CloudHistory page,int index,int focus) {
            if(who==null || who!=Account.currentLogin()) { tv.note("登录状态已变化"); return; }
            List<String> labels=new ArrayList<>();
            for(CloudHistory.Entry e:page.rows) labels.add(e.label());
            boolean more=page.next!=null;
            if(more) for(int i=0;i<=index;i++) if(cursors.get(i).key().equals(page.next.key())) more=false;
            int next=more ? labels.size() : -1;
            if(more) labels.add("下一页");
            int previous=index>0 ? labels.size() : -1;
            if(index>0) labels.add("上一页");
            int toggle=labels.size();
            labels.add(live?"查看视频记录":"查看直播记录");
            int search=labels.size();
            labels.add("搜索云端观看记录");
            int manageIndex=labels.size();
            labels.add("管理云端观看记录");
            if(!query.isEmpty()) labels.add("清除搜索");
            labels.add("刷新");
            String hint="长按菜单键搜索    "+(query.isEmpty() ? "" : "搜索 “"+query+"”    ")+
                    (page.rows.isEmpty() ? "本页没有可打开的记录" : "进度同步可在本机记录与隐私中设置");
            Tv.MenuDialog dialog=tv.menu((!query.isEmpty()?"搜索结果":live?"直播记录":"云端观看记录")+" · 第 "+(index+1)+" 页",hint,labels.toArray(new String[0]),focus,i->{
                Runnable back=()->show(page,index,i);
                if(i<page.rows.size()) {
                    CloudHistory.Entry row=page.rows.get(i);
                    boolean room=row.kind.equals("live"),article=row.kind.startsWith("article");
                    List<String> actions=new ArrayList<>();
                    if(room) actions.add("进入直播间");
                    else if(article) actions.add("阅读专栏");
                    else if(row.seasonOnly) actions.add("查看选集");
                    else {
                        if(row.position>0) actions.add("继续播放    "+Video.time(row.position/1000));
                        actions.add("从头播放");
                    }
                    int remove=actions.size();
                    if(row.key!=null) actions.add("删除云端记录");
                    tv.menu(row.title,row.label(),actions.toArray(new String[0]),0,n->{
                        if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); return; }
                        if(n==remove) {
                            confirmWrite(CloudHistory.Action.REMOVE,java.util.Collections.singleton(row.key),
                                    "将删除此条云端记录，可能包含其他分 P。无法撤销。 "+row.title,back);
                        } else if(room) {
                            resumeAfterPlayback=back;
                            startActivity(new Intent(HomeActivity.this,LiveActivity.class)
                                    .putExtra("room",row.destination).putExtra("title",row.title));
                        } else if(article) {
                            HomeActivity.this.<ReplyPage.Post>browse("专栏正文",c->java.util.Collections.singletonList(
                                    Article.read(c,new SearchResults.Hit(row.destination,row.title,row.title,""))),
                                    rows->tv.readPost(rows.get(0),back),back);
                        } else if(row.seasonOnly) {
                            HomeActivity.this.<Bangumi>browse("查看选集",c->java.util.Collections.singletonList(
                                    Bangumi.season(c,row.destination)),rows->pgcSeason(rows.get(0),
                                    rows.get(0).episodes.isEmpty()?0:1,back,0),back);
                        } else if(row.video!=null) {
                            resumeAfterPlayback=back;
                            start(n==0?row.video:row.video.progress(0));
                        } else HomeActivity.this.<Video>browse("剧集详情",c->java.util.Collections.singletonList(
                                row.resolve(Bangumi.byEpisode(c,row.destination))),rows->{
                            if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); return; }
                            resumeAfterPlayback=back;
                            start(n==0?rows.get(0):rows.get(0).progress(0));
                        },back);
                    },back);
                } else if(i==toggle) {
                    new HistoryScreen("",!live).load(0,back);
                } else if(i==next) {
                    cursors.subList(index+1,cursors.size()).clear();
                    cursors.add(page.next);
                    load(index+1,back);
                } else if(i==previous) load(index-1,back);
                else if(i==manageIndex) manage(page,back);
                else if(i==search) search(back);
                else if(i==labels.size()-1) load(index,back);
                else new HistoryScreen("",live).load(0,back);
            },HomeActivity.this::manageLocal);
            dialog.onMenuHold(()->{
                int selected=dialog.list.getSelectedItemPosition();
                dialog.dismiss();
                search(()->show(page,index,selected<0?focus:selected));
            });
        }
    }

    private void batch(LocalLibrary selection, int focus) {
        String hint = "确定勾选，菜单键返回顶部确认    仅影响本机";
        Tv.MenuDialog dialog = tv.menu("批量管理", hint,selection.choices(),focus,i -> {});
        dialog.stayOpen = true;
        dialog.update(hint,selection.choices(),i -> {
            if (i == 0) {
                if (selection.checked.isEmpty()) { tv.note("请先选择视频"); return; }
                dialog.dismiss();
                Runnable cancel = () -> batch(selection,0);
                tv.menu("移除所选 " + selection.checked.size() + " 条" + TITLES[current.type] + "？",
                        "移除后无法撤销",new String[]{"取消","确认移除"},0,sure -> {
                    if (sure == 0) cancel.run();
                    else {
                        int count = prefs.removeSelected(selection);
                        refresh();
                        tv.note("已移除 " + count + " 条");
                    }
                },cancel);
            } else {
                if (i == 1) selection.all(); else selection.toggle(i-2);
                dialog.update(hint,selection.choices(),null);
            }
        });
    }

    private void open(Video video) { open(video, prefs.option("direct", 0) == 1); }

    private final java.util.ArrayDeque<Runnable> detailParents = new java.util.ArrayDeque<>();

    private void parentDetail() {
        if (!detailParents.isEmpty()) detailParents.removeLast().run();
    }

    private void open(Video video, boolean direct) {
        detailParents.clear();
        openChild(video, direct);
    }

    private void openChild(Video video, boolean direct) {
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
            if (pos == 0 && video.cid > 0) play(video); else parentDetail();
        });
        loading.setOnCancelListener(dialog -> { cancelDetail(); parentDetail(); });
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
                    prefs.log.record(LocalLog.Area.DETAILS,e);
                    String[] retry = video.cid > 0 ? new String[]{"直接播放", "重试详情"} : new String[]{"重试详情"};
                    tv.menu(video.title, Transport.explain(e), retry, 0, index -> {
                        if (video.cid > 0 && index == 0) play(video); else openChild(video, direct);
                    }, this::parentDetail);
                });
            }
        });
    }

    private java.util.concurrent.atomic.AtomicReference<MediaReader> downloading;

    private java.io.File offlineRoot() { return new java.io.File(getFilesDir(),"offline"); }

    private void expandOffline(OfflineBatch batch,java.util.Set<String> targets,int focus,Runnable back) {
        Runnable restore=()->selectOffline(batch,focus,back);
        this.<OfflineBatch>browse("展开合集分 P",task->{
            int[] progress={0};
            return java.util.Collections.singletonList(batch.expand(targets,v->{
                if(task.net.closed()) throw new InterruptedException();
                String message=(++progress[0])+" / "+targets.size()+"    "+v.title;
                runOnUiThread(()->{
                    if(details==task && loading!=null) loading.update(message,new String[]{"取消展开"},null);
                });
                return task.details(v).pages;
            }));
        },result->{
            OfflineBatch next=result.get(0);
            if(next.failures>0) tv.note(next.failures+" 个投稿未能展开，保留原选择，可长按重试");
            selectOffline(next,focus,back);
        },restore);
    }

    private void selectOffline(OfflineBatch batch,int focus,Runnable back) {
        String hint=batch.source!=null && batch.source.albumId>0 && batch.selection.rows.size()>batch.source.pages.size()
                ? "确定勾选，长按展开其他投稿，菜单键回到顶部。"
                : "确定勾选，菜单键回到顶部。返回取消。";
        Tv.MenuDialog panel=tv.menu("批量管理",hint,batch.rows(),focus,i->{},back);
        panel.stayOpen=true;
        panel.list.setOnItemLongClickListener((parent,view,i,id)->{
            if(i<2) return false;
            Video item=batch.selection.rows.get(i-2);
            if(!batch.pending(item)) return false;
            panel.dismiss();
            expandOffline(batch,java.util.Collections.singleton(item.bvid),i,back);
            return true;
        });
        panel.update(hint,batch.rows(),i->{
            if(i!=0) {
                if(i==1) batch.selection.all(); else batch.selection.toggle(i-2);
                panel.update(hint,batch.rows(),null);
                return;
            }
            List<Video> chosen=batch.chosen();
            if(chosen.isEmpty()) { tv.note("请先选择视频"); return; }
            panel.dismiss();
            Runnable cancel=()->selectOffline(batch,0,back);
            if(batch.saved==null) {
                java.util.Set<String> pending=new java.util.HashSet<>();
                for(Video v:chosen) if(batch.pending(v)) pending.add(v.bvid);
                if(pending.isEmpty()) runOffline(chosen,CacheAction.SAVE,back,batch.source);
                else tv.menu("确认缓存",pending.size()+" 个投稿尚未展开。展开后会勾选其所有分 P，可继续调整。",
                        new String[]{"展开所选投稿的全部分 P","仅缓存已勾选的条目","返回选择"},0,k->{
                    if(k==0) expandOffline(batch,pending,0,back);
                    else if(k==1) runOffline(chosen,CacheAction.SAVE,back,batch.source);
                    else cancel.run();
                },cancel);
                return;
            }
            String summary=chosen.size()+" 条    "+batch.bytes()/1024+" KB";
            List<Video> complete=batch.chosen(false), partial=batch.chosen(true);
            String[] actions=partial.isEmpty() ? new String[]{"更新弹幕","删除缓存","更新字幕","更新音量均衡","更新片段","更新合集信息","返回"} :
                    new String[]{"继续下载    "+partial.size()+" 条","删除缓存","更新已完成视频弹幕    "+complete.size()+" 条","更新已完成视频字幕    "+complete.size()+" 条","更新音量均衡","更新片段","更新合集信息","返回"};
            tv.menu("管理所选缓存",summary,actions,0,action->{
                if(action==0 && !partial.isEmpty()) runOffline(partial,CacheAction.SAVE,back);
                else if(action==0 || (action==2 && !partial.isEmpty())) {
                    if(complete.isEmpty()) { tv.note("请先完成下载"); cancel.run(); }
                    else runOffline(complete,CacheAction.COMMENTS,back);
                }
                else if(action>=actions.length-5 && action<actions.length-1) {
                    if(complete.isEmpty()) { tv.note("请先完成下载"); cancel.run(); }
                    else runOffline(complete,new CacheAction[]{CacheAction.SUBTITLES,CacheAction.LEVEL,CacheAction.MARKS,CacheAction.ALBUM}[action-actions.length+5],back);
                }
                else if(action==1) tv.menu("删除所选缓存？",summary+"    视频、弹幕和字幕将同时删除，无法撤销。",
                        new String[]{"取消","确认删除"},0,sure->{
                    if(sure==1) runOffline(chosen,CacheAction.DELETE,back); else cancel.run();
                },cancel);
                else cancel.run();
            },cancel);
        });
    }

    private enum CacheAction { SAVE, COMMENTS, SUBTITLES, LEVEL, MARKS, ALBUM, DELETE }

    private void runOffline(List<Video> videos,CacheAction action,Runnable back) {
        runOffline(videos,action,back,null);
    }

    private void runOffline(List<Video> videos,CacheAction action,Runnable back,Catalog.Detail source) {
        Catalog task=details=new Catalog();
        CommunityEndpoint server=prefs.communityService();
        java.util.concurrent.atomic.AtomicReference<MediaReader> activeReader=
                downloading=new java.util.concurrent.atomic.AtomicReference<>();
        String title=action==CacheAction.SAVE ? "离线缓存" : action==CacheAction.DELETE ? "删除缓存" :
                action==CacheAction.MARKS?"更新片段":action==CacheAction.ALBUM?"更新合集信息":
                action==CacheAction.LEVEL?"更新音量均衡":action==CacheAction.SUBTITLES ? "更新字幕" : "更新弹幕";
        String[] rows={action==CacheAction.DELETE ? "停止后续删除" : "取消任务"};
        Runnable cancel=()->{ cancelDetail(); back.run(); };
        Tv.MenuDialog panel=tv.menu(title,"正在准备…",rows,0,i->cancel.run(),cancel);
        loading=panel;
        int quality=prefs.qn();
        boolean light=prefs.light();
        workers.execute(()->{
            int[] missing={0,0,0,0};
            Catalog.Detail[] lastAlbum={source};
            OfflineBatch.Result result=OfflineBatch.execute(videos,task.net,(v,index)->{
                String label=(index+1)+" / "+videos.size()+"    "+v.label();
                runOnUiThread(()->{
                    if(details!=task) return;
                    if(action==CacheAction.SAVE) panel.progress(0);
                    panel.update(label,rows,null);
                });
                java.io.File folder=Offline.folder(offlineRoot(),v);
                if(action==CacheAction.DELETE) {
                    if(!Offline.remove(folder) || !Offline.remove(Offline.partialDir(folder))) throw new Transport.Failure("未能删除缓存");
                    return;
                }
                if(action==CacheAction.MARKS) {
                    OfflineExtras.refresh(task,Offline.read(folder),server);
                    return;
                }
                if(action==CacheAction.ALBUM) {
                    if(lastAlbum[0]==null || !lastAlbum[0].video.bvid.equals(v.bvid)) lastAlbum[0]=task.details(v);
                    if(!task.net.closed()) OfflineExtras.saveAlbum(Offline.read(folder),lastAlbum[0]);
                    return;
                }
                if(action==CacheAction.LEVEL) {
                    Offline cached=Offline.read(folder);
                    Loudness level=task.loudness(v,cached.quality);
                    if(!task.net.closed()) Loudness.save(folder,level);
                    return;
                }
                if(action==CacheAction.SUBTITLES) {
                    if(OfflineSubtitles.refresh(Offline.read(folder),task)==0)
                        throw new Transport.Failure("未获取到字幕，保留已有缓存");
                    return;
                }
                if(action==CacheAction.COMMENTS) {
                    OfflineComments.refresh(Offline.read(folder),task.net,light);
                    return;
                }
                Catalog.Stream stream=task.playback(v,quality);
                Offline saved;
                try(MediaReader reader=MediaReader.download(stream)) {
                    activeReader.set(reader);
                    if(task.net.closed()) return;
                    int[] last={-1};
                    saved=Offline.save(offlineRoot(),v,stream,new Offline.Source() {
                        public int read(long pos,byte[] data,int off,int size) throws java.io.IOException {
                            return reader.read(pos,data,off,size);
                        }
                        public String validator() { return reader.validator(); }
                        public OfflineExtras.Album album() { return OfflineExtras.membership(v,source); }
                    },count->{
                        int percent=(int)(count*100.0/stream.bytes);
                        if(percent==last[0]) return;
                        last[0]=percent;
                        runOnUiThread(()->{
                            if(details!=task) return;
                            panel.progress(percent);
                            panel.update(label+"\n"+percent+"%    "+
                                    count/1024+" / "+stream.bytes/1024+" KB",rows,null);
                        });
                    });
                }
                if(task.net.closed()) return;
                runOnUiThread(()->{
                    if(details==task) panel.update(label+"\n视频已保存，正在缓存弹幕…",rows,null);
                });
                if(source!=null && source.albumId>0) try { OfflineExtras.saveAlbum(saved,source); }
                catch(Exception ignored) { missing[3]++; }
                if(stream.level!=null) try { Loudness.save(folder,stream.level); } catch(java.io.IOException ignored) { }
                try { OfflineComments.refresh(saved,task.net,light); }
                catch(Exception | OutOfMemoryError ignored) { missing[0]++; }
                if(task.net.closed()) return;
                runOnUiThread(()->{
                    if(details==task) panel.update(label+"\n正在缓存字幕…",rows,null);
                });
                try { OfflineSubtitles.refresh(saved,task); }
                catch(Exception | OutOfMemoryError ignored) { missing[1]++; }
                if(prefs.sponsor() && !task.net.closed()) {
                    runOnUiThread(()->{
                        if(details==task) panel.update(label+"\n正在缓存空降片段…",rows,null);
                    });
                    try { OfflineExtras.refresh(task,saved,server); }
                    catch(Exception ignored) { missing[2]++; }
                }
            });
            runOnUiThread(()->{
                if(details!=task || destroyed) return;
                cancelDetail();
                Runnable done=action==CacheAction.SAVE && result.success>0 ? ()->offlineList(back) : back;
                String summary="成功 "+result.success+" 条，失败 "+result.failed+" 条"+
                        (missing[0]>0 ? "，"+missing[0]+" 条弹幕未更新" : "")+
                        (missing[1]>0 ? "，"+missing[1]+" 项字幕未更新" : "")+
                        (missing[2]>0 ? "，"+missing[2]+" 项空降片段未更新" : "")+
                        (missing[3]>0 ? "，"+missing[3]+" 项合集信息未保存" : "");
                if(result.failed>0) {
                    int left=videos.size()-result.failed-result.success;
                    tv.menu(title,summary+(left>0 ? "，未处理 "+left+" 条" : "")+"\n"+result.error,
                            new String[]{"返回"},0,i->done.run(),done);
                } else { tv.note(summary); done.run(); }
            });
        });
    }

    private void offlineList(Runnable back) { offlineList(back,0,""); }

    private void offlineSearch(String query,Runnable back,Runnable cancel) {
        SearchKeyboard.Input choose=text->offlineList(back,0,text.trim());
        SearchKeyboard keyboard=new SearchKeyboard(this,tv,prefs,query,workers,choose,
                text->input(text,choose,true,cancel,"搜索离线缓存"),true,false,false,"搜索离线缓存");
        keyboard.setOnCancelListener(d->cancel.run());
        tv.show(keyboard);
    }

    private void offlineList(Runnable back,int selected,String query) {
        String focusKey=lastOfflineKey;
        lastOfflineKey=null;
        Runnable leave=query.isEmpty()?back:()->offlineList(back);
        this.<Offline>browse(query.isEmpty()?"离线缓存":"离线搜索 · "+query,
                task->Offline.filter(Offline.list(offlineRoot()),query),items->{
            String[] rows=new String[items.size()+2];
            rows[items.size()]="批量管理";
            rows[items.size()+1]="搜索离线缓存";
            long total=0;
            for(int n=0;n<items.size();n++) {
                Offline item=items.get(n);
                total+=item.bytes+item.commentBytes+item.subtitleBytes;
                rows[n]=(item.album==null?"":("第 "+item.album.order+" 集    "))+(item.partial() ? "未完成 "+(int)(item.bytes*100.0/item.total)+"%    " : "")+item.video.title+(item.video.part.isEmpty() ? "" : " · "+item.video.label());
            }
            tv.menu(query.isEmpty()?"离线缓存":"离线搜索 · "+query,
                    items.size()+" 条    共 "+total/1048576+" MB"+(query.isEmpty()?"":"    返回清除筛选"),
                    rows,Offline.focus(items,focusKey,selected),n->{
                Runnable again=()->offlineList(back,n,query);
                if(n==items.size()+1) { offlineSearch(query,back,again); return; }
                if(n==items.size()) { selectOffline(new OfflineBatch(null,items),2,again); return; }
                Offline item=items.get(n);
                if(item.partial()) {
                    tv.menu(rows[n],"重新获取地址后校验文件，画质或文件变化时从头下载。",
                            new String[]{"继续下载","删除未完成缓存"},0,i->{
                        if(i==0) runOffline(java.util.Collections.singletonList(item.video),CacheAction.SAVE,back);
                        else tv.menu("删除未完成缓存？",rows[n],new String[]{"取消","删除"},0,k->{
                            if(k==0) { again.run(); return; }
                            workers.execute(()->{
                                boolean ok=Offline.remove(item.file.getParentFile());
                                runOnUiThread(()->{
                                    if(destroyed || isFinishing()) return;
                                    if(!ok) tv.note("删除失败");
                                    again.run();
                                });
                            });
                        },again);
                    },again);
                    return;
                }
                tv.menu(rows[n],item.bytes/1024+" KB    "+(item.commentBytes>0 ? "含离线弹幕" : "未缓存弹幕")+
                        (item.subtitleBytes>0 ? "    含离线字幕" : "")+
                        (item.album==null?"":"    合集 · "+item.album.title),new String[]{"播放","更新弹幕","更新字幕","更新音量均衡","更新片段","更新合集信息","删除缓存"},0,i->{
                    if(i==0) {
                        Video v=item.video;
                        resumeAfterPlayback=again;
                        Video seen=prefs.find(Preferences.HISTORY,v.bvid,v.cid);
                        startActivityForResult(new Intent(this,PlaybackActivity.class).putExtra("offline",true)
                                .putExtra("video",v.resumeFrom(seen).json().toString()),OFFLINE_PLAYBACK);
                    } else if(i==1) {
                        boolean light=prefs.light();
                        this.<Integer>browse("更新弹幕",task->java.util.Collections.singletonList(
                                OfflineComments.refresh(item,task.net,light)),counts->{
                            tv.note("已更新 "+counts.get(0)+" 条弹幕");
                            again.run();
                        },again);
                    } else if(i==2) {
                        this.<Integer>browse("更新字幕",task->java.util.Collections.singletonList(
                                OfflineSubtitles.refresh(item,task)),counts->{
                            int count=counts.get(0);
                            tv.note(count>0 ? "已保存 "+count+" 条字幕轨道" : "未获取到字幕，保留已有缓存");
                            again.run();
                        },again);
                    } else if(i>=3 && i<=5) {
                        runOffline(java.util.Collections.singletonList(item.video),
                                i==3?CacheAction.LEVEL:i==4?CacheAction.MARKS:CacheAction.ALBUM,again);
                    } else tv.menu("删除缓存？",rows[n],new String[]{"取消","删除"},0,k->{
                        if(k==0) { again.run(); return; }
                        workers.execute(()->{
                            boolean ok=Offline.remove(item.file.getParentFile());
                            runOnUiThread(()->{
                                if(destroyed || isFinishing()) return;
                                if(!ok) tv.note("删除失败");
                                again.run();
                            });
                        });
                    },again);
                },again);
            },leave);
        },leave);
    }

    private void cancelDetail() {
        if (details != null) details.net.cancel();
        MediaReader reader=downloading==null ? null : downloading.getAndSet(null);
        if(reader!=null) reader.close();
        downloading=null;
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
        if (info.episodes.size() > 1) actions.add("选集    共 " + info.episodes.size() + " 集");
        final int star = actions.size();
        actions.add(saved ? "取消本机收藏" : "收藏到本机");
        actions.add("视频 TAG");
        actions.add("相关推荐");
        if (item.aid > 0) actions.add("评论区");
        if (info.mid > 0) actions.add("UP 主空间    " + item.author);
        final int followAction=actions.size();
        if(info.mid>0) actions.add("关注状态    "+item.author);
        final int favAction=actions.size();
        if(item.aid>0 && part.episodeId==0) actions.add("云端收藏夹");
        final int interact=actions.size();
        if(part.episodeId>0) actions.add("番剧三连");
        else if(item.aid>0) actions.add("点赞 · 投币 · 一键三连");
        final int laterAction=actions.size();
        if(item.aid>0 && part.episodeId==0) actions.add("加入稍后再看");
        final int albumAction=info.albumId>0 && part.episodeId==0?actions.size():-1;
        if(albumAction>=0) actions.add("订阅合集 / 取消订阅");
        final int cacheAction=actions.size();
        if(part.episodeId==0) actions.add("离线缓存");
        int appeal=item.aid>0?actions.size():-1;
        if(appeal>=0) actions.add("举报视频");
        Tv.Choice choose = pos -> {
            if (pos == 0) play(part);
            else if (pos > star) {
                Runnable back = () -> detail(info, origin, pos);
                if(pos==appeal) videoAppeal(item.aid,back);
                else if(pos==followAction && info.mid>0) follow(info,back);
                else if(pos==favAction && item.aid>0 && part.episodeId==0) favorites(item,back,0);
                else if(pos==albumAction) {
                    Account.Login who=Account.currentLogin();
                    if(who==null) account.open(back);
                    else subscriptionMenu(who).check(item,info,back);
                }
                else if(pos==interact && part.episodeId>0) episodeAction(part,back);
                else if(pos==interact && pos!=cacheAction) videoActions(info,back);
                else if(pos==laterAction && pos!=cacheAction) later(item,back);
                else if(pos==cacheAction) {
                    boolean album=info.albumId>0 && info.episodes.size()>info.pages.size();
                    String[] choices=new String[info.pages.size()+(album?3:2)];
                    choices[info.pages.size()+1]="批量缓存分 P";
                    if(album) choices[choices.length-1]="批量缓存合集（可展开分 P）";
                    choices[0]="查看已缓存视频";
                    for(int n=0;n<info.pages.size();n++) choices[n+1]=info.pages.get(n).label();
                    tv.menu("离线缓存","选择要缓存的分 P，使用当前默认画质。",choices,last+1,n->{
                        if(n==0) offlineList(back);
                        else if(n>info.pages.size()) {
                            OfflineBatch batch=new OfflineBatch(n==info.pages.size()+1?info.pages:info.episodes,null);
                            batch.source=info;
                            selectOffline(batch,2,back);
                        } else runOffline(java.util.Collections.singletonList(info.pages.get(n-1)),CacheAction.SAVE,back,info);
                    },back);
                } else if (pos == star + 1) browse("视频 TAG", c -> c.tags(part), tags -> {
                    tv.menu("视频 TAG", "选择标签搜索相关视频", tags.toArray(new String[0]), 0,
                            i -> submit(tags.get(i)), back);
                }, back);
                else if (pos == star + 2) browse("相关推荐", c -> c.related(item),
                        list -> videoList("相关推荐", list, 0, back, null, null), back);
                else if (item.aid>0 && pos==star+3) new Discussion(item.aid,null,back).load(1,true,back);
                else authorMenu(info, back);
            } else if (pos == star) {
                toggleStar(item, saved);
                detail(info, origin, pos);
            } else if (resume && pos == 1) start(part.progress(0));
            else {
                String[] entries = new String[info.episodes.size()];
                for (int i = 0; i < entries.length; i++) entries[i] = info.episodes.get(i).label();
                tv.menu("选集", item.title, entries, Math.max(0, info.episodes.indexOf(part)),
                        index -> play(info.episodes.get(index)),
                        () -> detail(info, origin, pos));
            }
        };
        Runnable again = () -> detail(info, origin, selected);
        VideoDetailDialog page = new VideoDetailDialog(this, tv, grid.covers, info, selected, choose);
        if(info.mid>0) page.creator(followAction-1, followAction);
        page.description(() -> tv.reader(item.title, info.description, null, null, again));
        page.action(resume ? label : "▶  立即" + label, 0);
        if(info.episodes.size()>1) page.action("选集  " + info.episodes.size(), star-1);
        if(item.aid>0) page.action("评论" + VideoDetailDialog.count(info.replies), star+3);
        if(part.episodeId>0) page.action("番剧三连", interact);
        else if(item.aid>0) {
            page.action("点赞" + VideoDetailDialog.count(info.likes) + " · 投币", interact);
            page.action("收藏" + VideoDetailDialog.count(info.favorites), favAction);
            page.action("稍后再看", laterAction);
        } else page.action(actions.get(star),star);
        page.more(() -> tv.menu(item.title, item.author + "   ·   " + item.bvid,
                actions.toArray(new String[0]), selected, choose, again));
        page.open(workers, part, star+1, star+2, this::submit, video -> {
            if(detailParents.size()==4) detailParents.removeFirst();
            detailParents.addLast(again);
            openChild(video,false);
        }, this::parentDetail);
    }

    private final android.os.Handler visibilityTimer=new android.os.Handler(android.os.Looper.getMainLooper());
    private final java.util.Set<Transport> visibilityTasks=new java.util.HashSet<>();

    private void stopVisibilityChecks() {
        visibilityTimer.removeCallbacksAndMessages(null);
        for(Transport net:visibilityTasks) net.cancel();
        visibilityTasks.clear();
    }

    private void scheduleVisibility(Account.Login who,long aid,long thread,long id) {
        if(who==null || who!=Account.currentLogin() || prefs.option("verifyReply",1)==0) return;
        if(id<=0) { tv.note("评论已提交，未返回评论编号，暂时无法检查"); return; }
        tv.note("已发送，8 秒后检查评论可见性");
        visibilityTimer.postDelayed(()->{
            if(destroyed || isFinishing() || who!=Account.currentLogin() || prefs.option("verifyReply",1)==0) return;
            Transport net=new Transport();
            visibilityTasks.add(net);
            workers.execute(()->{
                CommentVisibility.Result result=CommentVisibility.check(net,who,aid,thread,id);
                runOnUiThread(()->{
                    if(visibilityTasks.remove(net) && !destroyed && who==Account.currentLogin() &&
                            prefs.option("verifyReply",1)!=0) tv.note("发评反诈 · "+result.label);
                });
            });
        },8000);
    }

    private final class Discussion {
        final long aid;
        final ReplyPage.Post root;
        final Runnable back;
        final boolean guest=!Account.loggedIn();
        final List<String> offsets=new ArrayList<>();
        Discussion(long aid,ReplyPage.Post root,Runnable back) {
            this.aid=aid;
            this.root=root;
            this.back=back;
            offsets.add("");
        }
        void load(int page,boolean hot,Runnable cancel) {
            String offset=offsets.get(page-1);
            browse(root==null?"评论区":"楼中楼",c->java.util.Collections.singletonList(
                    ReplyPage.load(c,aid,root==null?0:root.id,hot,page,guest,offset)),
                    rows->show(rows.get(0),page,hot,0),cancel);
        }
        void show(ReplyPage result,int page,boolean hot,int selected) {
            List<String> labels=new ArrayList<>();
            if(root!=null) labels.add("查看楼主全文    "+root.author);
            for(ReplyPage.Post post:result.posts) labels.add(post.label());
            int next=labels.size();
            if(result.more) labels.add("下一页");
            int prev=labels.size();
            if(page>1) labels.add("上一页");
            int sort=labels.size();
            if(root==null) labels.add(hot?"按时间排序":"按热度排序");
            labels.add("刷新");
            int compose=labels.size();
            labels.add(root==null?"发评论":"回复楼主");
            String title=(root==null?"评论区 · "+(hot?"最热":"最新"):"楼中楼")+"    第 "+page+" 页";
            String description=root==null?(result.posts.isEmpty()?"暂无评论":"确定进楼或回复    右键看图或全文    长按操作    菜单键发评论"):
                    root.author+"    "+root.text;
            Tv.MenuDialog dialog=tv.menu(title,description,labels.toArray(new String[0]),selected,i->{
                Runnable again=()->show(result,page,hot,i);
                if(result.more && i==next) {
                    while(offsets.size()>page) offsets.remove(offsets.size()-1);
                    offsets.add(result.offset);
                    load(page+1,hot,again);
                } else if(page>1 && i==prev) load(page-1,hot,again);
                else if(root==null && i==sort) new Discussion(aid,null,back).load(1,!hot,again);
                else if(i==compose) write(root,"",again,()->load(page,hot,again));
                else if(i==compose-1) load(page,hot,again);
                else {
                    ReplyPage.Post post=result.postAt(root,i);
                    if(post==null) { again.run(); return; }
                    ReplyPage.Open action=post.open(root,false);
                    if(action==ReplyPage.Open.THREAD) new Discussion(aid,post,again).load(1,true,again);
                    else if(action==ReplyPage.Open.FULL) tv.readPost(post,again);
                    else write(post,"",again,()->load(page,hot,again));
                }
            },back,result,root);
            dialog.list.setOnItemLongClickListener((parent,v,i,id)->{
                ReplyPage.Post target=result.postAt(root,i);
                if(target==null) return false;
                dialog.dismiss();
                Runnable again=()->show(result,page,hot,i);
                actions(target,again,()->load(page,hot,again));
                return true;
            });
            dialog.list.setOnKeyListener((v,key,event)->{
                boolean preview=key==android.view.KeyEvent.KEYCODE_DPAD_RIGHT;
                if(!preview && key!=android.view.KeyEvent.KEYCODE_MENU) return false;
                if(event.getAction()==android.view.KeyEvent.ACTION_UP && !event.isCanceled()) {
                    int index=dialog.list.getSelectedItemPosition();
                    ReplyPage.Post target=result.postAt(root,index);
                    if(preview) {
                        // Keep the list, its exact scroll offset and loaded icons under the preview.
                        if(target!=null) {
                            if(target.open(root,true)==ReplyPage.Open.PHOTO) tv.gallery(target);
                            else tv.readPost(target,null);
                        }
                        return true;
                    }
                    Runnable again=()->show(result,page,hot,index);
                    dialog.dismiss();
                    write(root,"",again,()->load(page,hot,again));
                }
                return true;
            });
        }

        void actions(ReplyPage.Post target,Runnable again,Runnable reload) {
            Account.Login who=Account.currentLogin();
            List<String> rows=new ArrayList<>();
            if(!target.images.isEmpty()) rows.add("查看图片");
            rows.add("查看全文");
            rows.add("回复");
            rows.add(target.liked?"取消点赞":"点赞");
            if(who!=null && who.uid>0 && who.uid==target.uid) {
                rows.add("检查评论可见性");
                rows.add("删除我的评论");
            } else if(target.uid>0) rows.add("举报评论");
            tv.menu(target.author,target.text,rows.toArray(new String[0]),0,i->{
                String choice=rows.get(i);
                if(choice.equals("查看图片")) { again.run(); tv.gallery(target); }
                else if(choice.equals("查看全文")) tv.readPost(target,again);
                else if(choice.equals("回复")) write(target,"",again,reload);
                else if(choice.equals("举报评论")) report(new Report(Report.Kind.COMMENT,target.uid,aid,
                        String.valueOf(target.id),target.author+" · "+target.text),again);
                else if(choice.equals("检查评论可见性")) {
                    long thread=root==null?target.id:root.id;
                    HomeActivity.this.<CommentVisibility.Result>browse(choice,c->java.util.Collections.singletonList(
                            CommentVisibility.check(c.net,who,aid,thread,target.id)),results->{
                        if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); return; }
                        tv.menu("发评反诈",results.get(0).label+"。仅反映本次查询，不能据此判断审核原因。",
                                new String[]{"返回"},0,n->again.run(),again);
                    },again);
                }
                else {
                    ReplyAction.Kind kind=choice.equals("删除我的评论")?ReplyAction.Kind.DELETE:
                            target.liked?ReplyAction.Kind.UNLIKE:ReplyAction.Kind.LIKE;
                    confirm(who,kind,target,"",choice,again,reload);
                }
            },again);
        }

        void mention(EditText field,String query) {
            Runnable back=field::requestFocus;
            SearchKeyboard.Input find=value->{
                String keyword=value.trim();
                if(keyword.isEmpty()) { back.run(); return; }
                browse("@用户",c->SearchResults.load(c,SearchResults.Type.USER,keyword,1).rows,users->{
                    if(!field.isShown()) return;
                    String[] rows=new String[users.size()+1];
                    for(int i=0;i<users.size();i++) rows[i]=users.get(i).caption;
                    rows[users.size()]="重新搜索";
                    tv.menu("@用户","核对昵称和 UID 后选择",rows,0,i->{
                        if(i==users.size()) { mention(field,keyword); return; }
                        SearchResults.Hit hit=users.get(i);
                        String token="@"+hit.title+" ";
                        int a=field.getSelectionStart(),b=field.getSelectionEnd();
                        int from=Math.min(a,b),to=Math.max(a,b);
                        if(!EmotePicker.fits(field.length(),from,to,token.length())) {
                            tv.note("剩余字数不足");
                            back.run();
                            return;
                        }
                        android.text.Editable buffer=field.getText();
                        int end=from+token.length();
                        buffer.replace(from,to,token);
                        buffer.setSpan(new ReplyMention(hit.title,hit.id),from,end-1,
                                android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                        field.requestFocus();
                        field.setSelection(end);
                    },back);
                },back);
            };
            SearchKeyboard keyboard=new SearchKeyboard(HomeActivity.this,tv,prefs,query,workers,find,
                    text->input(text,find,false,back,"@用户 · 输入昵称"),true,false,true,"@用户 · 输入昵称");
            keyboard.setOnCancelListener(d->back.run());
            tv.show(keyboard);
        }

        void write(ReplyPage.Post target,CharSequence draft,Runnable again,Runnable reload) {
            String title=target==null?"发评论":"回复 "+target.author;
            android.widget.EditText field=new android.widget.EditText(HomeActivity.this);
            field.setHint("输入评论内容");
            field.setMinLines(2);
            field.setMaxLines(5);
            field.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(1000)});
            field.setText(draft);
            field.setSelection(draft.length());
            android.widget.LinearLayout box=new android.widget.LinearLayout(HomeActivity.this);
            box.setOrientation(android.widget.LinearLayout.VERTICAL);
            box.addView(field);
            android.widget.Button at=new android.widget.Button(HomeActivity.this);
            at.setText("@用户");
            at.setOnClickListener(v->mention(field,""));
            box.addView(at);
            android.app.AlertDialog editor=new android.app.AlertDialog.Builder(HomeActivity.this).setTitle(title).setView(box)
                    .setNeutralButton("表情",null)
                    .setNegativeButton("取消",(d,i)->again.run())
                    .setPositiveButton("下一步",(d,i)->{
                        CharSequence text=new android.text.SpannedString(field.getText());
                        if(text.toString().trim().isEmpty()) { tv.note("评论不能为空"); write(target,"",again,reload); return; }
                        confirm(Account.currentLogin(),ReplyAction.Kind.ADD,target,text,title,again,reload);
                    }).create();
            editor.setOnCancelListener(d->again.run());
            ReplyMedia previews=new ReplyMedia();
            tv.show(editor,previews::close);
            android.widget.Button emotes=editor.getButton(android.app.AlertDialog.BUTTON_NEUTRAL);
            emotes.setOnClickListener(v->browse("表情",EmotePicker::fetch,
                    packs->EmotePicker.choose(tv,field,packs,0,previews),field::requestFocus));
            boolean[] menuDown={false};
            editor.setOnKeyListener((d,key,event)->{
                if(key!=android.view.KeyEvent.KEYCODE_MENU) return false;
                if(event.getAction()==android.view.KeyEvent.ACTION_DOWN) menuDown[0]=true;
                else if(event.getAction()==android.view.KeyEvent.ACTION_UP) {
                    boolean trigger=menuDown[0] && !event.isCanceled();
                    menuDown[0]=false;
                    if(trigger) emotes.performClick();
                }
                return true;
            });
        }

        void confirm(Account.Login who,ReplyAction.Kind kind,ReplyPage.Post target,CharSequence text,
                     String title,Runnable again,Runnable reload) {
            boolean add=kind==ReplyAction.Kind.ADD;
            Runnable edit=add?()->write(target,text,again,reload):again;
            if(who==null || !who.writable()) {
                tv.menu("需要登录",who==null?"请扫码登录后再进行此操作":"当前登录只可读取。请先退出本机登录，再重新扫码。",
                        new String[]{who==null?"扫码登录":"管理账号","返回"},0,i->{
                    if(i==0) account.open(()->{
                        Account.Login login=Account.currentLogin();
                        if(login!=null && login.writable()) confirm(login,kind,target,text,title,again,reload);
                        else edit.run();
                    }); else edit.run();
                },edit);
                return;
            }
            java.util.Map<String,Long> mentions=ReplyMention.selected(text);
            if(mentions.containsValue(0L)) {
                tv.note("同名用户的 UID 不一致，请保留其中一位");
                edit.run();
                return;
            }
            Tv.MenuDialog confirmation=tv.menu(title,add?text.toString():target.text,new String[]{add?"继续编辑":"取消","确认"+title},0,i->{
                if(i==0) { edit.run(); return; }
                Catalog task=details=new Catalog();
                Runnable stop=()->{ cancelDetail(); tv.note("结果未确认，请刷新核对"); again.run(); };
                loading=tv.menu(title,"正在提交，请勿重复操作",new String[]{"停止等待"},0,n->stop.run(),stop);
                workers.execute(()->{
                    try {
                        long sent=ReplyAction.send(task.net,who,kind,aid,root==null?0:root.id,target,text.toString(),mentions);
                        runOnUiThread(()->{
                            if(destroyed || details!=task) return;
                            cancelDetail();
                            if(add && prefs.option("verifyReply",1)!=0) {
                                long thread=root!=null?root.id:target!=null?target.id:sent;
                                scheduleVisibility(who,aid,thread,sent);
                            } else tv.note("操作成功");
                            reload.run();
                        });
                    } catch(Exception error) {
                        runOnUiThread(()->{
                            if(destroyed || details!=task) return;
                            cancelDetail();
                            String message=error instanceof Transport.Failure?error.getMessage():"提交结果未确认，请刷新后核对";
                            tv.menu(title,message,new String[]{"刷新评论",add?"返回编辑":"返回"},0,n->{
                                if(n==0) reload.run(); else edit.run();
                            },again);
                        });
                    }
                });
            },edit);
            if(add) confirmation.richDescription(text);
        }
    }

    interface Fetch<T> { List<T> run(Catalog catalog) throws Exception; }
    interface Loaded<T> { void show(List<T> items); }

    private <T> void browse(String title, Fetch<T> fetch, Loaded<T> loaded, Runnable back) {
        Catalog task = details = new Catalog();
        Runnable stop = () -> { cancelDetail(); back.run(); };
        loading = tv.menu(title, "正在加载…", new String[]{"返回"}, 0, i -> stop.run(), stop);
        workers.execute(() -> {
            try {
                List<T> rows = fetch.run(task);
                runOnUiThread(() -> {
                    if (destroyed || details != task) return;
                    cancelDetail();
                    if (rows.isEmpty()) tv.menu(title, "暂无内容", new String[]{"返回"}, 0, i -> back.run(), back);
                    else loaded.show(rows);
                });
            } catch (Exception | OutOfMemoryError e) {
                runOnUiThread(() -> {
                    if (destroyed || details != task) return;
                    cancelDetail();
                    prefs.log.record(LocalLog.Area.OTHER,e);
                    tv.menu(title, Transport.explain(e), new String[]{"重试","返回"}, 0, i -> {
                        if (i == 0) browse(title,fetch,loaded,back); else back.run();
                    }, back);
                });
            }
        });
    }

    private void directory(String title, String subtitle, String[] labels, int selected,
                           Tv.Choice choose, Runnable back) {
        new CollectionPage(this,tv,prefs,title,subtitle,labels,0,java.util.Collections.emptyList(),
                selected,choose,back).open();
    }

    private List<VideoGrid.Tile> posters(List<Bangumi.Slot> slots) {
        List<VideoGrid.Tile> tiles = new ArrayList<>();
        for (Bangumi.Slot slot : slots)
            tiles.add(new VideoGrid.Tile(slot.title,slot.subtitle,slot.image,slot.badge));
        return tiles;
    }

    private void liveAreas(int selected) {
        LiveLibrary library=LiveLibrary.load(getSharedPreferences("live",0));
        List<Integer> visible=library.visible();
        List<String> rows=new ArrayList<>();
        for(int area:visible) rows.add(Live.AREAS[area]);
        rows.add("我的子分区");
        rows.add("全部直播子分区");
        rows.add("直播设置");
        rows.add("收藏的直播间");
        rows.add("编辑我的分区");
        int focus=selected<0 ? rows.size()+selected : selected==0 ? 0 : visible.indexOf(selected-1);
        directory("直播分区","选择分区，播放中按菜单键切换画质和线路",rows.toArray(new String[0]),Math.max(0,focus),i->{
            if(i<visible.size()) {
                int area=visible.get(i);
                new LiveRoomPage(Live.AREAS[area],Live.IDS[area],0,()->liveAreas(area+1)).load(1);
            }
            else if(i==visible.size()) new AreaBrowser(()->liveAreas(-5)).pinned(0);
            else if(i==visible.size()+1) new AreaBrowser(()->liveAreas(-4)).open(false);
            else if(i==visible.size()+2) liveSettings(0);
            else if(i==visible.size()+3) liveSaved(0);
            else editAreas(library,0);
        }, this::leavePanel);
    }

    private void liveSettings(int focus) { liveSettings(focus,()->liveAreas(-3)); }

    private void liveSettings(int focus,Runnable parent) {
        android.content.SharedPreferences db=getSharedPreferences("live",0);
        int raw=db.getInt("quality",0);
        int quality=raw>=0 && raw<Live.QUALITY.length?raw:0;
        int wait=LiveRouting.index(db.getInt("waitIndex",1));
        String preferred=db.getString("preferred","");
        Account.Login owner=Account.currentLogin();
        boolean autoMedal=LiveMedal.enabled(owner,db.getLong(LiveMedal.OWNER,0));
        tv.menu("直播设置","在直播间按菜单键可从当前可用线路中选择首选 CDN",new String[]{
            "默认画质    "+Live.LABELS[quality],"缓冲超时    "+LiveRouting.LABELS[wait],
            "首选直播 CDN    "+(preferred.isEmpty()?"自动":preferred),
            "自动佩戴粉丝牌    "+(autoMedal?"开":"关")},focus,i->{
            Runnable back=()->liveSettings(i,parent);
            if(i==3) {
                if(autoMedal) {
                    db.edit().remove(LiveMedal.OWNER).apply();
                    back.run();
                } else if(owner==null || owner.uid<=0 || !owner.writable()) {
                    tv.menu("自动佩戴粉丝牌","请先扫码登录，登录已失效时请退出后重新登录",
                            new String[]{owner==null?"扫码登录":"管理账号","返回"},0,k->{
                        if(k==0) account.open(back); else back.run();
                    },back);
                } else tv.menu("自动佩戴粉丝牌","账号 UID "+owner.uid+
                        " 进入直播间后将切换到已拥有的主播粉丝牌。离开后不会自动恢复，退出登录将关闭此功能。",
                        new String[]{"取消","确认开启"},0,k->{
                    if(k==1 && owner==Account.currentLogin()) db.edit().putLong(LiveMedal.OWNER,owner.uid).apply();
                    back.run();
                },back);
                return;
            }
            if(i==2) {
                tv.menu("首选直播 CDN","自动模式使用直播间返回的线路顺序",new String[]{"返回","恢复自动"},0,k->{
                    if(k==1) db.edit().remove("preferred").apply();
                    back.run();
                },back);
            } else tv.menu(i==0?"默认画质":"缓冲超时",i==0?"实际画质取决于直播间和设备支持":"连接或持续缓冲超时后切换线路",
                    i==0?Live.LABELS:LiveRouting.LABELS,i==0?quality:wait,k->{
                        db.edit().putInt(i==0?"quality":"waitIndex",k).apply();
                        back.run();
                    },back);
        },parent);
    }

    private void editAreas(LiveLibrary library,int focus) { editAreas(library,focus,()->liveAreas(-1)); }

    private void editAreas(LiveLibrary library,int focus,Runnable parent) {
        String[] rows=new String[library.order.size()+1];
        for(int i=0;i<library.order.size();i++) {
            int area=library.order.get(i);
            rows[i]=(library.hidden.contains(area) ? "已隐藏    " : "显示    ")+Live.AREAS[area];
        }
        rows[rows.length-1]="恢复默认分区";
        tv.menu("编辑我的分区","选择分区调整位置或显示状态，返回自动保存",rows,focus,n->{
            if(n==library.order.size()) {
                tv.menu("恢复默认分区？","保留本机收藏的直播间",new String[]{"取消","恢复"},0,k->{
                    if(k==1) {
                        library.order.clear();
                        library.hidden.clear();
                        for(int i=0;i<Live.IDS.length;i++) library.order.add(i);
                        library.save(getSharedPreferences("live",0));
                    }
                    editAreas(library,k==1 ? 0 : n,parent);
                },()->editAreas(library,n,parent));
                return;
            }
            int area=library.order.get(n);
            tv.menu(Live.AREAS[area],"至少保留一个可见分区",new String[]{
                    library.hidden.contains(area) ? "显示" : "隐藏","上移","下移","置顶"},0,k->{
                if(k==0) {
                    if(!library.toggleArea(area)) tv.note("至少保留一个可见分区");
                } else library.move(area,k==1 ? n-1 : k==2 ? n+1 : 0);
                library.save(getSharedPreferences("live",0));
                editAreas(library,library.order.indexOf(area),parent);
            },()->editAreas(library,n,parent));
        },parent);
    }

    private void liveSaved(int focus) {
        android.content.SharedPreferences db=getSharedPreferences("live",0);
        LiveLibrary library=LiveLibrary.load(db);
        if(library.rooms.isEmpty()) {
            tv.menu("收藏的直播间","在直播播放页按菜单键，选择「收藏直播间到本机」。",
                    new String[]{"返回"},0,i->liveAreas(-2),()->liveAreas(-2));
            return;
        }
        List<String> titles=new ArrayList<>();
        for(Live room:library.rooms) titles.add(room.title);
        tv.menu("收藏的直播间","仅保存在本机，标题为收藏时的内容",titles.toArray(new String[0]),
                Math.min(focus,titles.size()-1),i->{
            Live room=library.rooms.get(i);
            Runnable back=()->liveSaved(i);
            tv.menu("直播间 "+room.id,room.title,new String[]{"进入直播间","取消本机收藏"},0,n->{
                if(n==0) {
                    resumeAfterPlayback=back;
                    startActivity(new Intent(this,LiveActivity.class).putExtra("room",room.id).putExtra("title",room.title));
                } else {
                    library.toggle(room);
                    library.save(db);
                    back.run();
                }
            },back);
        },()->liveAreas(-2));
    }

    private final class AreaBrowser {
        final android.content.SharedPreferences db=getSharedPreferences("live",0);
        final long owner=Account.localOwner();
        final Runnable back;
        List<LiveAreas> saved;
        AreaBrowser(Runnable back) {
            this.back=back;
            if(owner>=0) saved=LiveAreas.decode(db.getString(LiveAreas.ownerKey(owner),"[]"));
        }

        boolean current() {
            if(owner>=0 && owner==Account.localOwner()) return true;
            tv.note("请等待账号恢复后重新进入");
            back.run();
            return false;
        }

        void open(boolean refresh) {
            if(!current()) return;
            List<LiveAreas> cached=LiveAreas.decode(db.getString("areaDirectory","[]"));
            if(!refresh && !cached.isEmpty()) { categories(cached,0); return; }
            browse("直播子分区",LiveAreas::fetch,areas->{
                db.edit().putString("areaDirectory",LiveAreas.encode(areas)).apply();
                categories(areas,0);
            },cached.isEmpty()?back:()->categories(cached,0));
        }

        void categories(List<LiveAreas> all,int focus) {
            if(!current()) return;
            java.util.Map<Integer,String> groups=new java.util.LinkedHashMap<>();
            for(LiveAreas a:all) groups.put(a.parent,a.group);
            List<Integer> ids=new ArrayList<>(groups.keySet());
            List<String> names=new ArrayList<>(groups.values());
            names.add("刷新分区目录");
            tv.menu("全部直播子分区","共 "+all.size()+" 个子分区",names.toArray(new String[0]),focus,i->{
                if(i==ids.size()) { open(true); return; }
                List<LiveAreas> entries=new ArrayList<>();
                for(LiveAreas a:all) if(a.parent==ids.get(i)) entries.add(a);
                children(entries,0,()->categories(all,i));
            },back);
        }

        int index(LiveAreas entry) {
            for(int i=0;i<saved.size();i++) if(entry.key().equals(saved.get(i).key())) return i;
            return -1;
        }

        void children(List<LiveAreas> entries,int selected,Runnable parent) {
            if(!current()) return;
            String[] labels=new String[entries.size()];
            for(int i=0;i<labels.length;i++) {
                LiveAreas area=entries.get(i);
                labels[i]=(index(area)>=0?"★  ":"")+area.name;
            }
            tv.menu(entries.get(0).group,"选择子分区查看直播间或收藏",labels,selected,i->
                    choose(entries.get(i),false,()->children(entries,i,parent)),parent);
        }

        void pinned(int focus) {
            if(!current()) return;
            List<String> labels=new ArrayList<>();
            for(LiveAreas area:saved) labels.add(area.group+" · "+area.name);
            labels.add("添加子分区");
            tv.menu("我的子分区","可调整顺序，按当前账号保存在本机",labels.toArray(new String[0]),focus,i->{
                if(i==saved.size()) new AreaBrowser(()->new AreaBrowser(back).pinned(0)).open(false);
                else choose(saved.get(i),true,()->pinned(i));
            },back);
        }

        void choose(LiveAreas area,boolean reorder,Runnable parent) {
            if(!current()) return;
            int at=index(area);
            List<String> options=new ArrayList<>();
            options.add("查看直播间");
            options.add(at<0?"加入我的子分区":"移出我的子分区");
            if(reorder && at>0) options.add("上移");
            if(reorder && at+1<saved.size()) options.add("下移");
            tv.menu(area.name,area.group,options.toArray(new String[0]),0,i->{
                if(!current()) return;
                if(i==0) { new LiveRoomPage(area.name,area.parent,area.id,parent).load(1); return; }
                int focus=at;
                if(i==1) {
                    if(at<0) saved.add(area);
                    else saved.remove(at);
                } else {
                    focus=at+(options.get(i).equals("上移")?-1:1);
                    java.util.Collections.swap(saved,at,focus);
                }
                db.edit().putString(LiveAreas.ownerKey(owner),LiveAreas.encode(saved)).apply();
                if(reorder) pinned(focus); else parent.run();
            },parent);
        }
    }

    private final class LiveRoomPage {
        final String title;
        final int area,child;
        final Runnable back;
        LiveRoomPage(String name,int area,int child,Runnable back) {
            title="直播 · "+name;
            this.area=area; this.child=child; this.back=back;
        }
        void load(int page) { load(page,back); }

        void load(int page,Runnable cancel) {
            HomeActivity.this.<Live>browse(title,c->Live.rooms(c,area,child,page),
                    list->show(page,list,0),cancel);
        }
        void show(int page,List<Live> list,int selected) {
            List<String> labels=new ArrayList<>();
            List<VideoGrid.Tile> tiles = new ArrayList<>();
            for(Live r:list) {
                labels.add(r.title);
                tiles.add(new VideoGrid.Tile(r.topic,r.host,r.cover,"直播中"));
            }
            int prev=page>1?labels.size():-1;
            if(prev>=0) labels.add("上一页");
            labels.add("下一页");
            labels.add("刷新");
            new CollectionPage(HomeActivity.this,tv,prefs,title,"第 "+page+" 页    ·    菜单键刷新",
                    labels.toArray(new String[0]),0,tiles,selected,i->{
                if(i>=list.size()) {
                    load(page+(i==labels.size()-1?0:i==prev?-1:1),()->show(page,list,i));
                    return;
                }
                Live r=list.get(i);
                resumeAfterPlayback=()->show(page,list,i);
                startActivity(new Intent(HomeActivity.this,LiveActivity.class).putExtra("room",r.id).putExtra("title",r.title));
            },back).open();
        }
    }

    private void pgc(int selected) {
        directory("番剧与影视","查看最近七天排期，或按类别筛选作品。",
                new String[]{"追番时间表    番剧","追番时间表    国创","影视索引","我的追番","我的追剧"},selected,i->{
                    if(i>=3) { seriesLibrary(i-2,0,1,()->pgc(i)); return; }
                    if(i==2) { cinemaTypes(0); return; }
                    browse("追番时间表",c->Bangumi.timeline(c,i==0?1:4),
                        days->{
                            int today=0;
                            for(int n=0;n<days.size();n++) if(days.get(n).today) today=n;
                            pgcDays(days,today,i);
                        },()->pgc(i));
                },this::leavePanel);
    }

    private void cinemaTypes(int selected) {
        directory("影视索引","选择类别",CinemaIndex.TYPES,selected,i->{
            CinemaIndex index=new CinemaIndex(i);
            cinemaLoad(index,1,()->cinemaTypes(i));
        },()->pgc(2));
    }

    private void cinemaLoad(CinemaIndex index,int page,Runnable cancel) {
        browse("影视索引",c->java.util.Collections.singletonList(new CinemaIndex.Results(
                Bangumi.request(c,index.path(page)).getJSONObject("data"))),
                rows->cinemaResults(index,rows.get(0),page,0),cancel);
    }

    private void cinemaResults(CinemaIndex index,CinemaIndex.Results results,int page,int selected) {
        List<String> labels=new ArrayList<>();
        labels.add("索引筛选与排序");
        for(Bangumi.Slot s:results.titles) labels.add(s.caption);
        if(results.more) labels.add("下一页");
        if(page>1) labels.add("上一页");
        labels.add("刷新");
        String subtitle=index.summary()+(results.titles.isEmpty()?"    暂无匹配作品":"");
        new CollectionPage(this,tv,prefs,CinemaIndex.TYPES[index.type]+" · 第 "+page+" 页",subtitle,
                labels.toArray(new String[0]),1,posters(results.titles),selected,i->{
            Runnable again=()->cinemaResults(index,results,page,i);
            if(i==0) {
                CinemaIndex draft=new CinemaIndex(index.type);
                draft.selected.putAll(index.selected);
                browse("索引筛选",c->CinemaIndex.filters(Bangumi.request(c,"season/index/condition?season_type="+
                        CinemaIndex.IDS[index.type]+"&type=0").getJSONObject("data")),
                        groups->cinemaFilters(draft,groups,0,again),again);
            } else if(i<=results.titles.size()) {
                Bangumi.Slot slot=results.titles.get(i-1);
                browse("剧集详情",c->java.util.Collections.singletonList(Bangumi.season(c,slot.season)),
                        rows->pgcSeason(rows.get(0),rows.get(0).episodes.isEmpty()?0:1,again,0),again);
            } else if(i==labels.size()-1) cinemaLoad(index,page,again);
            else if(results.more && i==results.titles.size()+1) cinemaLoad(index,page+1,again);
            else cinemaLoad(index,page-1,again);
        },()->cinemaTypes(index.type)).open();
    }

    private void cinemaFilters(CinemaIndex draft,List<CinemaIndex.Group> groups,int selected,Runnable cancel) {
        List<String> rows=new ArrayList<>();
        rows.add("查看结果");
        rows.add("重置");
        for(CinemaIndex.Group group:groups)
            rows.add(group.name+"    "+group.choices.get(draft.active(group)).label);
        tv.menu("索引筛选",draft.summary(),rows.toArray(new String[0]),selected,i->{
            Runnable again=()->cinemaFilters(draft,groups,i,cancel);
            if(i==0) { cinemaLoad(draft,1,again); return; }
            if(i==1) { draft.selected.clear(); again.run(); return; }
            CinemaIndex.Group group=groups.get(i-2);
            String[] options=new String[group.choices.size()];
            for(int j=0;j<options.length;j++) options[j]=group.choices.get(j).label;
            tv.menu(group.name,"选择后可继续设置其他条件",options,draft.active(group),n->{
                draft.choose(group,n);
                again.run();
            },again);
        },cancel);
    }

    private void pgcDays(List<Bangumi.Day> days,int selected,int type) {
        String[] labels=new String[days.size()];
        for(int n=0;n<days.size();n++) labels[n]=days.get(n).name+"    "+days.get(n).slots.size()+" 部";
        directory(type==0?"番剧":"国创","追番时间表",labels,selected,i->{
            Bangumi.Day day=days.get(i);
            if(day.slots.isEmpty()) { tv.note("当天暂无更新"); pgcDays(days,i,type); }
            else pgcSlots(day.name,day.slots,0,()->pgcDays(days,i,type),0);
        },()->pgc(type));
    }

    private Runnable resumeAfterPlayback;

    private void pgcSlots(String title,List<Bangumi.Slot> slots,int selected,Runnable back,int depth) {
        if (slots.isEmpty()) { tv.note("暂无作品"); back.run(); return; }
        String[] labels=new String[slots.size()];
        for(int n=0;n<slots.size();n++) labels[n]=slots.get(n).caption;
        new CollectionPage(this,tv,prefs,title,"选择作品查看剧集",labels,0,posters(slots),selected,i->{
            Runnable again=()->pgcSlots(title,slots,i,back,depth);
            Bangumi.Slot slot=slots.get(i);
            browse("剧集详情",c->java.util.Collections.singletonList(Bangumi.season(c,slot.season)),rows->{
                Bangumi season=rows.get(0);
                int active=0;
                for(int j=0;j<season.episodes.size();j++) if(season.episodes.get(j).episodeId==slot.episode) active=j;
                pgcSeason(season,season.episodes.isEmpty()?0:active+1,again,depth);
            },again);
        },back).open();
    }

    private int seriesRevision;

    private void seriesLibrary(int type,int filter,int page,Runnable back) {
        seriesLibrary(type,filter,page,back,0);
    }

    private void seriesLibrary(int type,int filter,int page,Runnable back,int focus) {
        Account.Login who=Account.currentLogin();
        String title=type==1?"我的追番":"我的追剧";
        if(who==null) {
            tv.menu(title,"登录后查看",new String[]{"扫码登录","返回"},0,i->{
                if(i==0) account.open(()->{
                    if(Account.loggedIn()) seriesLibrary(type,filter,page,back); else back.run();
                }); else back.run();
            },back);
            return;
        }
        this.<SeriesStatus.Page>browse(title,c->java.util.Collections.singletonList(
                SeriesStatus.library(c,who,type,filter,page)),rows->
                seriesRows(who,title,type,filter,page,rows.get(0),Math.min(focus,rows.get(0).slots.size()),back),back);
    }

    private void seriesRows(Account.Login who,String title,int type,int filter,int page,
                            SeriesStatus.Page data,int selected,Runnable back) {
        if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); back.run(); return; }
        int revision=seriesRevision;
        String[] filters={"全部","想看","在看","看过"};
        List<String> labels=new ArrayList<>();
        labels.add("筛选    "+filters[filter]);
        for(Bangumi.Slot slot:data.slots) labels.add(slot.caption);
        int next=data.more?labels.size():-1;
        if(data.more) labels.add("下一页");
        int prev=page>1?labels.size():-1;
        if(page>1) labels.add("上一页");
        labels.add("刷新");
        tv.menu(title+" · 第 "+page+" 页",data.slots.isEmpty()?"本页暂无作品":"选择作品查看剧集或修改状态",
                labels.toArray(new String[0]),selected,i->{
            Runnable again=()->{
                if(revision!=seriesRevision) seriesLibrary(type,filter,page,back,i);
                else seriesRows(who,title,type,filter,page,data,i,back);
            };
            if(i==0) tv.menu(title,"观看状态",filters,filter,k->seriesLibrary(type,k,1,back),again);
            else if(i==next || i==prev || i==labels.size()-1)
                seriesLibrary(type,filter,i==next?page+1:i==prev?page-1:page,back);
            else {
                Bangumi.Slot slot=data.slots.get(i-1);
                this.<Bangumi>browse("剧集详情",c->java.util.Collections.singletonList(Bangumi.season(c,slot.season)),
                        rows->pgcSeason(rows.get(0),0,again,0),again);
            }
        },back);
    }

    private void seriesStatus(Bangumi season,Runnable back) {
        String label=season.followLabel;
        Account.Login who=Account.currentLogin();
        Runnable refresh=()->seriesStatus(season,back);
        if(who==null) {
            tv.menu(label,season.title,new String[]{"扫码登录","返回"},0,i->{
                if(i==0) account.open(()->{ if(Account.loggedIn()) refresh.run(); else back.run(); });
                else back.run();
            },back);
            return;
        }
        this.<SeriesStatus>browse(label+"状态",c->java.util.Collections.singletonList(
                SeriesStatus.read(c,who,season.id)),rows->{
            SeriesStatus state=rows.get(0);
            String[] options=state.followed?new String[]{"想看","在看","看过","取消"+label,"刷新状态"}:
                    new String[]{label,"刷新状态"};
            if(state.status>0) options[state.status-1]+="    ·    当前";
            tv.menu(season.title,(state.followed?"已":"未")+label,options,Math.max(0,state.status-1),i->{
                if(i==options.length-1) { refresh.run(); return; }
                int action=state.followed?i+1:0;
                if(action>0 && action==state.status) { back.run(); return; }
                String verb=action>0 && action<4?"标为「"+SeriesStatus.LABELS[action]+"」":options[i];
                tv.menu(verb,season.title,new String[]{"返回","确认"+verb},0,k->{
                    if(k==0) { back.run(); return; }
                    seriesRevision++;
                    Catalog task=details=new Catalog();
                    Runnable stop=()->{ cancelDetail(); tv.note("结果未知，请刷新状态核对"); back.run(); };
                    loading=tv.menu(verb,"正在提交",new String[]{"停止等待"},0,n->stop.run(),stop);
                    workers.execute(()->{
                        String message;
                        try {
                            CloudFavorites.submit(task.net,who,state.change(who,season.id,action),label);
                            message=verb+"成功";
                        } catch(Exception e) {
                            message=e instanceof Transport.Failure?e.getMessage():"结果未知，请核对状态";
                        }
                        String result=message;
                        runOnUiThread(()->{
                            if(destroyed || details!=task) return;
                            cancelDetail();
                            if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); back.run(); return; }
                            tv.note(result);
                            refresh.run();
                        });
                    });
                },back);
            },back);
        },back);
    }

    private final class ReviewScreen {
        final Bangumi season;
        final Runnable exit;
        boolean longer,latest;
        ReviewScreen(Bangumi season,Runnable exit) { this.season=season; this.exit=exit; }

        void load(String cursor,Runnable parent) {
            Runnable back=parent==null?exit:parent;
            HomeActivity.this.<Reviews>browse("评分点评",c->java.util.Collections.singletonList(
                    Reviews.load(c,season.mediaId,longer,latest,cursor)),rows->show(rows.get(0),cursor,0,back),back);
        }

        Runnable previous(String cursor,Runnable back) { return ()->load(cursor,back); }

        void show(Reviews data,String cursor,int focus,Runnable back) {
            List<String> labels=new ArrayList<>();
            labels.add(longer?"切换到短评":"切换到长评");
            labels.add(latest?"切换到默认排序":"切换到最新排序");
            labels.add("写短评");
            for(Reviews.Item item:data.items) labels.add(item.info+"    "+item.title);
            if(!data.next.isEmpty()) labels.add("下一页");
            Tv.MenuDialog panel=tv.menu((longer?"长评":"短评")+" · "+season.title,
                    (latest?"最新":"默认排序")+(data.total>=0?"    共 "+data.total+" 条":"")+
                    (data.items.isEmpty()?"    暂无点评":"    确定阅读    长按管理"),labels.toArray(new String[0]),focus,i->{
                Runnable here=()->show(data,cursor,i,back);
                if(i==0) { longer=!longer; load("",null); }
                else if(i==1) { latest=!latest; load("",null); }
                else if(i==2) edit(null,here);
                else if(i-3>=data.items.size()) load(data.next,previous(cursor,back));
                else {
                    Reviews.Item item=data.items.get(i-3);
                    if(longer && item.article>0) HomeActivity.this.<ReplyPage.Post>browse("长评",c->
                        java.util.Collections.singletonList(Article.read(c,new SearchResults.Hit(item.article,item.title,item.title,""))),
                        rows->tv.readPost(rows.get(0),here),here);
                    else tv.reader(item.info,item.body.isEmpty()?item.title:item.body,null,null,here);
                }
            },back);
            panel.list.setOnItemLongClickListener((p,v,i,id)->{
                if(i<3 || i-3>=data.items.size()) return false;
                Reviews.Item item=data.items.get(i-3);
                List<String> actions=new ArrayList<>();
                Account.Login owner=Account.currentLogin();
                if(item.uid>0) actions.add("查看主页");
                if(!longer && item.id>0) {
                    if(owner!=null && owner.uid==item.uid) {
                        actions.add("编辑短评"); actions.add("删除短评");
                    } else {
                        if(owner!=null && item.uid>0) {
                            actions.add(Reviews.Action.LIKE.label(item)); actions.add(Reviews.Action.DISLIKE.label(item));
                        }
                        actions.add("举报短评");
                    }
                }
                if(actions.isEmpty()) return true;
                panel.dismiss();
                Runnable here=()->show(data,cursor,i,back);
                tv.menu(item.info,item.title,actions.toArray(new String[0]),0,k->{
                    String label=actions.get(k);
                    if(label.equals("查看主页")) authorMenu(new Catalog.Creator(item.uid,item.author),here);
                    else if(label.equals("举报短评")) appealQr("https://www.bilibili.com/appeal/?reviewId="+item.id+
                            "&type=shortComment&mediaId="+season.mediaId,"举报短评",here);
                    else if(owner!=Account.currentLogin()) { tv.note("账号已变化"); here.run(); }
                    else if(label.equals("编辑短评")) edit(item,here);
                    else confirm(owner,item,label.equals("删除短评")?Reviews.Action.DELETE:
                            label.endsWith("点赞")?Reviews.Action.LIKE:Reviews.Action.DISLIKE,0,"",here);
                },here);
                return true;
            });
        }

        void edit(Reviews.Item item,Runnable back) {
            Account.Login owner=Account.currentLogin();
            if(owner==null || !owner.writable()) { tv.note("请先扫码登录"); account.open(back); return; }
            tv.menu("评分",season.title,new String[]{"1 星","2 星","3 星","4 星","5 星"},
                    item==null?0:Math.max(0,item.stars-1),n->{
                EditText field=new EditText(HomeActivity.this);
                field.setSingleLine();
                field.setHint("短评，最多 100 字");
                if(item!=null) field.setText(item.body);
                AlertDialog editor=new AlertDialog.Builder(HomeActivity.this).setTitle(item==null?"写短评":"编辑短评")
                        .setView(field).setNegativeButton("取消",(d,i)->back.run()).setPositiveButton("下一步",null).create();
                editor.setOnCancelListener(d->back.run());
                tv.show(editor);
                editor.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v->{
                    try {
                        String value=Reviews.validate(field.getText().toString());
                        editor.dismiss();
                        confirm(owner,item,item==null?Reviews.Action.POST:Reviews.Action.EDIT,n+1,value,back);
                    } catch(java.io.IOException invalid) { tv.note(invalid.getMessage()); field.requestFocus(); }
                });
                field.requestFocus();
            },back);
        }

        void confirm(Account.Login owner,Reviews.Item item,Reviews.Action action,int stars,String text,Runnable back) {
            String label=action.label(item);
            String message=season.title+"    "+(stars>0?stars+" 星    "+text:
                    (action==Reviews.Action.DELETE?"同时删除该剧评分    ":"")+item.title);
            tv.menu(label,message,new String[]{"取消","确认"+label},0,k->{
                if(k==0 || owner!=Account.currentLogin()) { back.run(); return; }
                Catalog task=details=new Catalog();
                Runnable stop=()->{ cancelDetail(); tv.note("请刷新核对操作结果"); back.run(); };
                loading=tv.menu(label,"正在提交…",new String[]{"返回"},0,j->stop.run(),stop);
                workers.execute(()->{
                    String error=null;
                    try { Reviews.submit(task,owner,Reviews.build(owner,season.mediaId,item,action,stars,text)); }
                    catch(Exception e) { error=e instanceof Transport.Failure?e.getMessage():"结果未知，请刷新核对"; }
                    String result=error;
                    runOnUiThread(()->{
                        if(destroyed || details!=task) return;
                        cancelDetail();
                        if(owner!=Account.currentLogin()) { exit.run(); return; }
                        if(result!=null) { tv.note(result); back.run(); return; }
                        tv.note(label+"已提交");
                        if(action==Reviews.Action.POST) { longer=false; latest=true; }
                        load("",null);
                    });
                });
            },back);
        }
    }

    private void pgcSeason(Bangumi season,int selected,Runnable back,int depth) {
        List<String> labels=new ArrayList<>();
        labels.add(season.followLabel+"状态");
        boolean reviews=season.mediaId>0;
        if(reviews) labels.add("评分点评");
        for(Video v:season.episodes) labels.add(v.label());
        if(!season.related.isEmpty()) labels.add("关联系列");
        labels.add("返回");
        tv.menu(season.title,(season.episodes.isEmpty()?"暂无可用剧集    ":"")+season.description,
                labels.toArray(new String[0]),reviews && selected!=0?(selected<0?1:selected+1):selected,pos->{
            if(pos==labels.size()-1) { back.run(); return; }
            if(reviews && pos==1) {
                new ReviewScreen(season,()->pgcSeason(season,-1,back,depth)).load("",null);
                return;
            }
            int i=reviews && pos>1?pos-1:pos;
            Runnable again=()->pgcSeason(season,i,back,depth);
            if(i==0) { seriesStatus(season,again); return; }
            if(i==season.episodes.size()+1) {
                pgcSlots("关联系列",season.related,0,depth>=3?back:again,depth+1);
                return;
            }
            Video v=season.episodes.get(i-1);
            tv.menu(v.title,v.label()+" · 部分剧集需要登录或会员权限。",
                    new String[]{"播放","视频详情","番剧三连"},0,n->{
                if(n==0) { resumeAfterPlayback=again; play(v); }
                else if(n==2) episodeAction(v,again);
                else {
                    detailParents.clear();
                    detailParents.addLast(again);
                    openChild(v,false);
                }
            },again);
        },back);
    }

    private void authorMenu(Catalog.Creator info, Runnable back) {
        authorMenu(info,back,0);
    }

    private void authorMenu(Catalog.Creator info,Runnable back,int selected) {
        tv.menu(info.author, "UID " + info.mid + "    投稿受限时可选择搜索，结果可能不全。",
                new String[]{"最新投稿", "最多播放", "搜索该 UP 主的视频","合集与视频列表","动态","图文","关注状态","举报用户","发送文字私信"}, selected, i -> {
            Runnable parent = () -> authorMenu(info, back,i);
            if(i==8) {
                Account.Login login=Account.currentLogin();
                if(login==null || !login.writable()) {
                    tv.note("请先扫码登录可发送私信的账号");
                    account.open(parent);
                    return;
                }
                InboxPanel composer=new InboxPanel(this,tv,workers,login);
                if(inbox!=null) inbox.close();
                inbox=composer;
                Runnable exit=()->{ composer.close(); if(inbox==composer) inbox=null; parent.run(); };
                composer.compose(info.mid,"",exit,exit);
            }
            else if(i==7) report(new Report(Report.Kind.MEMBER,info.mid,0,"",info.author+" · UID "+info.mid),parent);
            else if(i==6) follow(info,parent);
            else if(i==4 || i==5) new FeedScreen(info,i==5,parent).load(0,parent);
            else if(i==3) albums(info,1,parent);
            else if (i == 2) authorSearch(info,1,parent);
            else uploads(info,1,i == 0 ? "pubdate" : "click",parent);
        }, back);
    }

    private void videoAppeal(long aid,Runnable back) {
        appealQr(Report.appeal(aid),"av"+aid,back);
    }

    private void appealQr(String link,String label,Runnable back) {
        try {
            int size=Math.min(600,Math.min(getResources().getDisplayMetrics().widthPixels,
                    getResources().getDisplayMetrics().heightPixels)/2);
            com.google.zxing.common.BitMatrix bits=new com.google.zxing.qrcode.QRCodeWriter().encode(
                    link,com.google.zxing.BarcodeFormat.QR_CODE,size,size);
            android.graphics.Bitmap bitmap=android.graphics.Bitmap.createBitmap(size,size,android.graphics.Bitmap.Config.RGB_565);
            int[] row=new int[size];
            for(int y=0;y<size;y++) {
                for(int x=0;x<size;x++) row[x]=bits.get(x,y)?0xff000000:0xffffffff;
                bitmap.setPixels(row,0,size,0,y,size,1);
            }
            android.widget.ImageView image=new android.widget.ImageView(this);
            image.setImageBitmap(bitmap);
            image.setAdjustViewBounds(true);
            image.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
            AlertDialog box=new AlertDialog.Builder(this).setTitle("扫码前往哔哩哔哩官方举报页 · "+label)
                    .setView(image).setNegativeButton("返回",(d,i)->back.run()).create();
            box.setOnCancelListener(d->back.run());
            tv.show(box);
        } catch(Exception | OutOfMemoryError error) { tv.note("二维码生成失败"); back.run(); }
    }

    private void report(Report target,Runnable back) {
        Account.Login who=Account.currentLogin();
        if(who==null || !who.writable() || who.uid<=0) {
            tv.menu(target.title,who==null?"请先扫码登录":"请退出账号后重新扫码",new String[]{
                    who==null?"扫码登录":"管理账号","返回"},0,i->{
                if(i==0) account.open(()->{
                    if(Account.currentLogin()!=who && Account.loggedIn()) report(target,back);
                    else back.run();
                }); else back.run();
            },back);
            return;
        }
        if(who.uid==target.uid) { tv.note("无法举报自己的内容"); back.run(); return; }
        if(target.kind==Report.Kind.MEMBER) tv.menu(target.title,target.subject,Report.FIELDS,0,
                i->reportReasons(target,who,i,back),back);
        else reportReasons(target,who,-1,back);
    }

    private void reportReasons(Report target,Account.Login who,int field,Runnable back) {
        tv.menu(target.title,(field>=0?Report.FIELDS[field]+" · ":"")+target.subject,target.reasons(),0,i->{
            Runnable again=()->reportReasons(target,who,field,back);
            if(!target.reasons()[i].endsWith("*")) { confirmReport(target,who,field,i,"",back,again); return; }
            EditText input=new EditText(this);
            input.setHint("请补充举报说明，最多 200 字");
            input.setFilters(new InputFilter[]{new InputFilter.LengthFilter(200)});
            AlertDialog box=new AlertDialog.Builder(this).setTitle("举报说明").setView(input)
                    .setNegativeButton("取消",(d,n)->again.run()).setPositiveButton("下一步",(d,n)->{
                        String note=input.getText().toString().trim();
                        if(note.isEmpty()) { tv.note("请补充举报说明"); again.run(); }
                        else confirmReport(target,who,field,i,note,back,again);
                    }).create();
            box.setOnCancelListener(d->again.run());
            tv.show(box);
        },back);
    }

    private void confirmReport(Report target,Account.Login who,int field,int reason,String note,Runnable back,Runnable again) {
        String summary=(field>=0?Report.FIELDS[field]+" · ":"")+target.reasons()[reason]+
                (note.isEmpty()?"":" · "+note)+"\n"+target.subject;
        tv.menu(target.title,summary,new String[]{"取消","确认举报"},0,i->{
            if(i==0) { back.run(); return; }
            if(who!=Account.currentLogin()) { tv.note("账号已变化，未提交"); back.run(); return; }
            Catalog task=details=new Catalog();
            Runnable stop=()->{ cancelDetail(); tv.note("结果未知，请勿重复提交"); back.run(); };
            loading=tv.menu(target.title,"正在提交",new String[]{"停止等待"},0,k->stop.run(),stop);
            workers.execute(()->{
                String message;
                try {
                    message=target.send(task.net,who,field,reason,note)?"举报已提交":"未确认举报成功";
                } catch(Exception e) { message="结果未知，请勿重复提交"; }
                String result=message;
                runOnUiThread(()->{
                    if(destroyed || details!=task) return;
                    cancelDetail();
                    tv.note(result);
                    back.run();
                });
            });
        },again);
    }

    private void episodeAction(Video v,Runnable back) {
        Account.Login who=Account.currentLogin();
        Runnable refresh=()->episodeAction(v,back);
        if(who==null || !who.writable() || who.uid<=0) {
            tv.menu("番剧三连",who==null?"登录后查看本集互动状态":"请退出账号后重新扫码",
                    new String[]{who==null?"扫码登录":"管理账号","返回"},0,i->{
                if(i==0) account.open(()->{
                    if(Account.currentLogin()!=who && Account.loggedIn()) refresh.run();
                    else back.run();
                }); else back.run();
            },back);
            return;
        }
        this.<EpisodeAction>browse("番剧三连",c->java.util.Collections.singletonList(
                new EpisodeAction(EpisodeAction.call(c.net,who,v,false))),items->{
            if(who!=Account.currentLogin()) { back.run(); return; }
            EpisodeAction state=items.get(0);
            String subject=v.title+" · "+v.label();
            tv.menu("番剧三连",subject+"\n"+state.caption(),state.complete()?
                    new String[]{"已三连 · 返回","刷新状态"}:new String[]{"一键三连","刷新状态"},0,i->{
                if(i==1) { refresh.run(); return; }
                if(state.complete()) { back.run(); return; }
                tv.menu("确认番剧三连？",subject+"\n将点赞、投币并收藏本集，投币后不可撤销。",
                        new String[]{"取消","确认三连"},0,n->{
                    if(n==0 || who!=Account.currentLogin()) { back.run(); return; }
                    Catalog task=details=new Catalog();
                    Runnable stop=()->{ cancelDetail(); tv.note("结果未知，请先核对本集状态"); back.run(); };
                    loading=tv.menu("番剧三连","正在提交，请勿重复操作",new String[]{"停止等待"},0,k->stop.run(),stop);
                    workers.execute(()->{
                        String message;
                        boolean complete=false;
                        try {
                            complete=EpisodeAction.confirmed(EpisodeAction.call(task.net,who,v,true));
                            message=complete?"本集已三连":"未确认全部操作，请核对本集状态";
                        } catch(Exception e) {
                            message=e instanceof Transport.Failure?e.getMessage():"结果未知，请先核对状态，避免重复投币";
                        }
                        String result=message;
                        boolean celebrate=complete;
                        runOnUiThread(()->{
                            if(destroyed || details!=task) return;
                            cancelDetail();
                            if(who!=Account.currentLogin()) { back.run(); return; }
                            tv.interaction(result,celebrate?VideoAction.Kind.TRIPLE:null);
                            refresh.run();
                        });
                    });
                },back);
            },back);
        },back);
    }

    private void videoActions(Catalog.Detail info,Runnable back) {
        Account.Login login=Account.currentLogin();
        Runnable refresh=()->videoActions(info,back);
        if(login==null) {
            tv.menu("视频互动","登录后可以点赞、投币和一键三连。",new String[]{"扫码登录","返回"},0,i->{
                if(i==0) account.open(()->{ if(Account.loggedIn()) refresh.run(); else back.run(); });
                else back.run();
            },back);
            return;
        }
        long aid=info.video.aid;
        this.<VideoAction>browse("视频互动",c->java.util.Collections.singletonList(
                new VideoAction(VideoAction.call(c.net,login,aid,null))),list->{
            if(login!=Account.currentLogin()) { back.run(); return; }
            VideoAction state=list.get(0);
            int limit=login.uid==info.mid?0:info.coinLimit;
            List<VideoAction.Kind> kinds=new ArrayList<>();
            List<String> rows=new ArrayList<>();
            for(VideoAction.Kind kind:VideoAction.Kind.values()) if(state.allowed(kind,limit)) {
                kinds.add(kind);
                rows.add(kind.label);
            }
            rows.add("刷新状态");
            String summary=(state.liked?"已点赞":"未点赞")+"    已投 "+state.coins+" 枚    "+
                    (state.favorite?"已收藏":"未收藏");
            tv.menu(info.video.title,summary,rows.toArray(new String[0]),0,i->{
                if(i==kinds.size()) { refresh.run(); return; }
                VideoAction.Kind kind=kinds.get(i);
                String hint=kind==VideoAction.Kind.TRIPLE?
                        "\n将点赞、投币并收藏，最多消耗 2 枚硬币，投币后不可撤销。":
                        VideoAction.coin(kind)?"\n投币后不可撤销。":"";
                String[] confirm=VideoAction.coin(kind) && !state.liked?
                        new String[]{"取消","仅"+kind.label,"投币并点赞"}:new String[]{"取消","确认"+kind.label};
                tv.menu("确认"+kind.label+"？",info.video.title+hint,confirm,0,n->{
                    if(n==0) { refresh.run(); return; }
                    Catalog task=details=new Catalog();
                    Runnable stop=()->{ cancelDetail(); tv.note("操作结果未知，请刷新状态核对"); back.run(); };
                    loading=tv.menu(kind.label,"正在提交，请勿重复操作",new String[]{"停止等待"},0,k->stop.run(),stop);
                    workers.execute(()->{
                        String message;
                        boolean complete=false;
                        try {
                            org.json.JSONObject data=VideoAction.call(task.net,login,aid,kind,n==2);
                            complete=VideoAction.coin(kind) || (kind==VideoAction.Kind.TRIPLE && VideoAction.complete(data));
                            message=VideoAction.result(kind,data);
                            if(n==2) message+=data!=null && data.optBoolean("like")?"，已点赞":"，请核对点赞状态";
                        } catch(Exception ex) {
                            message=ex instanceof Transport.Failure?ex.getMessage():"结果未知，请核对状态，避免重复操作";
                        }
                        String result=message;
                        boolean celebrate=complete;
                        runOnUiThread(()->{
                            if(destroyed || details!=task) return;
                            cancelDetail();
                            if(login!=Account.currentLogin()) { back.run(); return; }
                            tv.interaction(result,celebrate?kind:null);
                            refresh.run();
                        });
                    });
                },refresh);
            },back);
        },back);
    }

    private void people(People.Kind kind,Runnable back) {
        Account.Login who=Account.currentLogin();
        if(who==null || who.uid<=0) {
            tv.menu(kind.label,"请先扫码登录",new String[]{"扫码登录","返回"},0,i->{
                if(i==0) account.open(()->{
                    if(Account.currentLogin()!=who && Account.loggedIn()) people(kind,back);
                    else back.run();
                }); else back.run();
            },back);
            return;
        }
        new PeopleScreen(kind,who,back).load(1,0,back);
    }

    private final class PeopleScreen {
        final People.Kind kind;
        final Account.Login who;
        final Runnable back;
        boolean frequent;
        PeopleScreen(People.Kind kind,Account.Login who,Runnable back) {
            this.kind=kind; this.who=who; this.back=back;
            frequent=prefs.option("followFrequent",0)==1;
        }
        void load(int page,int selected,Runnable cancel) {
            if(Account.currentLogin()!=who) { back.run(); return; }
            HomeActivity.this.<People>browse(kind.label,c->java.util.Collections.singletonList(
                    People.load(c.net,who,kind,page,frequent)),rows->{
                People data=rows.get(0);
                if(data.users.isEmpty() && page>1 && data.total>=0 && (page-1L)*kind.size>=data.total)
                    load(Math.max(1,(data.total-1)/kind.size+1),0,back);
                else show(data,selected);
            },cancel);
        }
        void show(People data,int selected) {
            if(Account.currentLogin()!=who) { back.run(); return; }
            List<String> labels=new ArrayList<>();
            if(kind==People.Kind.FOLLOW) {
                labels.add("关注分组管理");
                labels.add("排序    "+(data.frequent?"最常访问":"最近关注"));
            }
            int start=labels.size();
            for(Catalog.Creator user:data.users) labels.add(user.author+"    UID "+user.mid);
            int next=data.more?labels.size():-1;
            if(data.more) labels.add("下一页");
            int prev=data.page>1?labels.size():-1;
            if(prev>=0) labels.add("上一页");
            labels.add("刷新");
            String count=data.total>=0?"共 "+data.total+" 人    ":"";
            tv.menu(kind.label+" · 第 "+data.page+" 页",count+(data.users.isEmpty()?"本页暂无用户":"选择用户查看主页或管理关系"),
                    labels.toArray(new String[0]),selected,i->{
                if(Account.currentLogin()!=who) { back.run(); return; }
                Runnable again=()->show(data,i);
                Runnable refresh=()->load(data.page,i,back);
                if(i==next || i==prev) load(data.page+(i==next?1:-1),0,again);
                else if(i==labels.size()-1) refresh.run();
                else if(i<start) {
                    if(i==0) groups(0,refresh);
                    else tv.menu("关注排序","我的关注",new String[]{"最近关注","最常访问"},data.frequent?1:0,k->{
                        frequent=k==1;
                        prefs.set("followFrequent",k);
                        load(1,1,back);
                    },again);
                } else {
                    Catalog.Creator user=data.users.get(i-start);
                    String[] actions=kind==People.Kind.FOLLOW?
                            new String[]{"查看主页","查看动态","设置分组",kind.action}:
                            new String[]{"查看主页","查看动态",kind.action};
                    tv.menu(user.author,"UID "+user.mid,actions,0,k->{
                        if(k==0) authorMenu(user,refresh);
                        else if(k==1) new FeedScreen(user,false,again).load(0,again);
                        else if(k==actions.length-1) remove(data,user,again,refresh);
                        else groups(user.mid,refresh);
                    },again);
                }
            },back);
        }
        void remove(People data,Catalog.Creator target,Runnable again,Runnable refresh) {
            String note=kind==People.Kind.FANS?"\n对方将不再关注你，不会同时拉黑。":
                    kind==People.Kind.FOLLOW?"\n你将不再关注该用户。":"\n将从黑名单移除此用户。";
            tv.menu("确认"+kind.action+"？",target.author+" · UID "+target.mid+note,
                    new String[]{"取消","确认"+kind.action},0,i->{
                if(i==0) { again.run(); return; }
                if(Account.currentLogin()!=who) { back.run(); return; }
                Catalog task=details=new Catalog();
                Runnable stop=()->{ cancelDetail(); tv.note("已停止等待，请刷新核对"); back.run(); };
                loading=tv.menu(kind.action,"正在核对列表并提交",new String[]{"停止等待"},0,n->stop.run(),stop);
                workers.execute(()->{
                    String status;
                    try { data.remove(task.net,who,target); status=kind.action+"成功"; }
                    catch(Exception e) { status=e instanceof Transport.Failure?e.getMessage():"结果未知，请刷新核对"; }
                    String message=status;
                    runOnUiThread(()->{
                        if(destroyed || details!=task) return;
                        cancelDetail();
                        tv.note(message);
                        refresh.run();
                    });
                });
            },again);
        }
    }

    private void groups(long mid,Runnable back) {
        Account.Login who=Account.currentLogin();
        if(who==null || who.uid<=0) {
            tv.menu("关注分组管理","请先扫码登录",new String[]{"扫码登录","返回"},0,i->{
                if(i==0) account.open(()->{
                    if(Account.currentLogin()!=who && Account.loggedIn()) groups(mid,back);
                    else back.run();
                }); else back.run();
            },back);
            return;
        }
        this.<FollowGroups>browse("关注分组管理",c->java.util.Collections.singletonList(
                FollowGroups.read(c.net,who,mid)),rows->new GroupScreen(rows.get(0),back).show(0),back);
    }

    private final class GroupScreen {
        final FollowGroups data;
        final Runnable back;
        final java.util.Set<Integer> chosen;
        GroupScreen(FollowGroups data,Runnable back) {
            this.data=data;
            this.back=back;
            chosen=new java.util.LinkedHashSet<>(data.original);
        }

        void show(int selected) {
            if(data.who!=Account.currentLogin()) { back.run(); return; }
            boolean assign=data.mid!=0;
            List<Integer> ids=new ArrayList<>();
            List<String> rows=new ArrayList<>();
            if(assign) rows.add("保存分组");
            int create=rows.size();
            rows.add("新建分组");
            for(int id:data.names.keySet()) {
                if(assign && id==0) continue;
                ids.add(id);
                int count=data.counts.get(id)+(chosen.contains(id)?1:0)-(data.original.contains(id)?1:0);
                rows.add((assign?(chosen.contains(id)?"✓  ":"○  "):"")+data.names.get(id)+"    "+Math.max(0,count));
            }
            rows.add("刷新");
            tv.menu(assign?"设置分组 · UID "+data.mid:"关注分组管理",
                    assign?"可多选，全部取消后回到默认分组。保存后生效。":"选择分组查看成员或管理分组。",
                    rows.toArray(new String[0]),selected,i->{
                Runnable again=()->show(i);
                if(assign && i==0) {
                    if(chosen.equals(data.original)) { tv.note("分组没有变化"); again.run(); return; }
                    StringBuilder names=new StringBuilder();
                    for(int id:chosen) {
                        if(names.length()>0) names.append("、");
                        names.append(data.names.get(id));
                    }
                    confirm(FollowGroups.Action.ASSIGN,0,"","保存分组","UID "+data.mid+"\n"+
                            (names.length()==0?"默认分组":names.toString()),again);
                } else if(i==create || i==rows.size()-1) {
                    if(i==create) edit(0,again);
                    else refresh();
                } else {
                    int id=ids.get(i-create-1);
                    if(assign) {
                        if(!chosen.remove(id)) chosen.add(id);
                        again.run();
                    } else tv.menu(data.names.get(id),"共 "+data.counts.get(id)+" 人",id>0?
                            new String[]{"查看成员","重命名","删除分组"}:new String[]{"查看成员"},0,k->{
                        if(k==0) members(id,1,again);
                        else if(k==1) edit(id,again);
                        else confirm(FollowGroups.Action.DELETE,id,"","删除分组",data.names.get(id)+
                                " · "+data.counts.get(id)+" 人。删除后无法撤销。",again);
                    },again);
                }
            },back);
        }

        void refresh() {
            if(data.mid==0 || chosen.equals(data.original)) { groups(data.mid,back); return; }
            HomeActivity.this.<FollowGroups>browse("刷新分组",c->java.util.Collections.singletonList(
                    FollowGroups.read(c.net,data.who,data.mid)),rows->{
                FollowGroups latest=rows.get(0);
                GroupScreen screen=new GroupScreen(latest,back);
                if(data.canRestore(latest,chosen)) {
                    screen.chosen.clear();
                    screen.chosen.addAll(chosen);
                    tv.note("已保留未保存的选择");
                } else tv.note("分组已变化，请重新选择");
                screen.show(0);
            },()->show(0));
        }

        void members(int id,int page,Runnable parent) {
            String name=data.names.get(id);
            HomeActivity.this.<List<Catalog.Creator>>browse(name,c->java.util.Collections.singletonList(
                    data.members(c.net,id,page)),result->{
                List<Catalog.Creator> list=result.get(0);
                List<String> labels=new ArrayList<>();
                for(Catalog.Creator user:list) labels.add(user.author+"    UID "+user.mid);
                int next=labels.size();
                if(list.size()==20 && page*20<data.counts.get(id)) labels.add("下一页");
                if(page>1) labels.add("上一页");
                if(labels.isEmpty()) labels.add("返回");
                tv.menu(name+" · 第 "+page+" 页",list.isEmpty()?"本页暂无成员":"选择成员进入 UP 主空间",
                        labels.toArray(new String[0]),0,i->{
                    if(i<list.size()) authorMenu(list.get(i),()->members(id,page,parent));
                    else if(labels.get(i).equals("返回")) parent.run();
                    else members(id,page+(i==next && labels.get(i).equals("下一页")?1:-1),parent);
                },parent);
            },parent);
        }

        void edit(int id,Runnable again) {
            String title=id==0?"新建分组":"重命名";
            EditText input=new EditText(HomeActivity.this);
            input.setSingleLine();
            input.setHint("分组名称，最多 16 字");
            input.setFilters(new InputFilter[]{new InputFilter.LengthFilter(16)});
            if(id!=0) { input.setText(data.names.get(id)); input.selectAll(); }
            AlertDialog dialog=new AlertDialog.Builder(HomeActivity.this).setTitle(title).setView(input)
                    .setNegativeButton("取消",(d,i)->again.run()).setPositiveButton("下一步",(d,i)->{
                        String value=input.getText().toString().trim();
                        if(value.isEmpty() || data.names.containsValue(value)) {
                            tv.note("请输入未使用的分组名称"); again.run(); return;
                        }
                        confirm(id==0?FollowGroups.Action.CREATE:FollowGroups.Action.RENAME,id,value,title,
                                id==0?value:data.names.get(id)+" → "+value,again);
                    }).create();
            dialog.setOnCancelListener(d->again.run());
            tv.show(dialog);
        }

        void confirm(FollowGroups.Action action,int id,String value,String title,String summary,Runnable again) {
            tv.menu(title,summary,new String[]{"取消","确认"+title},0,i->{
                if(i==0) { again.run(); return; }
                if(data.who!=Account.currentLogin()) { back.run(); return; }
                Catalog task=details=new Catalog();
                Runnable stop=()->{ cancelDetail(); tv.note("已停止等待，请重新核对分组"); back.run(); };
                loading=tv.menu(title,"正在核对分组并提交",new String[]{"停止等待"},0,k->stop.run(),stop);
                workers.execute(()->{
                    String status;
                    try { data.save(task.net,action,id,value,chosen); status=title+"成功"; }
                    catch(Exception problem) { status=problem instanceof Transport.Failure?problem.getMessage():
                            "结果未知，请刷新核对，避免重复提交"; }
                    String message=status;
                    runOnUiThread(()->{
                        if(destroyed || details!=task) return;
                        cancelDetail();
                        tv.note(message);
                        if(data.who!=Account.currentLogin()) back.run();
                        else if(action==FollowGroups.Action.CREATE) refresh();
                        else groups(data.mid,back);
                    });
                });
            },again);
        }
    }

    private void follow(Catalog.Creator info,Runnable back) {
        Account.Login who=Account.currentLogin();
        if(who==null) {
            tv.menu("关注状态","登录后可查看和管理对 "+info.author+" 的关注。",
                    new String[]{"扫码登录","返回"},0,n->{
                if(n==0) account.open(()->{ if(Account.loggedIn()) follow(info,back); else back.run(); });
                else back.run();
            },back);
            return;
        }
        if(who.uid==info.mid) { tv.note("这是你自己的账号"); back.run(); return; }
        this.<Relation>browse("关注状态",task->java.util.Collections.singletonList(
                Relation.submit(task.net,who,info.mid,null)),items->{
            Relation state=items.get(0);
            String subtitle="UID "+info.mid+"    "+state.label;
            if(state==Relation.BLOCKED || state==Relation.PRIVATE) {
                tv.menu(info.author,subtitle,new String[]{"返回"},0,i->back.run(),back);
                return;
            }
            String action=state==Relation.NONE ? "关注" : "取消关注";
            Runnable refresh=()->follow(info,back);
            tv.menu(info.author,subtitle,state==Relation.NONE?new String[]{action,"刷新状态","返回"}:
                    new String[]{action,"刷新状态","设置分组","返回"},0,n->{
                if(n==2 && state!=Relation.NONE) { groups(info.mid,refresh); return; }
                if(n==1) { refresh.run(); return; }
                if(n!=0) { back.run(); return; }
                tv.menu("确认"+action+"？",info.author+"    UID "+info.mid,
                        new String[]{"取消","确认"+action},0,sure->{
                    if(sure!=1) { back.run(); return; }
                    Catalog task=details=new Catalog();
                    Runnable stop=()->{ cancelDetail(); tv.note("结果未确认，请重新查看关注状态"); back.run(); };
                    loading=tv.menu(action,"正在提交，请勿重复操作",new String[]{"停止等待"},0,i->stop.run(),stop);
                    workers.execute(()->{
                        String failure=null;
                        try { Relation.submit(task.net,who,info.mid,state); }
                        catch(Exception ex) { failure=ex instanceof Transport.Failure ? ex.getMessage() :
                                "提交结果未确认，请刷新状态核对"; }
                        String error=failure;
                        runOnUiThread(()->{
                            if(destroyed || details!=task) return;
                            cancelDetail();
                            if(error==null) { tv.note(action+"成功"); refresh.run(); }
                            else tv.menu(action,error,new String[]{"刷新状态","返回"},0,i->{
                                if(i==0) refresh.run(); else back.run();
                            },back);
                        });
                    });
                },back);
            },back);
        },back);
    }

    private final class FeedScreen {
        final Catalog.Creator info;
        final boolean article;
        final Runnable back;
        final List<String> offsets=new ArrayList<>();
        final String title;
        FeedScreen(Catalog.Creator info,boolean article,Runnable back) {
            this.info=info; this.article=article; this.back=back;
            title=info.author+(article?" · 图文":" · 动态");
            offsets.add("");
        }
        void load(int page,Runnable cancel) {
            String offset=offsets.get(page);
            browse(title,c->java.util.Collections.singletonList(SpaceFeed.fetch(c,info,article,page+1,offset)),
                    rows->show(rows.get(0),page,0),cancel);
        }
        void show(SpaceFeed data,int page,int selected) {
            List<String> labels=new ArrayList<>();
            for(SpaceFeed.Entry e:data.entries) labels.add(e.label());
            boolean more=!data.next.isEmpty() && !offsets.subList(0,page+1).contains(data.next);
            if(more) labels.add("下一页");
            if(page>0) labels.add("上一页");
            int refresh=labels.size();
            labels.add("刷新");
            if(data.entries.isEmpty() && !Account.loggedIn()) labels.add("扫码登录");
            Tv.MenuDialog feed=tv.menu(title+" · 第 "+(page+1)+" 页",data.entries.isEmpty()?
                    (Account.loggedIn()?"暂未获取到公开内容":"未获取到公开内容，可登录后重试"):article?"确定查看内容":"确定查看内容    长按举报动态",
                    labels.toArray(new String[0]),selected,i->{
                Runnable again=()->show(data,page,i);
                if(i<data.entries.size()) {
                    SpaceFeed.Entry entry=data.entries.get(i);
                    if(article) articleMenu(entry,again);
                    else if(entry.video==null) tv.readPost(entry.post,again);
                    else tv.menu("视频动态",entry.post.text,new String[]{"视频详情","直接播放","查看动态正文"},0,action->{
                        if(action==2) { tv.readPost(entry.post,again); return; }
                        if(detailParents.size()==4) detailParents.removeFirst();
                        detailParents.addLast(again);
                        openChild(entry.video,action==1);
                    },again);
                } else if(more && i==data.entries.size()) {
                    while(offsets.size()>page+1) offsets.remove(offsets.size()-1);
                    offsets.add(data.next);
                    load(page+1,again);
                } else if(i==refresh) load(page,again);
                else if(i>refresh) account.open(()->{
                    if(Account.loggedIn()) new FeedScreen(info,article,back).load(0,again);
                    else again.run();
                });
                else load(page-1,again);
            },back);
            if(!article) feed.list.setOnItemLongClickListener((parent,view,i,id)->{
                if(i<0 || i>=data.entries.size()) return false;
                SpaceFeed.Entry row=data.entries.get(i);
                if(row.authorId<=0) { tv.note("未获取到动态作者"); return true; }
                feed.dismiss();
                report(new Report(Report.Kind.DYNAMIC,row.authorId,0,row.id,
                        row.post.author+" · "+row.post.text),()->show(data,page,i));
                return true;
            });
        }

        void articleMenu(SpaceFeed.Entry entry,Runnable again) {
            Runnable here=()->articleMenu(entry,again);
            String[] options=entry.post.images.isEmpty()?new String[]{"读取正文","阅读摘要"}:
                    new String[]{"读取正文","阅读摘要","查看封面"};
            tv.menu("图文摘要",entry.post.text,options,0,i->{
                if(i==0) browse("图文正文",c->java.util.Collections.singletonList(SpaceFeed.article(c,entry)),
                        rows->tv.readPost(rows.get(0),again),here);
                else if(i==1) tv.readPost(entry.post,here);
                else { here.run(); tv.gallery(entry.post); }
            },again);
        }
    }

    private void albums(Catalog.Creator info,int page,Runnable back) {
        String title="合集与视频列表 · 第 "+page+" 页";
        browse(title,c->java.util.Collections.singletonList(SpaceAlbums.index(c.data(
                "polymer/web-space/seasons_series_list?mid="+info.mid+"&page_num="+page+"&page_size=10"),page)),
                rows->albumMenu(info,rows.get(0),page,0,back),back);
    }

    private SubscriptionMenu subscription;
    private SubscriptionMenu subscriptionMenu(Account.Login who) {
        if(subscription!=null) subscription.close();
        return subscription=new SubscriptionMenu(this,tv,workers,who);
    }
    private void subscriptions(int page,Runnable back) {
        Account.Login who=Account.currentLogin();
        if(who==null) {
            account.open(()->{ if(Account.loggedIn()) subscriptions(page,back); else back.run(); });
            return;
        }
        this.<Subscriptions>browse("我的订阅",c->java.util.Collections.singletonList(
                Subscriptions.load(c,who,page)),rows->subscriptionRows(who,rows.get(0),page,0,back),back);
    }
    private void subscriptionRows(Account.Login who,Subscriptions data,int page,int focus,Runnable back) {
        if(who!=Account.currentLogin()) { tv.note("登录状态已变化"); return; }
        List<String> labels=new ArrayList<>();
        for(Subscriptions.Item item:data.items) labels.add(item.label());
        int next=data.more?labels.size():-1;
        if(data.more) labels.add("下一页");
        int previous=page>1?labels.size():-1;
        if(page>1) labels.add("上一页");
        labels.add("刷新");
        tv.menu("我的订阅 · 第 "+page+" 页",data.items.isEmpty()?"本页暂无订阅":"选择合集或收藏夹查看内容",
                labels.toArray(new String[0]),focus,i->{
            if(i>=data.items.size()) { subscriptions(i==next?page+1:i==previous?page-1:page,back); return; }
            Subscriptions.Item item=data.items.get(i);
            Runnable again=()->subscriptionRows(who,data,page,i,back);
            tv.menu(item.title,item.author,new String[]{"查看视频","取消订阅"},0,k->{
                if(k==0) subscriptionVideos(who,item,1,again);
                else subscriptionMenu(who).confirm(item.id,item.title,true,item.folder,again,
                        ()->subscriptions(page>1 && !data.more && data.items.size()==1?page-1:page,back));
            },again);
        },back);
    }
    private void subscriptionVideos(Account.Login who,Subscriptions.Item item,int page,Runnable back) {
        this.<Subscriptions.Contents>browse(item.title,c->java.util.Collections.singletonList(
                Subscriptions.contents(c,who,item,page)),rows->{
            Subscriptions.Contents data=rows.get(0);
            if(data.videos.isEmpty() && page==1 && !data.more) {
                tv.note("暂无可播放的视频"); back.run(); return;
            }
            videoList(item.title+" · 第 "+page+" 页",data.videos,0,back,
                    page>1?()->subscriptionVideos(who,item,page-1,back):null,
                    data.more?()->subscriptionVideos(who,item,page+1,back):null);
        },back);
    }

    private void albumMenu(Catalog.Creator info,SpaceAlbums data,int page,int selected,Runnable back) {
        List<String> labels=new ArrayList<>();
        for(SpaceAlbums.Album a:data.albums) labels.add(a.label());
        if(data.more) labels.add("下一页");
        if(page>1) labels.add("上一页");
        if(labels.isEmpty()) labels.add("返回");
        tv.menu("合集与视频列表 · 第 "+page+" 页",data.albums.isEmpty()?"暂无公开合集或视频列表":info.author,
                labels.toArray(new String[0]),selected,i->{
            if(i<data.albums.size()) albumVideos(info,data.albums.get(i),1,false,
                    ()->albumMenu(info,data,page,i,back));
            else if(data.more && i==data.albums.size()) albums(info,page+1,back);
            else if(page>1) albums(info,page-1,back);
            else back.run();
        },back);
    }

    private void albumVideos(Catalog.Creator info,SpaceAlbums.Album album,int page,boolean asc,Runnable back) {
        String title=album.name+" · 第 "+page+" 页"+(asc?" · 正序":" · 倒序");
        browse(title,c->java.util.Collections.singletonList(SpaceAlbums.contents(
                c.data(album.path(info.mid,page,asc)),info.author,page,album.total)),rows->{
            SpaceAlbums items=rows.get(0);
            Runnable sort=()->albumVideos(info,album,1,!asc,back);
            Runnable manage=()->{
                Runnable again=()->albumVideos(info,album,page,asc,back);
                Account.Login who=Account.currentLogin();
                if(who==null) { account.open(again); return; }
                Video first=items.videos.get(0);
                HomeActivity.this.<Catalog.Detail>browse("核对合集",task->java.util.Collections.singletonList(
                        task.details(first)),result->{
                    Catalog.Detail detail=result.get(0);
                    if(detail.albumId!=album.id) { tv.note("无法确认视频所属合集"); again.run(); return; }
                    subscriptionMenu(who).check(first,detail,again);
                },again);
            };
            videoListSorted(title,items.videos,0,back,
                    page>1?()->albumVideos(info,album,page-1,asc,back):null,
                    items.more?()->albumVideos(info,album,page+1,asc,back):null,
                    asc?"切换倒序":"切换正序",album.series || items.videos.isEmpty()?
                            new Runnable[]{sort}:new Runnable[]{sort,manage});
        },back);
    }

    private void authorSearch(Catalog.Creator info, int page, Runnable back) {
        String title = "同 UID 搜索结果 · 第 " + page + " 页";
        browse(title, c -> c.authorSearch(info,page), list ->
                videoList(title,list,0,back,
                        page > 1 ? () -> authorSearch(info,page-1,back) : null,
                        () -> authorSearch(info,page+1,back)),back);
    }

    private void startQueue(UploadQueue queue,Runnable back) {
        Video v=queue.current;
        Video last=prefs.find(Preferences.HISTORY,v.bvid,v.cid);
        resumeAfterPlayback=back;
        detailParents.clear();
        startActivity(new Intent(this,PlaybackActivity.class).putExtra("video",v.resumeFrom(last).json().toString())
                .putExtra("uploads",queue.encode()));
    }

    private void uploads(Catalog.Creator info, int page, String order, Runnable back) {
        String title = info.author + " · " + ("pubdate".equals(order) ? "最新投稿" : "最多播放");
        boolean[] more={false};
        this.<Video>browse(title,c->{
            List<Video> list=c.uploads(info.mid,page,order);
            more[0]=c.moreUploads;
            return list;
        },list->uploadRows(info,page,order,back,title,list,more[0],0),back);
    }

    private void uploadRows(Catalog.Creator info,int page,String order,Runnable back,String title,
                            List<Video> list,boolean more,int focus) {
            Runnable prev = page > 1 ? () -> uploads(info,page-1,order,back) : null;
            Runnable next = more ? () -> uploads(info,page+1,order,back) : null;
            String[] rows=new String[list.size()+1];
            rows[0]=page==1?"播放全部":"从本页开始连播";
            for(int i=0;i<list.size();i++) rows[i+1]=list.get(i).title;
            List<String> options=new ArrayList<>(java.util.Arrays.asList(rows));
            if(next!=null) options.add("下一页");
            if(prev!=null) options.add("上一页");
            options.add("切换排序    最新投稿 / 最多播放");
            tv.menu(title+" · 第 "+page+" 页","连播按当前排序自动翻页，播放顺序仅本次生效",options.toArray(new String[0]),focus,i->{
                Runnable again=()->uploadRows(info,page,order,back,title,list,more,i);
                if(i==0) {
                    HomeActivity.this.<Catalog.Detail>browse("播放投稿",task->java.util.Collections.singletonList(
                            task.details(list.get(0))),result->{
                        if(result.get(0).pages.isEmpty()) { tv.note("没有可用分 P"); again.run(); return; }
                        startQueue(new UploadQueue(info.mid,order,page,list,result.get(0).pages.get(0),next!=null),again);
                    },again);
                } else if(i<=list.size()) {
                    Video v=list.get(i-1);
                    tv.menu(v.title,v.author,new String[]{"视频详情","直接播放"},0,k->{
                        if(detailParents.size()==4) detailParents.removeFirst();
                        detailParents.addLast(again);
                        openChild(v,k==1);
                    },again);
                } else if(i==options.size()-1) uploads(info,1,"pubdate".equals(order)?"click":"pubdate",back);
                else if(next!=null && i==list.size()+1) next.run();
                else if(prev!=null) prev.run();
            },back);

    }

    private void videoList(String title, List<Video> list, int selected, Runnable back,
                           Runnable prev, Runnable next, Runnable... sort) {
        videoListSorted(title,list,selected,back,prev,next,"切换排序    最新投稿 / 最多播放",sort);
    }

    private void videoListSorted(String title,List<Video> list,int selected,Runnable back,
                                 Runnable prev,Runnable next,String sortLabel,Runnable... sort) {
        List<String> names = new ArrayList<>();
        for (Video video : list) names.add(video.title);
        if (next != null) names.add("下一页");
        if (prev != null) names.add("上一页");
        if (sort.length>1) names.add("订阅合集 / 取消订阅");
        if (sort.length != 0) names.add(sortLabel);
        tv.menu(title, list.isEmpty()?"暂无可播放视频":"选择视频查看详情或直接播放", names.toArray(new String[0]), selected, i -> {
            if (i < list.size()) {
                Video v = list.get(i);
                tv.menu(v.title, v.author + "    " + v.bvid, new String[]{"视频详情","直接播放"},0,
                        choice -> {
                            // Retain only a short trail on low-memory devices.
                            if (detailParents.size() == 4) detailParents.removeFirst();
                            detailParents.addLast(() -> videoListSorted(title,list,i,back,prev,next,sortLabel,sort));
                            openChild(v,choice == 1);
                        },
                        () -> videoListSorted(title,list,i,back,prev,next,sortLabel,sort));
            } else if (next != null && i == list.size()) next.run();
            else if (sort.length != 0 && i == names.size()-1) sort[0].run();
            else if (sort.length>1 && i==names.size()-2) sort[1].run();
            else if (prev != null) prev.run();
        }, back);
    }

    private void play(Video video) {
        Video seen = prefs.find(Preferences.HISTORY, video.bvid, video.cid);
        start(video.resumeFrom(seen));
    }

    private void start(Video video) {
        detailParents.clear();
        startActivity(new Intent(this, PlaybackActivity.class).putExtra("video", video.json().toString()));
    }

    private final SettingsTabs settingsTabs=new SettingsTabs();

    private InboxPanel inbox;
    private ProfileEditor profile;

    private void manageAccount(Runnable back) {
        account.open(back,()->{
            if(profile!=null) profile.close();
            profile=new ProfileEditor(this,tv,workers,avatar,Account.currentLogin(),()->manageAccount(back));
            profile.open();
        },()->{
            if(inbox!=null) inbox.close();
            inbox=new InboxPanel(this,tv,workers,Account.currentLogin());
            inbox.open(0,()->{ inbox.close(); inbox=null; manageAccount(back); });
        },i->accountLog(i==1,()->manageAccount(back)));
    }

    private void accountLog(boolean experience,Runnable back) {
        Account.Login owner=Account.currentLogin();
        if(owner==null) { back.run(); return; }
        String title=experience?"经验记录":"硬币记录";
        this.<AccountLog>browse(title,task->{
            if(owner!=Account.currentLogin()) throw new Transport.Failure("账号已变化，请重新进入");
            return AccountLog.parse(task.data(AccountLog.path(experience)));
        },rows->showAccountLog(owner,title,rows,0,back),back);
    }

    private void showAccountLog(Account.Login owner,String title,List<AccountLog> rows,int selected,Runnable back) {
        if(owner!=Account.currentLogin()) { back.run(); return; }
        String[] entries=new String[rows.size()];
        for(int i=0;i<entries.length;i++) entries[i]=rows.get(i).label();
        Tv.MenuDialog dialog=tv.menu(title,"最近 "+entries.length+" 条    确定查看详情",entries,selected,i->{
            if(owner!=Account.currentLogin()) { back.run(); return; }
            AccountLog entry=rows.get(i);
            Dialog detail=tv.reader(title,entry.delta+"    "+entry.time+"\n\n"+entry.reason,null,null,
                    ()->showAccountLog(owner,title,rows,i,back));
            detail.getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE);
        },back);
        dialog.getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE);
    }

    private void settings(int selected) {
        settingsTabs.restore(selected);
        String[] items = {
            "运行模式    " + Preferences.LOAD[prefs.option("load", 0)] + "  ·  当前" + (prefs.light() ? "精简" : "标准"),
            "默认画质    " + Preferences.QUALITY[prefs.option("quality", 0)],
            "点击视频    " + (prefs.option("direct", 0) == 1 ? "直接播放" : "进入详情页"),
            "弹幕设置    " + (prefs.danmaku() ? "已开启" : "已关闭"),
            "空降助手    " + (prefs.sponsor() ? "已开启" : "已关闭"),
            "解码器    " + SoftwarePlayer.MODES[prefs.option("decoder", 0)],
            "本机记录与隐私",
            "关于兼容版与开源许可",
            prefs.autoLabel(),
            "播放顺序    " + Preferences.ORDER[prefs.order()],
            "检查更新    兼容版",
            "自动检查更新    " + (prefs.option("autoUpdate",1) == 1 ? "已开启" : "已关闭"),
            "播放界面", "外观", "首页栏目", "遥控器", "缓存管理", "日志管理", "网络设置", Account.caption(), "关注分组管理",
            "我的关注", "我的粉丝", "黑名单管理",
            "记住倍速    "+(prefs.option("rememberRate",0)==1?"开 · "+PlaybackRate.label(prefs.savedRate()):"关"),
            "直播设置","编辑我的分区","我的子分区","默认下载渠道    "+LegacyUpdater.CHANNELS[updater.preferred()]
        };
        new SettingsPanel(this,tv,settingsTabs,items,"PiliPlus TV 兼容版  " + BuildConfig.VERSION_NAME + "    Android " +
                android.os.Build.VERSION.RELEASE + "    API " + prefs.sdk + "    应用内存 " + prefs.memory + " MB",
                pos -> {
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
                    tv.menu("默认画质", "受设备解码和账号画质限制，以实际可用的 MP4 为准。", Preferences.QUALITY,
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
                    tv.commentsMenu(prefs, null, null, null, back);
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
                case 8: prefs.set("order", prefs.advances() ? 0 : 1); back.run(); break;
                case 9:
                    tv.menu("播放顺序", "先播放分 P，再切换合集视频", Preferences.ORDER,
                            prefs.order(), mode -> { prefs.set("order", mode); back.run(); }, back);
                    break;
                case 10: updater.check(back); break;
                case 11:
                    prefs.set("autoUpdate",1 - prefs.option("autoUpdate",1));
                    updater.close();
                    back.run();
                    break;
                case 12: tv.playbackDisplay(prefs,null,back,0); break;
                case 13: appearance(0,back); break;
                case 14: arrange(0,back); break;
                case 15: tv.remote(prefs,0,back); break;
                case 16: cacheMenu(0,back); break;
                case 17: logs(0,back); break;
                case 18: network(0,back); break;
                case 19: manageAccount(back); break;
                case 20: groups(0,back); break;
                case 21: people(People.Kind.FOLLOW,back); break;
                case 22: people(People.Kind.FANS,back); break;
                case 23: people(People.Kind.BLOCKED,back); break;
                case 24:
                    boolean remember=prefs.option("rememberRate",0)==1;
                    prefs.set("rememberRate",remember?0:1);
                    if(remember) prefs.set("savedRate",100);
                    back.run();
                    break;
                case 25: liveSettings(0,back); break;
                case 26: editAreas(LiveLibrary.load(getSharedPreferences("live",0)),0,back); break;
                case 27: new AreaBrowser(back).pinned(0); break;
                case 28: updater.chooseDefault(back); break;
                case 6: privacy(0, back); break;
            }
        },this::leavePanel).open();
    }

    private void proxyMenu(Runnable back) {
        ProxySettings current=Transport.routing;
        tv.menu("代理","应用内请求、播放、空降助手和更新使用此设置。只使用可信代理。当前："+current.label(),
                ProxySettings.MODES,current.mode,mode->{
            if(mode!=2) {
                prefs.setProxy(new ProxySettings(mode,""));
                back.run();
                return;
            }
            proxyInput(current.address,back);
        },back);
    }

    private void proxyInput(String draft,Runnable back) {
        android.widget.EditText field=new android.widget.EditText(this);
        field.setSingleLine(true);
        field.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_URI);
        field.setHint("192.168.1.10:7897");
        field.setText(draft);
        field.setSelection(draft.length());
        Runnable cancel=()->proxyMenu(back);
        Dialog dialog=new android.app.AlertDialog.Builder(this).setTitle("HTTP 代理 · 主机:端口").setView(field)
                .setNegativeButton("取消",(d,i)->cancel.run())
                .setPositiveButton("下一步",(d,i)->{
                    String value=field.getText().toString();
                    try {
                        ProxySettings route=new ProxySettings(2,value);
                        tv.menu("应用代理？",route.address+"    仅对新连接生效，地址错误时可从网络设置关闭。",
                                new String[]{"返回修改","应用并检测热门"},0,n->{
                            if(n==0) proxyInput(route.address,back);
                            else {
                                prefs.setProxy(route);
                                testProxy(back);
                            }
                        },cancel);
                    } catch(IllegalArgumentException bad) {
                        tv.note("请输入主机和端口，暂不支持账号密码");
                        proxyInput("",back);
                    }
                }).create();
        dialog.setOnCancelListener(d->cancel.run());
        tv.show(dialog);
    }

    private void testProxy(Runnable back) {
        Catalog task=new Catalog();
        Runnable stop=()->{ task.net.cancel(); back.run(); };
        Tv.MenuDialog panel=tv.menu("代理检测","正在检测热门接口…",new String[]{"返回"},0,i->stop.run(),stop);
        workers.execute(()->{
            String report;
            try { report="收到 "+task.popular(1).size()+" 条视频"; }
            catch(Exception e) { report=Transport.explain(e)+"，可返回修改代理"; }
            String result=report;
            runOnUiThread(()->{
                if(!destroyed && panel.isShowing()) panel.update(result,new String[]{"返回"},null);
            });
        });
    }

    private void network(int selected,Runnable back) {
        String[] entries = {"公开接口自动重试    " + (Transport.retryPublic ? "开" : "关"),
                "检测热门", "检测排行榜", "检测推荐",
                "播放 CDN    " + StreamRoutes.OPTIONS[prefs.option("route",0)],
                "媒体读取缓存    " + Preferences.BUFFER[prefs.option("readBuffer",0)],
                "代理    "+Transport.routing.label(),
                "仅使用 IPv4    "+(Transport.ipv4Only?"开":"关")+(Transport.routing.mode==2?"    代理接管":"")};
        tv.menu("网络设置","公开读取遇到临时故障可重试。投票和提交仅在尚未发送时重连一次。检测不使用本机缓存。",
                entries,selected,i -> {
            Runnable again = () -> network(i,back);
            if(i==6) { proxyMenu(again); return; }
            if(i==7) {
                tv.menu("仅使用 IPv4","应用内解析的新连接将只用 IPv4。自定义代理、系统直播播放器和空降助手的独立优先线路不受影响。",
                        new String[]{"关闭    自动选择","开启    仅使用 IPv4"},Transport.ipv4Only?1:0,n->{
                    prefs.set("ipv4Only",n);
                    Transport.configure(Transport.routing,n==1);
                    again.run();
                },again);
                return;
            }
            if (i == 0) {
                Transport.retryPublic = !Transport.retryPublic;
                prefs.set("retryPublic",Transport.retryPublic ? 1 : 0);
                again.run();
                return;
            }
            if (i == 4 || i == 5) {
                String key = i == 4 ? "route" : "readBuffer";
                tv.menu(i == 4 ? "播放 CDN" : "媒体读取缓存", i == 4 ?
                        "按视频实际返回的线路排序。缺少指定备用线路时使用默认顺序。播放中可测速。" :
                        "用于软解和 Android 6 以上的直接读取。低内存设备自动限制上限。",
                        i == 4 ? StreamRoutes.OPTIONS : Preferences.BUFFER,prefs.option(key,0),n -> {
                    prefs.set(key,n);
                    again.run();
                },again);
                return;
            }
            Catalog probe = new Catalog();
            Runnable stop = () -> { probe.net.cancel(); again.run(); };
            Tv.MenuDialog dialog = tv.menu(entries[i],"正在请求…",new String[]{"返回"},0,n -> stop.run(),stop);
            workers.execute(() -> {
                long start = SystemClock.elapsedRealtime();
                try {
                    List<Video> videos = i == 1 ? probe.popular(1) : i == 2 ? probe.ranking() : probe.recommend(1);
                    String result = "收到 " + videos.size() + " 条视频    " +
                            (SystemClock.elapsedRealtime()-start) + " ms";
                    runOnUiThread(() -> {
                        if (!destroyed && dialog.isShowing()) dialog.update(result,new String[]{"返回"},null);
                    });
                } catch (Exception | OutOfMemoryError e) {
                    String result = Transport.explain(e) + "    " + (SystemClock.elapsedRealtime()-start) + " ms";
                    runOnUiThread(() -> {
                        if (!destroyed && dialog.isShowing()) {
                            prefs.log.record(i == 2 ? LocalLog.Area.RANK : LocalLog.Area.FEED,e);
                            dialog.update(result,new String[]{"返回"},null);
                        }
                    });
                }
            });
        },back);
    }

    private Runnable pendingLog;
    private void exportLog(Runnable back) {
        if(android.os.Build.VERSION.SDK_INT>=23 && android.os.Build.VERSION.SDK_INT<=28 &&
                checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE)!=android.content.pm.PackageManager.PERMISSION_GRANTED) {
            pendingLog=back;
            requestPermissions(new String[]{android.Manifest.permission.WRITE_EXTERNAL_STORAGE},243);
            return;
        }
        workers.execute(()->{
            String message;
            try { message="已保存到 "+prefs.log.export(this); }
            catch(Exception failure) { message="写入失败，请检查下载目录空间和存储权限"; }
            String result=message;
            runOnUiThread(()->{
                if(!destroyed && !isFinishing()) tv.menu("导出诊断日志",result,new String[]{"返回"},0,i->back.run(),back);
            });
        });
    }

    private void logs(int selected,Runnable back) {
        LocalLog log = prefs.log;
        String[] rows = log.rows();
        tv.menu("日志管理","仅在本机保留最近 40 条错误分类，不记网址、账号、关键词和视频编号。",
                new String[]{"记录诊断日志    " + (log.enabled() ? "开" : "关"),
                        "查看日志    " + rows.length + " 条","清空日志","导出到 Download"},selected,i -> {
            Runnable again = () -> logs(i,back);
            if (i == 0) { log.toggle(); again.run(); }
            else if (i == 1) {
                if (rows.length == 0) { tv.note("暂无错误记录"); again.run(); }
                else tv.menu("本机诊断日志","兼容版 " + BuildConfig.VERSION_NAME +
                        "    Android " + android.os.Build.VERSION.RELEASE,rows,0,n -> again.run(),again);
            } else if(i==3) tv.menu("导出诊断日志？","包含应用版本、系统 API、错误时间和分类。仅保存到本机公共下载目录，不自动上传。",
                    new String[]{"取消","导出"},0,n->{ if(n==1) exportLog(again); else again.run(); },again);
            else tv.menu("清空诊断日志？","不会删除观看记录",new String[]{"取消","清空"},0,n -> {
                if (n == 1) log.clear();
                again.run();
            },again);
        },back);
    }

    private void cacheMenu(int selected,Runnable back) {
        int mode = prefs.option("diskCache",2);
        String[] rows = {"磁盘缓存    " + LibraryCache.MODES[mode],"清理首页缓存","刷新用量",
                "容量上限    "+LibraryCache.CAPACITIES[LibraryCache.capacity],"离线缓存"};
        Tv.MenuDialog panel = tv.menu("缓存管理","正在统计…",rows,selected,i -> {
            Runnable again = () -> cacheMenu(i,back);
            if (i == 0) {
                tv.menu("磁盘缓存","仅缓存公共栏目，关闭后已有文件可手动清理。",LibraryCache.MODES,mode,n -> {
                    prefs.set("diskCache",n);
                    buildGrid();
                    bind();
                    again.run();
                },again);
            } else if (i == 1) {
                tv.menu("清理首页缓存？","仅移除列表和封面缓存，保留更新包、记录、收藏和草稿。",
                        new String[]{"取消","清理"},0,n -> {
                    if (n == 0) { again.run(); return; }
                    grid.covers.reset();
                    grid.covers.trim();
                    feature.discard();
                    feature.trim();
                    Tv.MenuDialog progress = tv.menu("清理缓存","正在清理…",new String[]{"返回"},0,k -> again.run(),again);
                    inspectCache(progress,true,new String[]{"返回"});
                },again);
            } else if(i==4) offlineList(again);
            else if(i==3) {
                tv.menu("首页缓存容量","调低上限会立即移除较旧的封面，再清理较旧的栏目列表。仅影响首页缓存。",
                        LibraryCache.CAPACITIES,LibraryCache.capacity,n->{
                    prefs.set("cacheCapacity",n);
                    LibraryCache.capacity=n;
                    workers.execute(()->{
                        boolean failed;
                        try { failed=LibraryCache.trim(getCacheDir(),n)>0; }
                        catch(Exception e) { failed=true; }
                        boolean warn=failed;
                        runOnUiThread(()->{
                            if(destroyed || isFinishing()) return;
                            if(warn) tv.note("部分缓存无法清理");
                            again.run();
                        });
                    });
                },again);
            } else again.run();
        },back);
        inspectCache(panel,false,rows);
    }

    private void inspectCache(Tv.MenuDialog panel,boolean clear,String[] rows) {
        workers.execute(() -> {
            String message;
            try {
                java.io.File root = getCacheDir();
                LibraryCache.Usage usage = LibraryCache.inspect(root,clear);
                message = (clear ? "清理后    " : "") + usage.label() + "\n" + root.getPath();
            } catch (java.io.IOException | SecurityException error) {
                message = "无法访问缓存目录";
            }
            String result = message;
            runOnUiThread(() -> {
                if (!destroyed && panel.isShowing()) panel.update(result,rows,null);
            });
        });
    }

    private void arrange(int selected, Runnable back) {
        String[] rows = new String[navigation.order.size()+1];
        for (int i=0; i<navigation.order.size(); i++) {
            int id = navigation.order.get(i);
            int group = HomeSections.group(id);
            String name = HomeSections.name(group);
            if (group == HomeSections.HOME || group == HomeSections.MINE) name += "   /   " + TITLES[id];
            rows[i] = name + (navigation.start == id ? "    ·    启动页" :
                    navigation.visible(id) ? "" : "    ·    已隐藏");
        }
        rows[rows.length-1] = "恢复默认排列";
        tv.menu("首页栏目","调整侧栏顺序、组内页签或启动页。设置固定在底部。",rows,selected,i -> {
            if (i == rows.length-1) {
                tv.menu("恢复默认排列？","恢复所有栏目并以推荐为启动页。",new String[]{"取消","恢复"},0,j -> {
                    if (j == 1) {
                        navigation = new Navigation(HomeSections.DEFAULT_ORDER,0,RECOMMEND);
                        applyNavigation(0,back);
                    } else arrange(i,back);
                },() -> arrange(i,back));
                return;
            }
            int id = navigation.order.get(i);
            List<String> choices = new ArrayList<>();
            choices.add("设为启动页");
            int left = HomeSections.sectionEdge(navigation, id, -1);
            int right = HomeSections.sectionEdge(navigation, id, 1);
            if (i > left) choices.add("页签左移");
            if (i < right) choices.add("页签右移");
            if (left > 0) choices.add("侧栏整组上移");
            if (right < navigation.order.size()-1) choices.add("侧栏整组下移");
            if (id != SEARCH) choices.add(navigation.visible(id) ? "隐藏栏目" : "显示栏目");
            tv.menu(TITLES[id],"",choices.toArray(new String[0]),0,j -> {
                String action = choices.get(j);
                if (j == 0) navigation.setStart(id);
                else if (action.equals("页签左移")) navigation.move(id,-1);
                else if (action.equals("页签右移")) navigation.move(id,1);
                else if (action.equals("侧栏整组上移")) HomeSections.moveSection(navigation,id,-1);
                else if (action.equals("侧栏整组下移")) HomeSections.moveSection(navigation,id,1);
                else navigation.toggle(id);
                applyNavigation(navigation.order.indexOf(id),back);
            },() -> arrange(i,back));
        },back);
    }

    private void applyNavigation(int index,Runnable back) {
        prefs.saveNavigation(navigation);
        buildHome();
        bind();
        arrange(index,back);
    }

    private void appearance(int selected, Runnable back) {
        int mode = prefs.option("appearance",0);
        int font = prefs.option("fontScale",1);
        int accent = prefs.option("accent",Appearance.BROWN);
        String name = accent < Appearance.NAMES.length ? Appearance.NAMES[accent] :
                accent == Appearance.SYSTEM ? "动态取色" : "自定义";
        List<String> labels = new ArrayList<>();
        labels.add("主题模式    " + Appearance.MODES[mode]);
        labels.add("主题色    " + name);
        labels.add("自定义颜色");
        labels.add("字体缩放    " + Appearance.FONTS[font]);
        labels.add("Live Photo    "+(prefs.option("livePhoto",1)==1?"开":"关"));
        if (prefs.sdk >= 31) labels.add("动态取色    使用系统强调色");
        tv.menu("外观","设置即时生效。字幕和弹幕可在播放器中单独调整。",
                labels.toArray(new String[0]),selected,i -> {
            Runnable again = () -> appearance(i,back);
            Runnable apply = () -> {
                tv.applyTheme(prefs);
                buildHome();
                bind();
                again.run();
            };
            if (i == 2) {
                ColorPicker.show(this,tv,prefs.customColor(),color -> {
                    prefs.set("customColor",color);
                    prefs.set("accent",Appearance.CUSTOM);
                    apply.run();
                },again);
            } else if (i == 4) {
                prefs.set("livePhoto",1-prefs.option("livePhoto",1));
                again.run();
            } else if (i == 5) {
                prefs.set("accent",Appearance.SYSTEM);
                apply.run();
            } else {
                String[] values = i == 0 ? Appearance.MODES : i == 1 ? Appearance.NAMES : Appearance.FONTS;
                int index = i == 0 ? mode : i == 1 ? (accent < values.length ? accent : Appearance.BROWN) : font;
                tv.menu(i == 0 ? "主题模式" : i == 1 ? "主题色" : "字体缩放","",values,index,n -> {
                    prefs.set(i == 0 ? "appearance" : i == 1 ? "accent" : "fontScale",n);
                    apply.run();
                },again);
            }
        },back);
    }

    private void privacy(int selected, Runnable back) {
        Account.Login owner=Account.currentLogin();
        boolean sync=prefs.syncEnabled(owner);
        tv.menu("本机记录与隐私", "本机收藏独立保存。暂停记录会同时停止上传进度。",
                new String[]{prefs.paused() ? "恢复观看与搜索记录" : "暂停观看与搜索记录",
                        "清空观看记录", "清空搜索历史", "清空本机收藏", "清空空降助手草稿",
                        "同步播放进度    "+(sync?(prefs.paused()?"已暂停":ProgressSync.status()):"关"),
                        "发评反诈    "+(prefs.option("verifyReply",1)!=0?"开":"关")}, selected, i -> {
            Runnable again = () -> privacy(i, back);
            if(i==6) {
                boolean enable=prefs.option("verifyReply",1)==0;
                prefs.set("verifyReply",enable?1:0);
                if(!enable) stopVisibilityChecks();
                tv.note(enable?"发送后约 8 秒自动检查评论可见性":"已关闭自动检查，仍可长按自己的评论手动检查");
                again.run();
                return;
            }
            if(i==5) {
                if(sync) { prefs.syncOwner(0); again.run(); return; }
                if(owner==null || !owner.writable()) {
                    tv.menu("同步播放进度","请先扫码登录",new String[]{"扫码登录","返回"},0,k->{
                        if(k==0) account.open(again); else again.run();
                    },again);
                    return;
                }
                tv.menu("同步播放进度","将在线普通视频和剧集的观看进度上传至账号 UID "+owner.uid+
                        "。本机或账号暂停记录时不上传。不会补传旧记录。",new String[]{"取消","确认开启"},0,k->{
                    if(k==1 && owner==Account.currentLogin()) prefs.syncOwner(owner.uid);
                    again.run();
                },again);
                return;
            }
            if (i == 0) {
                prefs.set("pauseRecords", prefs.paused() ? 0 : 1);
                tv.note(prefs.paused() ? "已暂停，不再记录新进度和搜索词" : "已恢复记录");
                again.run();
                return;
            }
            String[] groups = {Preferences.HISTORY, Preferences.SEARCHES, Preferences.STARS};
            String[] names = {"观看记录", "搜索历史", "本机收藏", "空降助手草稿"};
            long uid=Account.localOwner();
            if(i==4 && uid<0) {
                tv.note("暂时无法确认账号，请稍后重试");
                again.run();
                return;
            }
            String note=i!=4?"":uid==0?"仅清空游客草稿，含旧版草稿。":"仅清空当前账号的草稿。";
            tv.menu("确定清空" + names[i - 1] + "吗？", note+"清空后无法找回。", new String[]{"取消", "清空"}, 0, sure -> {
                if (sure == 1) {
                    if (i == 4) {
                        if(uid!=Account.localOwner()) {
                            tv.note("账号已变化，未清空");
                            again.run();
                            return;
                        }
                        prefs.clearDrafts(new DraftScope(uid));
                    }
                    else prefs.clear(groups[i - 1]);
                    tv.note("已清空" + names[i - 1]);
                }
                again.run();
            }, again);
        }, back);
    }

    @Override protected void onResume() {
        super.onResume();
        feature.resume();
        boolean redraw = grid.resume();
        if (current.local()) refresh();
        else if (redraw) bind();
        if(resumeAfterPlayback!=null) {
            Runnable restore=resumeAfterPlayback;
            resumeAfterPlayback=null;
            restore.run();
        }
    }

    @Override protected void onStop() {
        historyMenu.cancel();
        account.close();
        grid.pause(prefs.memory <= 32);
        feature.pause(prefs.memory <= 32);
        super.onStop();
    }

    @Override public void onTrimMemory(int level) {
        super.onTrimMemory(level);
        if (grid != null && level >= TRIM_MEMORY_RUNNING_LOW) {
            grid.covers.trim();
            feature.trim();
        }
    }

    @Override protected void onSaveInstanceState(Bundle out) {
        out.putInt("tab", current.type);
        if (!prefs.paused()) out.putString("query", shelves[SEARCH].query);
        super.onSaveInstanceState(out);
    }

    @Override public void onRequestPermissionsResult(int code, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(code, permissions, results);
        if (code == 242) updater.permissionResult();
        if(code==243 && pendingLog!=null) {
            Runnable back=pendingLog;
            pendingLog=null;
            if(results.length>0 && results[0]==android.content.pm.PackageManager.PERMISSION_GRANTED) exportLog(back);
            else { tv.note("未获得下载目录写入权限"); back.run(); }
        }
    }

    @Override protected void onDestroy() {
        destroyed = true;
        if(avatar!=null) avatar.close();
        if(profile!=null) profile.close();
        if(inbox!=null) inbox.close();
        stopVisibilityChecks();
        if(subscription!=null) subscription.close();
        updater.close();
        tv.close();
        cancelDetail();
        for (Shelf shelf : shelves) shelf.stop();
        if (grid != null) grid.covers.close();
        if (feature != null) feature.close();
        workers.shutdownNow();
        super.onDestroy();
    }
}
