package com.example.piliplus.tv.legacy;

import okhttp3.HttpUrl;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class ArticleTest {
    @Test public void cvAndOpusAreDifferentIdentifiers() throws Exception {
        JSONObject row=new JSONObject().put("id",25).put("mid",10).put("title","text");
        SearchResults results=new SearchResults(new JSONObject().put("result",new JSONArray().put(row)),
                SearchResults.Type.ARTICLE,1);
        assertEquals(25,results.rows.get(0).id);
        HttpUrl base=HttpUrl.get("https://www.bilibili.com/read/cv25/");
        assertEquals("987654321012345678",Article.opusId(base,"/opus/987654321012345678?from=read"));
        for(String url:new String[]{"//other.example/opus/12","http://www.bilibili.com/opus/12",
                "/opus/0","/opus/12/foo","/read/cv25/","//user@www.bilibili.com/opus/123"})
            assertNull(Article.opusId(base,url));
    }
    @Test public void legacyHtmlKeepsOnlyTextAndTrustedImages() throws Exception {
        String html="<p>begin</p><script>ignored</script><iframe>ignored</iframe>"+
                "<img src='//bad.example/a.jpg'><img src='x' data-src='//i0.hdslb.com/example.jpg'><p>end</p>";
        ReplyPage.Post post=Article.parse(new JSONObject().put("content",html),"test");
        assertFalse(post.text.contains("ignored"));
        assertTrue(post.text.contains("begin"));
        assertTrue(post.text.contains("end"));
        assertEquals(1,post.images.size());
        assertEquals("https://i0.hdslb.com/example.jpg",post.images.get(0));
    }
    @Test public void editorOperationsRetainTextAndCard() throws Exception {
        JSONObject card=new JSONObject().put("url","//i0.hdslb.com/photo.jpg").put("alt","caption");
        JSONArray ops=new JSONArray().put(new JSONObject().put("insert","hello"))
                .put(new JSONObject().put("insert",new JSONObject().put("article-card",card)));
        ReplyPage.Post post=Article.parse(new JSONObject().put("ops",ops),"title");
        assertTrue(post.text.contains("hello"));
        assertTrue(post.text.contains("caption"));
        assertEquals(1,post.images.size());
        assertThrows(Transport.Failure.class,()->Article.parse(new JSONObject(),"test"));
    }
    @Test public void embeddedOpusParagraphs() throws Exception {
        JSONObject data=new JSONObject("{opus:{content:{paragraphs:[{text:{nodes:[{word:{words:'body'}}]}}]}}}");
        assertTrue(Article.parse(data,"title").text.contains("body"));
    }
}
