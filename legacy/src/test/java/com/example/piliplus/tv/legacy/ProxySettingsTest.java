package com.example.piliplus.tv.legacy;
import java.net.*;
import org.junit.Test;
import static org.junit.Assert.*;

public class ProxySettingsTest {
    @Test public void modes() {
        assertNull(new ProxySettings(0,"").proxy);
        assertSame(Proxy.NO_PROXY,new ProxySettings(1,"").proxy);
        ProxySettings p=new ProxySettings(2,"http://Example.org:7897");
        assertEquals("example.org:7897",p.address);
        assertEquals(Proxy.Type.HTTP,p.proxy.type());
        assertTrue(((InetSocketAddress)p.proxy.address()).isUnresolved());
        assertEquals("[::1]:8080",new ProxySettings(2,"[::1]:8080").address);
    }
    @Test public void invalidInputs() {
        for(String invalid:new String[]{"host","host:0","host:65536","user:password@host:80",
                "https://host:443","host:80/a","::1:80","host:123?x","host..bad:80","host:80#x"})
            assertThrows(IllegalArgumentException.class,()->new ProxySettings(2,invalid));
    }
}
