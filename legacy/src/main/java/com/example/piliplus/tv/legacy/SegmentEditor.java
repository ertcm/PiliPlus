package com.example.piliplus.tv.legacy;

import android.app.Activity;

import java.util.List;
import java.util.concurrent.Executor;

import okhttp3.Request;

/** Captures the playhead on opening the menu, not after navigating a long list. */
final class SegmentEditor {
    interface Preview { void play(SegmentDraft draft, boolean effect, Runnable back); }
    private final Activity host;
    private final Tv tv;
    private final Preferences prefs;
    private final Executor worker;
    private final Video video;
    private final Runnable reload;
    private final Preview preview;
    private final List<SegmentDraft> drafts;
    private final int duration;
    private final long owner;
    private final DraftScope scope;

    private final CommunityEndpoint server;
    boolean current() { return !closed && owner==Account.localOwner() && server.base.equals(prefs.communityService().base); }
    private Community pending;
    private SegmentDraft recording;
    private boolean closed;
    private Runnable listParent;

    SegmentEditor(Activity host, Tv tv, Preferences prefs, Executor worker, Video video, int duration,
                  Runnable reload, Preview preview, long owner) {
        this.host = host;
        this.tv = tv;
        this.prefs = prefs;
        this.server=prefs.communityService();
        this.worker = worker;
        this.video = video;
        this.duration = duration;
        this.reload = reload;
        this.preview = preview;
        this.owner=owner;
        scope=new DraftScope(owner);
        drafts = prefs.drafts(scope, video);
    }

    void close() {
        closed = true;
        listParent = null;
        if (pending != null) pending.net.cancel();
        pending = null;
    }

    private boolean available() {
        if (!current() || !prefs.sponsor()) return false;
        if (pending == null) return true;
        tv.note("正在提交，请稍候");
        return false;
    }

    private SegmentDraft incomplete() {
        if (drafts.isEmpty()) return null;
        SegmentDraft last = drafts.get(drafts.size() - 1);
        return last.interval() && last.end == last.start ? last : null;
    }

    // An unfinished draft from an earlier session must not disable skipping.
    boolean recording() {
        return current() && recording != null && recording == incomplete();
    }

    String marker(int at) {
        return (incomplete() == null ? "标记起点" : "标记终点") + "    " + SegmentDraft.time(at);
    }

    String listLabel() { return "片段草稿    " + drafts.size() + "    ·    编辑与提交"; }

    private SegmentDraft create(int at) {
        if (drafts.size() >= SegmentDraft.MAX) {
            tv.note("本分 P 草稿已满，请先整理已有草稿");
            return null;
        }
        SegmentDraft draft = new SegmentDraft(at);
        drafts.add(draft);
        if (prefs.saveDrafts(scope, video, drafts)) {
            recording = draft;
            return draft;
        }
        drafts.remove(draft);
        tv.note("草稿箱已满，请先整理其他视频的草稿");
        return null;
    }

    void mark(int at) {
        if (!available()) return;
        listParent = null;
        SegmentDraft draft = incomplete();
        if (draft == null) {
            if (create(at) != null) tv.note("已保存起点，再进空降助手标记终点");
        } else if (at <= draft.start) {
            tv.note("终点须晚于 " + SegmentDraft.time(draft.start));
        } else {
            recording = null;
            draft.set(false, at, duration);
            prefs.saveDrafts(scope, video, drafts);
            edit(draft, at, 0);
        }
    }

    void list(int at, Runnable back) {
        listParent = back;
        list(at, 0);
    }

    private void list(int at, int selected) {
        if (!available()) return;
        String[] items = new String[drafts.size() + 1];
        for (int i = 0; i < drafts.size(); i++) items[i] = drafts.get(i).label();
        items[drafts.size()] = "新增草稿    " + SegmentDraft.time(at);
        tv.menu("片段草稿 · P" + video.page, "草稿保存在本机"+(owner==0?"游客区":"当前账号下")+"。可调整时间、预览或提交。",
                items, selected, i -> {
                    if (!available()) return;
                    SegmentDraft draft = i == drafts.size() ? create(at) : drafts.get(i);
                    if (draft != null) edit(draft, at, 0);
                    else list(at, i);
                }, listParent);
    }

