package com.example.piliplus.tv.legacy;

import java.net.InetSocketAddress;
import java.net.Proxy;
import okhttp3.HttpUrl;

final class ProxySettings {
    static final String[] MODES={"跟随系统","直接连接","自定义 HTTP 代理"};
    final int mode;
    final String address;
    final Proxy proxy;

    ProxySettings(int mode,String input) {
        this.mode=mode;
        if(mode==0 || mode==1) {
            proxy=mode==0?null:Proxy.NO_PROXY;
            address="";
            return;
        }
        if(mode!=2 || input==null) throw new IllegalArgumentException();
        String value=input.trim();
        if(value.startsWith("http://")) value=value.substring(7);
        if(value.length()>262 || !value.matches("(?:[a-zA-Z0-9.-]+|\\[[0-9a-fA-F:.]+\\]):[0-9]{1,5}"))
            throw new IllegalArgumentException();
        HttpUrl parsed=HttpUrl.parse("http://"+value);
        if(parsed==null || parsed.host().startsWith(".") || parsed.host().contains(".."))
            throw new IllegalArgumentException();
        String host=parsed.host();
        address=(host.contains(":")?"["+host+"]":host)+":"+parsed.port();
        proxy=new Proxy(Proxy.Type.HTTP,InetSocketAddress.createUnresolved(host,parsed.port()));
    }

    String label() { return mode==2?address:MODES[mode]; }
}
