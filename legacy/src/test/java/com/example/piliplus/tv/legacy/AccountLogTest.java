package com.example.piliplus.tv.legacy;

import java.util.List;
import okhttp3.HttpUrl;
import org.json.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class AccountLogTest {
    @Test public void onlyMatchExactPaths() {
        for(boolean experience:new boolean[]{false,true}) {
            String path="/x/"+AccountLog.path(experience);
            assertTrue(Account.accepts(HttpUrl.get("https://api.bilibili.com"+path)));
            assertFalse(Account.accepts(HttpUrl.get("https://www.bilibili.com"+path)));
            assertFalse(Account.accepts(HttpUrl.get("https://api.bilibili.com"+path.replace("/log","/logging"))));
            assertTrue(path.startsWith(experience?"/x/member/web/exp/log?":"/x/member/web/coin/log?"));
        }
    }

    @Test public void keepDecimalsAndNeverInventAccountActivity() throws Exception {
        JSONObject data=new JSONObject().put("list",new JSONArray().put(JSONObject.NULL)
                .put(new JSONObject().put("time","2026-01-05").put("reason","分享").put("delta",0.1))
                .put(new JSONObject().put("time","2026-01-06").put("reason","投币").put("delta",-2)));
        List<AccountLog> rows=AccountLog.parse(data);
        assertEquals(2,rows.size());
        assertEquals("+0.1",rows.get(0).delta);
        assertEquals("-2",rows.get(1).delta);
        assertTrue(AccountLog.parse(new JSONObject().put("list",JSONObject.NULL)).isEmpty());
        assertThrows(Transport.Failure.class,()->AccountLog.parse(new JSONObject()));
        assertThrows(Transport.Failure.class,()->AccountLog.parse(new JSONObject().put("list",new JSONArray().put(1))));
    }
}
