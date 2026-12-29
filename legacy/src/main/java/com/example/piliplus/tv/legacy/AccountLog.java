package com.example.piliplus.tv.legacy;

import org.json.JSONArray;
import org.json.JSONObject;
import java.util.ArrayList;
import java.util.List;

/** Read-only account entries live only for the lifetime of the dialog. */
final class AccountLog {
    static final String COIN="member/web/coin/log", EXP="member/web/exp/log";
    final String reason,time,delta;
    private AccountLog(String reason,String time,String delta) {
        this.reason=reason;
        this.time=time;
        this.delta=delta;
    }

    static String path(boolean experience) {
        return (experience?EXP:COIN)+"?jsonp=jsonp&web_location=333.33";
    }

    static List<AccountLog> parse(JSONObject data) throws Transport.Failure {
        JSONArray list=data.optJSONArray("list");
        List<AccountLog> result=new ArrayList<>();
        if(list==null) {
            if(data.isNull("list") && data.has("list")) return result;
            throw new Transport.Failure("记录格式异常，请稍后重试");
        }
        for(int i=0;i<list.length() && result.size()<500;i++) {
            JSONObject row=list.optJSONObject(i);
            if(row==null || !(row.opt("delta") instanceof Number) ||
                    !(row.opt("time") instanceof String) || !(row.opt("reason") instanceof String)) continue;
            double n=row.optDouble("delta");
            if(Double.isNaN(n) || Double.isInfinite(n)) continue;
            String value=row.opt("delta").toString();
            String reason=row.optString("reason").trim(),time=Video.clean(row.optString("time"));
            if(reason.isEmpty() || time.isEmpty() || value.length()>32) continue;
            result.add(new AccountLog(reason,time,(n>0?"+":"")+value));
        }
        if(result.isEmpty() && list.length()>0) throw new Transport.Failure("未能读取记录内容");
        return result;
    }

    String label() { return delta+"    "+time+"    "+Video.clean(reason); }
}
