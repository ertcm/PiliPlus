package com.example.piliplus.tv.legacy;

import okhttp3.*;
import java.io.IOException;
import javax.crypto.*;
import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;

public class ReplyActionTest {
    @Test public void mentionPayload() throws Exception {
        java.util.Map<String,Long> names=java.util.Collections.singletonMap("测试+",5012345678L);
        Request add=ReplyAction.build(login(),ReplyAction.Kind.ADD,99,111,post(12),"回复 @测试+ ",names);
        assertEquals(5012345678L,new JSONObject(field(add,"at_name_to_mid")).getLong("测试+"));
        assertEquals("回复 @测试+",field(add,"message"));
        assertThrows(IOException.class,()->ReplyAction.build(login(),ReplyAction.Kind.ADD,99,0,null,"已删除",names));
    }

    @Test public void exactMentionOnly() {
        assertTrue(ReplyMention.intact("给@测试+ 留言",1,5,"测试+"));
        assertTrue(ReplyMention.intact("@测试+",0,4,"测试+"));
        assertFalse(ReplyMention.intact("@测试+1",0,4,"测试+"));
        assertFalse(ReplyMention.intact("@测试-",0,4,"测试+"));
        assertFalse(ReplyMention.intact("",-1,-1,"测试+"));
    }

    @Test public void episodeTripleUsesEpisodeId() throws Exception {
        Account.Login who=login();
        Request read=EpisodeAction.build(who,4567891234L,1234,false);
        assertEquals("https://api.bilibili.com/pgc/season/episode/community?ep_id=4567891234",read.url().toString());
        assertFalse(read.header("Cookie").contains("bili_jct"));
        Request send=EpisodeAction.build(who,4567891234L,1234,true);
        assertEquals("https://api.bilibili.com/pgc/season/episode/like/triple",send.url().toString());
        assertEquals("https://www.bilibili.com/bangumi/play/ss1234",send.header("Referer"));
        assertEquals("4567891234",field(send,"ep_id"));
        assertEquals(who.csrf,field(send,"csrf"));
        assertThrows(IOException.class,()->EpisodeAction.build(who,0,1234,true));
        assertThrows(IOException.class,()->EpisodeAction.build(null,123,1234,true));
    }

    @Test public void episodeState() throws Exception {
        JSONObject data=new JSONObject().put("like",1).put("favorite",1).put("coin_number",1);
        assertTrue(new EpisodeAction(data).complete());
        assertFalse(EpisodeAction.confirmed(data));
        assertTrue(EpisodeAction.confirmed(data.put("coin",1)));
        assertFalse(EpisodeAction.confirmed(data.put("like",0)));
        assertFalse(EpisodeAction.confirmed(data.put("like",1).put("coin_number",0)));
        assertThrows(IOException.class,()->new EpisodeAction(data.put("coin_number",0.5)));
        assertThrows(IOException.class,()->new EpisodeAction(new JSONObject()));
    }

    @Test public void reportReply() throws Exception {
        Account.Login who=login();
        Report reply=new Report(Report.Kind.COMMENT,456,98,"123456789012","text");
        Request req=reply.build(who,-1,6," 说明 ");
        assertEquals("123456789012",field(req,"rpid"));
        assertEquals("98",field(req,"oid"));
        assertEquals("false",field(req,"add_blacklist"));
        assertEquals("22",field(req,"reason"));
        assertEquals(" 说明 ",field(req,"content"));
        assertThrows(IOException.class,()->reply.build(who,-1,6," "));
        assertThrows(IOException.class,()->reply.build(who,-1,17,""));
        assertFalse(reply.accepted(new JSONObject()));
        assertTrue(reply.accepted(new JSONObject().put("code",0)));
    }

