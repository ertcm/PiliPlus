package com.example.piliplus.tv.legacy;

/** The guest namespace keeps the original 2.4.0 BV/CID keys. */
final class DraftScope {
    private final String prefix;

    DraftScope(long uid) {
        if(uid<0) throw new IllegalArgumentException();
        prefix=uid==0?"":"user:"+uid+":";
    }

    String key(String video) { return prefix+video; }
    boolean owns(String key) {
        return prefix.isEmpty() ? !key.startsWith("user:") : key.startsWith(prefix);
    }

    boolean full(Iterable<String> keys) {
        int count=0;
        for(String key:keys) if(owns(key) && ++count>=100) return true;
        return false;
    }

}
