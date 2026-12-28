package com.example.piliplus.tv.legacy;

import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;
import static com.example.piliplus.tv.legacy.CommentVisibility.*;
import static com.example.piliplus.tv.legacy.CommentVisibility.Match.*;

public class CommentVisibilityTest {
    @Test public void precisionAndOwnerChecks() throws Exception {
        JSONObject result=new JSONObject("{data:{rpid_str:'9007199254740993'}}");
        assertEquals(9007199254740993L,ReplyAction.sentId(result,1,2));
        result.getJSONObject("data").put("reply",new JSONObject("{mid:3,oid:1,type:1,rpid:12}"));
        assertEquals(0,ReplyAction.sentId(result,1,2));
        assertEquals(12,ReplyAction.sentId(result,1,3));
        assertEquals(0,ReplyAction.sentId(result,4,3));
    }
    @Test public void guestFirstAndSeparateOwner() {
        assertEquals(Result.PUBLIC,compare(true,(signed,p)->{assertFalse(signed);assertEquals(0,p);return FOUND;}));
        assertEquals(Result.DETAIL,compare(true,(signed,p)->p==0?UNKNOWN:FOUND));
        assertEquals(Result.PUBLIC,compare(false,(signed,p)->p==1?MORE:FOUND));
        assertEquals(Result.OWNER,compare(false,(signed,p)->signed?FOUND:ABSENT));
        assertEquals(Result.MISSING,compare(false,(signed,p)->ABSENT));
        assertEquals(Result.UNKNOWN,compare(false,(signed,p)->{assertFalse(signed);return UNKNOWN;}));
        assertEquals(Result.UNKNOWN,compare(false,(signed,p)->{throw new java.io.IOException();}));
        int[] calls={0};
        assertEquals(Result.PARTIAL,compare(false,(signed,p)->{assertFalse(signed);calls[0]++;return MORE;}));
        assertEquals(5,calls[0]);
    }
    @Test public void missingOrMalformedPagesDoNotMeanHidden() throws Exception {
        JSONObject result=new JSONObject("{code:0,data:{root:{rpid:5},page:{num:1,size:2,count:3},replies:[{rpid:7},{rpid:8}]}}");
        assertEquals(FOUND,parse(result,5,5,1));
        assertEquals(FOUND,parse(result,5,8,1));
        assertEquals(UNKNOWN,parse(result,6,8,1));
        assertEquals(MORE,parse(result,5,9,1));
        assertEquals(UNKNOWN,parse(result,5,9,2));
        result.getJSONObject("data").getJSONObject("page").put("count",2);
        assertEquals(ABSENT,parse(result,5,9,1));
        assertEquals(ABSENT,parse(new JSONObject("{code:12022}"),5,5,1));
        assertEquals(UNKNOWN,parse(new JSONObject("{code:-412}"),5,5,1));
        assertEquals(UNKNOWN,parse(new JSONObject("{code:0,data:{}}"),5,9,1));
    }
}