    @Test public void reportSpace() throws Exception {
        Account.Login who=login();
        Report dynamic=new Report(Report.Kind.DYNAMIC,456,0,"98765432101234567890","text");
        Request req=dynamic.build(who,-1,0,"");
        assertEquals("4",field(req,"reason_type"));
        assertEquals("98765432101234567890",field(req,"dynamic_id"));
        assertEquals("456",field(req,"accused_uid"));
        assertEquals(who.csrf,req.url().queryParameter("csrf"));
        Report member=new Report(Report.Kind.MEMBER,456,0,"","user");
        Request user=member.build(who,2,5,"");
        assertEquals("https://space.bilibili.com/ajax/report/add",user.url().toString());
        assertEquals("3",field(user,"reason"));
        assertEquals("6",field(user,"reason_v2"));
        assertFalse(member.accepted(new JSONObject().put("code",0)));
        assertTrue(member.accepted(new JSONObject().put("status",true)));
        assertThrows(IOException.class,()->new Report(Report.Kind.MEMBER,who.uid,0,"","self").build(who,0,0,""));
        assertEquals("https://www.bilibili.com/appeal/?avid=456",Report.appeal(456));
    }

    private Account.Login login() throws Exception {
        String tail="; Path=/; Domain=.bilibili.com; Secure; Max-Age=3600";
        return Account.parseLogin(Headers.of("Set-Cookie","SESSDATA=fixtureonly"+tail,
                "Set-Cookie","bili_jct=1234567890abcdef1234567890abcdef"+tail,
                "Set-Cookie","DedeUserID=12345"+tail),HttpUrl.get("https://passport.bilibili.com/x/passport-login/web/qrcode/poll"));
    }

    @Test public void guestCheckStripsAccountAndPrivateListsGetSession() throws Exception {
        Account.Login user=login();
        for(int page=0;page<=5;page++) {
            Request req=CommentVisibility.build(user,20,15,false,page);
            assertNull(req.header("Cookie"));
            assertNull(req.url().queryParameter("csrf"));
            assertEquals("GET",req.method());
        }
        assertEquals("SESSDATA="+user.session.value(),CommentVisibility.build(user,20,15,true,1).header("Cookie"));
        for(String path:new String[]{"/x/v2/history/toview/web","/x/space/bangumi/follow/list"}) {
            assertTrue(Account.accepts(HttpUrl.get("https://api.bilibili.com"+path+"?pn=1")));
            assertFalse(Account.accepts(HttpUrl.get("https://api.bilibili.com"+path+"/other")));
            assertFalse(Account.accepts(HttpUrl.get("https://other.bilibili.com"+path)));
        }
    }

    @Test public void subscriptionRequestsSeparateFolderAndSeason() throws Exception {
        Account.Login user=login();
        Request add=Subscriptions.build(user,33,false,false);
        Request remove=Subscriptions.build(user,33,true,false);
        Request folder=Subscriptions.build(user,33,true,true);
        assertEquals("/x/v3/fav/season/fav",add.url().encodedPath());
        assertEquals("/x/v3/fav/season/unfav",remove.url().encodedPath());
        assertEquals("/x/v3/fav/folder/unfav",folder.url().encodedPath());
        assertEquals("media_id",((FormBody)folder.body()).name(1));
        for(Request request:new Request[]{add,remove}) {
            FormBody body=(FormBody)request.body();
            assertEquals(user.csrf,body.value(0));
            assertEquals("web",body.value(1));
            assertEquals("season_id",body.name(2));
            assertEquals("33",body.value(2));
            assertNull(request.url().query());
        }
        assertThrows(IOException.class,()->Subscriptions.build(user,0,false,false));
        assertThrows(IOException.class,()->Subscriptions.build(user,33,false,true));
        assertThrows(IOException.class,()->Subscriptions.state(new JSONObject("{favorite:true}")));
        assertThrows(IOException.class,()->Subscriptions.state(new JSONObject("{season_fav:1}")));
        assertFalse(Subscriptions.state(new JSONObject("{season_fav:false}")));
        assertTrue(Subscriptions.state(new JSONObject("{season_fav:true}")));
    }

