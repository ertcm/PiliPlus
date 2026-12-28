package com.example.piliplus.tv.legacy;

import android.annotation.TargetApi;
import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.io.IOException;
import java.security.KeyStore;
import java.util.Arrays;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import okhttp3.Cookie;

/** Accessed only by Account's serial worker on API 23+. */
@TargetApi(23)
final class SessionVault {
    private static final String ALIAS="legacy.bilibili.session.v1";
    private final SharedPreferences db;

    SessionVault(Context context) {
        db=context.getSharedPreferences("legacy-session",Context.MODE_PRIVATE);
    }

    private static KeyStore store() throws Exception {
        KeyStore ks=KeyStore.getInstance("AndroidKeyStore");
        ks.load(null);
        return ks;
    }

    private static SecretKey create() throws Exception {
        KeyGenerator g=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");
        g.init(new KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build());
        return g.generateKey();
    }

    static byte[] seal(SecretKey key,Cookie cookie) throws Exception {
        return pack(key,new Account.Login(cookie,"",0,0));
    }

    static byte[] pack(SecretKey key,Account.Login login) throws Exception {
        Cookie cookie=login.session;
        if (!cookie.persistent() || cookie.expiresAt()<=System.currentTimeMillis()) throw new IOException();
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE,key);
        byte[] iv=cipher.getIV();
        if(iv.length!=12) throw new IOException();
        String extra=login.writable() && login.until!=Long.MAX_VALUE ?
                "\n"+login.csrf+"\n"+login.uid+"\n"+login.until : "";
        if(!extra.isEmpty() && !login.access.isEmpty()) extra+="\n"+login.access;
        byte[] data=cipher.doFinal((cookie.expiresAt()+"\n"+cookie.value()+extra).getBytes("UTF-8"));
        byte[] result=Arrays.copyOf(iv,iv.length+data.length);
        System.arraycopy(data,0,result,iv.length,data.length);
        return result;
    }

    static Cookie unseal(SecretKey key,byte[] data,long now) throws Exception {
        return unpack(key,data,now).session;
    }

    static Account.Login unpack(SecretKey key,byte[] data,long now) throws Exception {
        if(key==null || data.length<29 || data.length>2500) throw new IOException();
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE,key,new GCMParameterSpec(128,data,0,12));
        String plain=new String(cipher.doFinal(data,12,data.length-12),"UTF-8");
        int end=plain.indexOf('\n');
        if(end<1) throw new IOException();
        long until=Long.parseLong(plain.substring(0,end));
        String[] fields=plain.substring(end+1).split("\\n",-1);
        String value=fields[0];
        if(until<=now || !Account.validValue(value)) throw new IOException();
        Cookie cookie=new Cookie.Builder().name("SESSDATA").value(value).expiresAt(until)
                .domain("bilibili.com").path("/").secure().httpOnly().build();
        if(fields.length==1) return new Account.Login(cookie,"",0,0);
        if((fields.length!=4 && fields.length!=5) || !fields[1].matches("[a-fA-F0-9]{32}")) throw new IOException();
        String access=fields.length==5?fields[4]:"";
        if(fields.length==5 && !access.matches("[a-zA-Z0-9_-]{16,256}")) throw new IOException();
        return new Account.Login(cookie,fields[1],Long.parseLong(fields[2]),Long.parseLong(fields[3]),access);
    }

    Account.Login read() throws Exception {
        String encoded=db.getString("v1",null);
        if(encoded==null) return null;
        if(encoded.length()>3000) throw new IOException();
        return unpack((SecretKey)store().getKey(ALIAS,null),Base64.decode(encoded,Base64.NO_WRAP),
                System.currentTimeMillis());
    }

    void write(Account.Login cookie) throws Exception {
        byte[] data=pack(create(),cookie);
        if(!db.edit().putString("v1",Base64.encodeToString(data,Base64.NO_WRAP)).commit())
            throw new IOException();
    }

    boolean clear() {
        boolean removed=db.edit().clear().commit();
        try {
            KeyStore ks=store();
            ks.deleteEntry(ALIAS);
            return removed || !ks.containsAlias(ALIAS);
        } catch(Exception unavailable) { return removed; }
    }
}