    private void edit(SegmentDraft draft, int at, int selected) {
        if (!available()) return;
        boolean range = draft.interval();
        boolean full = draft.action == SegmentDraft.FULL;
        String[] options = {
            "片段分类    " + SponsorBlock.LABELS[draft.category],
            "处理方式    " + SegmentDraft.LABELS[draft.action],
            full ? "起点    全片标记" : "调整起点    " + SegmentDraft.time(draft.start),
            range ? "调整终点    " + SegmentDraft.time(draft.end) : "终点    无需标记",
            "预览片段", "提交片段", "删除草稿", "返回草稿箱"
        };
        tv.menu("片段草稿 · P" + video.page, draft.label(), options, selected, i -> {
            if (!available()) return;
            Runnable back = () -> edit(draft, at, i);
            if (i == 0) {
                tv.menu("片段分类", "", SponsorBlock.LABELS, draft.category, n -> {
                    draft.classify(n);
                    saveAndEdit(draft, at, i);
                }, back);
            } else if (i == 1) {
                int[] actions = draft.allowed();
                String[] labels = new String[actions.length];
                int active = 0;
                for (int j = 0; j < labels.length; j++) {
                    labels[j] = SegmentDraft.LABELS[actions[j]];
                    if (draft.action == actions[j]) active = j;
                }
                tv.menu("处理方式", SponsorBlock.LABELS[draft.category], labels, active, n -> {
                    draft.action = actions[n];
                    saveAndEdit(draft, at, i);
                }, back);
            } else if (i == 2 || i == 3) {
                if (full || (i == 3 && !range)) {
                    tv.note("此类型无需标记该时间");
                    edit(draft, at, i);
                    return;
                }
                adjust(draft, at, i == 2);
            } else if (i == 4) {
                if (draft.start >= duration && !full) {
                    tv.note("起点超出视频长度");
                    back.run();
                } else if (draft.interval() && draft.issue(duration) == null) {
                    tv.menu("预览片段", draft.label() + "\n预览期间不执行其他空降片段，按确定或返回结束。",
                            new String[]{"观看原片段", "预览" + SegmentDraft.LABELS[draft.action] + "效果", "返回编辑"},
                            0, choice -> {
                                if (choice == 2) back.run();
                                else preview.play(draft, choice == 1, back);
                            }, back);
                } else preview.play(draft, false, back);
            } else if (i == 5) {
                String problem = draft.issue(duration);
                if (problem != null) {
                    tv.note(problem);
                    edit(draft, at, 3);
                    return;
                }
                tv.menu("向社区提交片段？", video.bvid + " · P" + video.page + "    " + draft.label() +
                                "\n发送给 "+server.name+"，附带空降助手用户 ID。",
                        new String[]{"取消", "确认提交"}, 0, which -> {
                            if (which == 1) send(draft, null, -1);
                            else back.run();
                        }, back);
            } else if (i == 6) {
                tv.menu("确定删除草稿？", draft.label(), new String[]{"取消", "删除"}, 0, n -> {
                    if (n == 1 && available()) {
                        int index = drafts.indexOf(draft);
                        drafts.remove(draft);
                        prefs.saveDrafts(scope, video, drafts);
                        list(at, Math.min(index, Math.max(0, drafts.size() - 1)));
                    } else back.run();
                }, back);
            } else list(at, drafts.indexOf(draft));
        }, () -> list(at, drafts.indexOf(draft)));
    }

    private void saveAndEdit(SegmentDraft draft, int at, int selected) {
        if (!current()) return;
        if (recording == draft && draft != incomplete()) recording = null;
        prefs.saveDrafts(scope, video, drafts);
        edit(draft, at, selected);
    }

    private void adjust(SegmentDraft draft, int at, boolean first) {
        int current = first ? draft.start : draft.end;
        int[] delta = {0, -100, 100, -1000, 1000, -5000, 5000};
        tv.menu(first ? "调整起点" : "调整终点", draft.label(), new String[]{
                "使用打开菜单时的进度    " + SegmentDraft.time(at), "提前 0.1 秒", "推后 0.1 秒",
                "提前 1 秒", "推后 1 秒", "提前 5 秒", "推后 5 秒", first ? "视频开头" : "视频结尾"},
                0, i -> {
                    long value = i == 0 ? at : i == 7 ? (first ? 0 : duration) : current + (long) delta[i];
                    draft.set(first, value, duration);
                    saveAndEdit(draft, at, first ? 2 : 3);
                }, () -> edit(draft, at, first ? 2 : 3));
    }