    @Test public void subscriptionIdAndPageValidation() throws Exception {
        assertEquals(0,Subscriptions.seasonId(new JSONObject("{season_id:33,ugc_season:{id:44}}")));
        assertEquals(33,Subscriptions.seasonId(new JSONObject("{ugc_season:{id:33}}")));
        JSONObject data=new JSONObject("{list:[{id:12,type:21,title:'a'},{id:12,type:11,title:'b'},"+
                "{id:12,type:21,title:'dupe'},{id:99,type:3,title:'other'}],has_more:true}");
        Subscriptions page=new Subscriptions(data,1);
        assertTrue(page.more);
        assertEquals(2,page.items.size());
        assertFalse(page.items.get(0).folder);
        assertTrue(page.items.get(1).folder);
        JSONObject contents=new JSONObject("{info:{media_count:21},medias:[{id:1,bvid:'BV1234567890'},"+
                "{id:1,bvid:'BV1234567890'},{id:2,bvid:'bad'}]}");
        Subscriptions.Contents first=new Subscriptions.Contents(page.items.get(0),contents,1);
        assertEquals(1,first.videos.size());
        assertTrue(first.more);
        assertFalse(new Subscriptions.Contents(page.items.get(0),contents,2).more);
    }

    @Test public void heartbeatUsesCapturedPartAndSeries() throws Exception {
        Account.Login who=login();
        JSONObject raw=new JSONObject().put("bvid","BV1234567890").put("cid",9123456789L);
        Video ugc=Video.parse(raw);
        Request req=ProgressSync.request(who,ugc,19);
        assertEquals("POST",req.method());
        assertEquals("https://api.bilibili.com/x/click-interface/web/heartbeat",req.url().toString());
        FormBody form=(FormBody)req.body();
        assertEquals("9123456789",form.value(1));
        assertEquals("3",form.value(2));
        assertEquals("played_time",form.name(3));
        assertEquals("19",form.value(3));
        assertEquals(who.csrf,form.value(4));
        assertEquals(5,form.size());
        assertThrows(IOException.class,()->ProgressSync.request(who,ugc,0));
        assertThrows(IOException.class,()->ProgressSync.request(who,ugc,-2));
        assertThrows(IOException.class,()->ProgressSync.request(null,ugc,1));
        raw.put("episodeId",45);
        assertThrows(IOException.class,()->ProgressSync.request(who,Video.parse(raw),10));
        raw.put("seasonId",32);
        FormBody pgc=(FormBody)ProgressSync.request(who,Video.parse(raw),-1).body();
        assertEquals("4",pgc.value(2));
        assertEquals("-1",pgc.value(3));
        assertEquals("epid",pgc.name(5));
        assertEquals("45",pgc.value(5));
        assertEquals("sid",pgc.name(6));
        assertEquals("32",pgc.value(6));
    }

    @Test public void cloudHistoryFormsCannotConfuseClearAndDelete() throws Exception {
        Account.Login user=login();
        java.util.Set<String> none=java.util.Collections.emptySet();
        java.util.Set<String> selected=new java.util.LinkedHashSet<>(java.util.Arrays.asList("archive_91","archive_9999999999"));
        for(CloudHistory.Action action:CloudHistory.Action.values()) {
            boolean remove=action==CloudHistory.Action.REMOVE;
            Request request=CloudHistory.write(user,action,remove?selected:none);
            assertEquals("POST",request.method());
            assertNull(request.url().query());
            FormBody form=(FormBody)request.body();
            assertEquals(user.csrf,form.value(1));
            String path=request.url().encodedPath();
            if(remove) {
                assertEquals("/x/v2/history/delete",path);
                assertEquals("kid",form.name(2));
                assertEquals("archive_91,archive_9999999999",form.value(2));
            } else if(action==CloudHistory.Action.CLEAR) {
                assertEquals("/x/v2/history/clear",path);
                assertEquals(2,form.size());
            } else {
                assertEquals("/x/v2/history/shadow/set",path);
                assertEquals("switch",form.name(2));
                assertEquals(action==CloudHistory.Action.PAUSE?"true":"false",form.value(2));
            }
            assertThrows(IOException.class,()->CloudHistory.write(user,action,remove?none:selected));
        }
        assertThrows(IOException.class,()->CloudHistory.write(user,CloudHistory.Action.REMOVE,java.util.Collections.singleton("archive_-1")));
        assertThrows(IOException.class,()->CloudHistory.write(null,CloudHistory.Action.CLEAR,none));
        assertThrows(IOException.class,()->CloudHistory.write(user,CloudHistory.Action.REMOVE,
                java.util.Collections.singleton("archive_1,live_2")));
        FormBody mixed=(FormBody)CloudHistory.write(user,CloudHistory.Action.REMOVE,
                new java.util.LinkedHashSet<>(java.util.Arrays.asList("live_1","article-list_1","pgc_1"))).body();
        assertEquals("live_1,article-list_1,pgc_1",mixed.value(2));
    }

    @Test public void seriesLibraryFiltersDuplicatesAndDisplaysProgress() throws Exception {
        JSONObject row=new JSONObject().put("season_id",78).put("title","title").put("progress","EP3");
        JSONObject data=new JSONObject().put("total",16).put("list",new org.json.JSONArray()
                .put(row).put(row).put(new JSONObject()));
        SeriesStatus.Page first=new SeriesStatus.Page(data,1);
        assertTrue(first.more);
        assertEquals(1,first.slots.size());
        assertTrue(first.slots.get(0).caption.contains("EP3"));
        assertEquals(78,first.slots.get(0).season);
        assertFalse(new SeriesStatus.Page(data,2).more);
        assertFalse(new SeriesStatus.Page(new JSONObject(),1).more);
    }

    @Test public void seriesRejectsMissingOrAmbiguousState() throws Exception {
        assertThrows(IOException.class,()->new SeriesStatus(null));
        for(Object raw:new Object[]{1.5,2,true,"unknown",JSONObject.NULL})
            assertThrows(IOException.class,()->new SeriesStatus(new JSONObject().put("follow",raw)));
        SeriesStatus state=new SeriesStatus(new JSONObject().put("follow","1").put("follow_status",99));
        assertTrue(state.followed);
        assertEquals(0,state.status);
        assertThrows(IOException.class,()->state.change(login(),33,0));
    }

    @Test public void seriesWritesSeparateConfirmedActions() throws Exception {
        Account.Login user=login();
        SeriesStatus absent=new SeriesStatus(new JSONObject().put("follow",0).put("follow_status",3));
        assertFalse(absent.followed);
        assertEquals(0,absent.status);
        assertThrows(IOException.class,()->absent.change(user,33,4));
        assertThrows(IOException.class,()->absent.change(user,0,0));
        SeriesStatus current=new SeriesStatus(new JSONObject().put("follow",1).put("follow_status","2"));
        assertThrows(IOException.class,()->current.change(user,33,2));
        for(int action=0;action<=4;action++) {
            SeriesStatus state=action==0?absent:action==2?
                    new SeriesStatus(new JSONObject().put("follow",1).put("follow_status",1)):current;
            Request req=state.change(user,33,action);
            assertEquals("POST",req.method());
            assertEquals("/pgc/web/follow/"+(action==0?"add":action==4?"del":"status/update"),req.url().encodedPath());
            assertNull(req.url().query());
            FormBody body=(FormBody)req.body();
            assertEquals("33",body.value(0));
            assertEquals(user.csrf,body.value(1));
            if(action==0 || action==4) assertEquals(2,body.size());
            else assertEquals(String.valueOf(action),body.value(2));
        }
    }

    @Test public void watchLaterMatchesMobileForms() throws Exception {
        Account.Login user=login();
        for(boolean add:new boolean[]{true,false}) {
            Request request=CloudFavorites.laterRequest(user,42,add);
            assertEquals("/x/v2/history/toview/"+(add?"add":"v2/dels"),request.url().encodedPath());
            assertNull(request.url().query());
            FormBody body=(FormBody)request.body();
            assertEquals(add?"aid":"resources",body.name(0));
            assertEquals("42",body.value(0));
            assertEquals(user.csrf,body.value(1));
        }
        assertThrows(IOException.class,()->CloudFavorites.laterRequest(user,0,true));
    }