    void vote(SponsorBlock.Segment mark, int type, Runnable back) {
        if (!available() || !Community.canVote(mark.id)) return;
        String choice = type == 1 ? "赞成票" : "反对票";
        tv.menu("投" + choice + "？", mark.name() + "    " + SegmentDraft.time(mark.start) +
                        "\n向 "+server.name+" 发送片段编号、投票和空降助手用户 ID。",
                new String[]{"取消", "确认投" + choice}, 0, i -> {
                    if (i == 1) send(null, mark.id, type);
                    else back.run();
                }, back);
    }

    void sync(Runnable back) {
        if(!available()) return;
        android.widget.EditText input=new android.widget.EditText(host);
        input.setSingleLine();
        input.setInputType(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_URI);
        input.setHint("YouTube 视频 ID 或链接");
        input.setFilters(new android.text.InputFilter[]{new android.text.InputFilter.LengthFilter(512)});
        android.app.AlertDialog box=new android.app.AlertDialog.Builder(host).setTitle("搬运视频同步")
                .setView(input).setNegativeButton("取消",(dialog,i)->back.run())
                .setPositiveButton("查询绑定",(dialog,i)->{
                    String id=Community.youtube(input.getText().toString());
                    if(id==null) { tv.note("请检查 YouTube 视频 ID 或链接"); back.run(); }
                    else transfer(id,false,back);
                }).create();
        box.setOnCancelListener(dialog->back.run());
        tv.show(box);
    }

    private void transfer(String id,boolean post,Runnable back) {
        if(!available()) return;
        Community task=pending=new Community(server);
        String user=post?prefs.communityUser(server):null;
        tv.note(post?"正在提交绑定…":"正在查询本分 P 的绑定…");
        worker.execute(()->{
            String result;
            try {
                result=post?task.send(task.bind(video.bvid,video.cid,duration,id,user)):task.lookup(video);
            } catch(Exception ignored) {
                result=post?"绑定未确认，请重新查询":null;
            }
            String value=result;
            host.runOnUiThread(()->{
                if(closed || pending!=task) return;
                pending=null;
                if(!current() || host.isFinishing() || !prefs.sponsor()) return;
                if(post) {
                    tv.note(value==null?"已绑定，正在刷新片段":value);
                    if(value==null) reload.run();
                } else if(!host.hasWindowFocus()) {
                    tv.note("请回到播放界面重新查询绑定");
                } else if(value==null || id.equals(value)) {
                    tv.note(value==null?"无法核对绑定，未提交":"已绑定该视频");
                    back.run();
                } else {
                    tv.menu("搬运视频同步 · P"+video.page,video.bvid+" · CID "+video.cid+
                            (value.isEmpty()?"":"\n当前绑定 "+value)+"\n将向 "+server.name+" 提交 "+id+
                            "、视频时长和空降助手用户 ID。",new String[]{"取消",value.isEmpty()?"确认绑定":"确认替换绑定"},
                            0,i->{ if(i==1) transfer(id,true,back); else back.run(); },back);
                }
            });
        });
    }

    private void send(SegmentDraft draft, String id, int type) {
        if (!available()) return;
        String user = prefs.communityUser(server);
        Community task = pending = new Community(server);
        tv.note("正在提交…");
        worker.execute(() -> {
            String problem;
            try {
                Request request = draft == null ? task.vote(id, type, user) :
                        task.submit(draft.submission(video, duration, user, BuildConfig.VERSION_NAME));
                problem = task.send(request);
            } catch (Exception ignored) {
                problem = "操作未确认，请先刷新片段核对";
            }
            String error = problem;
            host.runOnUiThread(() -> {
                if (pending != task || closed) return;
                pending = null;
                if (error != null) { tv.note(error); return; }
                if (draft == null) { tv.note("投票已提交"); return; }
                drafts.remove(draft);
                prefs.saveDrafts(scope, video, drafts);
                tv.note("片段已提交，正在重新查询");
                reload.run();
            });
        });
    }
}