    @Test public void watchLaterProgressAndPagination() throws Exception {
        JSONObject item=new JSONObject().put("aid",42).put("cid",9).put("bvid","BV17B2jz5EYC")
                .put("duration",320).put("progress",45);
        JSONObject data=new JSONObject().put("count",23).put("list",new org.json.JSONArray().put(item).put(item));
        CloudFavorites page=new CloudFavorites(data,1);
        assertEquals(1,page.videos.size());
        assertEquals(45000,page.videos.get(0).position);
        assertTrue(page.more);
        item.put("progress",-1);
        assertFalse(new CloudFavorites(data,2).more);
        assertEquals(0,new CloudFavorites(data,2).videos.get(0).position);
        item.put("is_pgc",true);
        assertTrue(new CloudFavorites(data,1).videos.isEmpty());
    }

    @Test public void coinsOnlyLikeWhenRequestedAndTripleRequiresAllThreeResults() throws Exception {
        Account.Login user=login();
        for(VideoAction.Kind kind:new VideoAction.Kind[]{VideoAction.Kind.ONE,VideoAction.Kind.TWO}) {
            assertEquals("1",field(VideoAction.build(user,123,kind,true),"select_like"));
            assertEquals("0",field(VideoAction.build(user,123,kind),"select_like"));
        }
        assertThrows(IllegalArgumentException.class,()->VideoAction.build(user,123,VideoAction.Kind.TRIPLE,true));
        assertFalse(VideoAction.complete(null));
        JSONObject data=new JSONObject().put("like",true).put("coin",true);
        assertFalse(VideoAction.complete(data));
        assertFalse(VideoAction.complete(data.put("fav","true")));
        assertTrue(VideoAction.complete(data.put("fav",true)));
    }

    @Test public void videoActionsUseExplicitSeparatePosts() throws Exception {
        Account.Login who=login();
        assertEquals("GET",VideoAction.build(who,123,null).method());
        for(VideoAction.Kind kind:VideoAction.Kind.values()) {
            Request req=VideoAction.build(who,123,kind);
            assertEquals("POST",req.method());
            assertEquals("123",field(req,"aid"));
            assertEquals(who.csrf,field(req,"csrf"));
            assertFalse(req.url().toString().contains(who.csrf));
            if(kind==VideoAction.Kind.TWO) {
                assertEquals("2",field(req,"multiply"));
                assertEquals("0",field(req,"select_like"));
            }
            if(kind==VideoAction.Kind.UNLIKE) assertEquals("2",field(req,"like"));
            if(kind==VideoAction.Kind.TRIPLE) assertTrue(req.url().encodedPath().endsWith("/like/triple"));
        }
        assertThrows(IOException.class,()->VideoAction.build(null,123,VideoAction.Kind.ONE));
        assertThrows(IOException.class,()->VideoAction.build(who,0,VideoAction.Kind.TRIPLE));
    }

    @Test public void restrictCoinsAndRejectUnknownState() throws Exception {
        JSONObject data=new JSONObject().put("like",true).put("favorite",true).put("coin",1);
        VideoAction state=new VideoAction(data);
        assertTrue(state.allowed(VideoAction.Kind.UNLIKE,0));
        assertFalse(state.allowed(VideoAction.Kind.LIKE,2));
        assertTrue(state.allowed(VideoAction.Kind.ONE,2));
        assertFalse(state.allowed(VideoAction.Kind.TWO,2));
        assertFalse(state.allowed(VideoAction.Kind.ONE,1));
        assertFalse(state.allowed(VideoAction.Kind.TRIPLE,1));
        assertFalse(state.allowed(VideoAction.Kind.TRIPLE,0));
        assertThrows(IOException.class,()->new VideoAction(data.put("coin",-1)));
        assertThrows(IOException.class,()->new VideoAction(new JSONObject()));
    }

    @Test public void partialTripleIsNotReportedAsSuccess() throws Exception {
        JSONObject data=new JSONObject().put("like",true).put("coin",true).put("fav",false);
        assertTrue(VideoAction.result(VideoAction.Kind.TRIPLE,data).contains("部分"));
        assertTrue(VideoAction.result(VideoAction.Kind.TRIPLE,data.put("fav",true).put("multiply",2)).contains("2 枚"));
    }

    private ReplyPage.Post post(long uid) throws Exception {
        return new ReplyPage.Post(new JSONObject().put("rpid",765432123456L).put("mid",uid),false);
    }

    private String field(Request req,String name) {
        FormBody form=(FormBody)req.body();
        for(int i=0;i<form.size();i++) if(form.name(i).equals(name)) return form.value(i);
        return null;
    }

    @Test public void favoritesOnlyChangeOneChosenFolder() throws Exception {
        Account.Login user=login();
        CloudFavorites.Folder add=new CloudFavorites.Folder(new JSONObject("{id:9876543210,fav_state:0}"));
        Request req=CloudFavorites.build(user,4321,add);
        assertEquals("POST",req.method());
        assertEquals("https://api.bilibili.com/x/v3/fav/resource/batch-deal",req.url().toString());
        assertEquals("4321:2",field(req,"resources"));
        assertEquals("9876543210",field(req,"add_media_ids"));
        assertEquals("",field(req,"del_media_ids"));
        assertEquals(user.csrf,field(req,"csrf"));
        CloudFavorites.Folder del=new CloudFavorites.Folder(new JSONObject("{id:78,fav_state:1}"));
        Request remove=CloudFavorites.build(user,4321,del);
        assertEquals("78",field(remove,"del_media_ids"));
        assertEquals("",field(remove,"add_media_ids"));
        assertThrows(IOException.class,()->CloudFavorites.build(user,0,add));
        assertThrows(IOException.class,()->CloudFavorites.build(null,1,add));
        assertThrows(IOException.class,()->CloudFavorites.build(user,1,
                new CloudFavorites.Folder(new JSONObject("{id:1}"))));
        assertFalse(Account.accepts(req.url()));
    }

    @Test public void favoritesExcludeOtherAccountsAndInvalidResources() throws Exception {
        org.json.JSONArray list=new org.json.JSONArray("[{id:1,mid:1,title:'我的'}, {id:2,mid:2,title:'其他'}, "+
                "{id:1,mid:1,title:'重复'},null,{}]");
        assertEquals(1,CloudFavorites.parseFolders(list,1).size());
        CloudFavorites page=new CloudFavorites(new JSONObject("{has_more:true,medias:["+
                "{type:2,id:1,bv_id:'BV1234567890',title:'<em>标题</em>',upper:{name:'作者'}},"+
                "{type:2,id:1,bvid:'BV1234567890'}, {type:2,attr:9,bvid:'BV9876543210'},"+
                "{type:12,bvid:'BV8888888888'}]}"));
        assertTrue(page.more);
        assertEquals(1,page.videos.size());
        assertEquals("标题",page.videos.get(0).title);
        assertEquals("作者",page.videos.get(0).author);
        assertFalse(new CloudFavorites(new JSONObject()).more);
    }

    @Test public void relationQueryAndExplicitWrites() throws Exception {
        Account.Login user=login();
        Request read=Relation.build(user,9876543210L,null);
        assertEquals("GET",read.method());
        assertEquals("https://api.bilibili.com/x/relation?fid=9876543210",read.url().toString());
        assertFalse(read.header("Cookie").contains("bili_jct"));
        Request add=Relation.build(user,9876543210L,Relation.NONE);
        assertEquals("POST",add.method());
        assertEquals("https://api.bilibili.com/x/relation/modify",add.url().toString());
        assertEquals("9876543210",field(add,"fid"));
        assertEquals("1",field(add,"act"));
        assertEquals("11",field(add,"re_src"));
        assertEquals(user.csrf,field(add,"csrf"));
        assertEquals("2",field(Relation.build(user,9,Relation.FOLLOWING),"act"));
        assertEquals("2",field(Relation.build(user,9,Relation.MUTUAL),"act"));
        assertThrows(IOException.class,()->Relation.build(user,user.uid,Relation.NONE));
        assertThrows(IOException.class,()->Relation.build(user,9,Relation.BLOCKED));
        assertThrows(IOException.class,()->Relation.build(user,9,Relation.PRIVATE));
        assertThrows(IOException.class,()->Relation.build(null,9,Relation.NONE));
        assertThrows(IOException.class,()->Relation.build(new Account.Login(user.session,"",user.uid,0),9,Relation.NONE));
    }
    @Test public void relationReadNeverGuessesMissingState() throws Exception {
        assertEquals(Relation.NONE,Relation.parse(new JSONObject("{attribute:0}")));
        assertEquals(Relation.FOLLOWING,Relation.parse(new JSONObject("{attribute:2}")));
        assertEquals(Relation.MUTUAL,Relation.parse(new JSONObject("{attribute:4}")));
        assertEquals(Relation.BLOCKED,Relation.parse(new JSONObject("{attribute:128}")));
        assertThrows(IOException.class,()->Relation.parse(new JSONObject()));
        assertThrows(IOException.class,()->Relation.parse(null));
        assertThrows(IOException.class,()->Relation.parse(new JSONObject("{attribute:123}")));
    }

    @Test public void nestedAndTopLevel() throws Exception {
        Account.Login user=login();
        Request nested=ReplyAction.build(user,ReplyAction.Kind.ADD,99,111,post(12),"你好 & +");
        assertEquals("POST",nested.method());
        assertEquals("https://api.bilibili.com/x/v2/reply/add",nested.url().toString());
        assertEquals("111",field(nested,"root"));
        assertEquals("765432123456",field(nested,"parent"));
        assertEquals("你好 & +",field(nested,"message"));
        assertEquals(user.csrf,field(nested,"csrf"));
        assertFalse(nested.header("Cookie").contains("DedeUserID"));
        Request top=ReplyAction.build(user,ReplyAction.Kind.ADD,99,0,null,"top");
        assertNull(field(top,"root"));
        assertNull(field(top,"parent"));
        assertThrows(IOException.class,()->ReplyAction.build(user,ReplyAction.Kind.ADD,99,0,null,"  "));
    }

    @Test public void actionScope() throws Exception {
        Account.Login user=login();
        assertThrows(IOException.class,()->ReplyAction.build(user,ReplyAction.Kind.DELETE,99,0,post(12),""));
        assertEquals("/x/v2/reply/del",ReplyAction.build(user,ReplyAction.Kind.DELETE,99,0,post(12345),"").url().encodedPath());
        assertEquals("0",field(ReplyAction.build(user,ReplyAction.Kind.UNLIKE,99,0,post(12),""),"action"));
        assertEquals("1",field(ReplyAction.build(user,ReplyAction.Kind.LIKE,99,0,post(12),""),"action"));
        Account.Login expired=new Account.Login(user.session,user.csrf,12345,1);
        assertThrows(IOException.class,()->ReplyAction.build(expired,ReplyAction.Kind.LIKE,99,0,post(12),""));
    }

    @Test public void storedLogin() throws Exception {
        SecretKey key=KeyGenerator.getInstance("AES").generateKey();
        Account.Login who=login();
        Account.Login restored=SessionVault.unpack(key,SessionVault.pack(key,who),System.currentTimeMillis());
        assertTrue(restored.writable());
        assertEquals(12345,restored.uid);
        assertEquals(who.csrf,restored.csrf);
        assertFalse(SessionVault.unpack(key,SessionVault.seal(key,who.session),System.currentTimeMillis()).writable());
    }
}
