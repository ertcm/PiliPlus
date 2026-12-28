package com.example.piliplus.tv.legacy;

import java.io.IOException;
import java.util.*;
import okio.ByteString;

final class ImOptions {
    static final String[] GROUPS={"未关注人消息","陌生人消息","被拦截的消息"};

    static final class Words {
        final List<String> entries=new ArrayList<>();
        final long limit,chars;
        Words(ImWire page) throws IOException {
            limit=page.num(2);
            chars=page.num(3);
            for(ByteString item:page.all(1)) {
                String word=ImWire.parse(item).str(1);
                if(!word.isEmpty() && !entries.contains(word)) entries.add(word);
            }
        }
        String validate(String draft) throws IOException {
            String word=draft.trim();
            if(word.isEmpty()) throw new Transport.Failure("请输入屏蔽词");
            if(entries.contains(word)) throw new Transport.Failure("已添加该屏蔽词");
            if(limit>0 && entries.size()>=limit) throw new Transport.Failure("屏蔽词数量已达上限");
            if(chars>0 && word.codePointCount(0,word.length())>chars)
                throw new Transport.Failure("每条最多 "+chars+" 字");
            return word;
        }
    }

    static final class Fold {
        final List<Inbox.Item> items=new ArrayList<>();
        final ImWire next;
        static ImWire query(int group,ImWire cursor) throws IOException {
            if(group<0 || group>=GROUPS.length) throw new IOException();
            return new ImWire().put(2,cursor).set(3,group+2);
        }
        Fold(ImWire reply,ImWire before) throws IOException {
            Set<Long> ids=new HashSet<>();
            for(ByteString bytes:reply.all(3)) {
                ImWire session=ImWire.parse(bytes);
                long peer=session.child(1).child(1).num(1);
                if(peer<=0 || !ids.add(peer)) continue;
                String name=session.child(2).str(1);
                long unread=session.child(3).num(2);
                String label=(unread>0?"["+unread+" 未读] ":"")+name+"    UID "+peer;
                items.add(new Inbox.Item(peer,label,session.child(4).str(1)));
            }
            ImWire pagination=reply.child(1);
            ImWire cursor=new ImWire();
            Map<Long,ImWire> offsets=new TreeMap<>();
            for(ByteString bytes:pagination.all(1)) {
                ImWire entry=ImWire.parse(bytes);
                offsets.put(entry.num(1),entry);
            }
            for(ImWire entry:offsets.values()) cursor.put(1,entry);
            next=pagination.num(2)==1 && cursor.has(1) && !cursor.bytes().equals(before.bytes())?cursor:null;
        }
    }

    static final class Option {
        final long id,child;
        final String title,previous;
        final boolean toggle,window;
        final List<String> choices=new ArrayList<>();
        final ByteString original;
        int selected=-1;

        Option(long id,ImWire setting,String page) throws IOException {
            this.id=id;
            original=setting.bytes();
            toggle=setting.has(1);
            ImWire redirect=setting.child(3);
            window=redirect.has(7);
            child=redirect.child(1).num(4);
            if(toggle) {
                ImWire field=setting.child(1);
                title=field.str(2).isEmpty()?page:field.str(2);
                selected=field.num(1)==1?1:0;
                previous=selected==1?"开":"关";
            } else {
                title=redirect.str(3).isEmpty()?page:redirect.str(3);
                ImWire list=window?redirect.child(7):setting.child(2);
                for(ByteString bytes:list.all(window?2:1)) {
                    ImWire item=ImWire.parse(bytes);
                    if(item.num(3)==1) selected=choices.size();
                    choices.add(item.str(2));
                }
                previous=selected>=0?choices.get(selected):redirect.str(5);
            }
        }

        ImWire change(int index) throws IOException {
            if(index==selected || index<0 || child!=0 || (toggle?index>1:index>=choices.size())) throw new IOException();
            ImWire setting=ImWire.parse(original);
            if(toggle) {
                ImWire field=setting.child(1).set(1,index);
                setting.clear(1).put(1,field);
            } else {
                ImWire redirect=setting.child(3);
                ImWire list=window?redirect.child(7):setting.child(2);
                int key=window?2:1;
                List<ByteString> rows=list.all(key);
                list.clear(key);
                for(int i=0;i<rows.size();i++) list.put(key,ImWire.parse(rows.get(i)).set(3,index==i?1:0));
                if(window) {
                    redirect.clear(7).put(7,list).text(5,choices.get(index));
                    setting.clear(3).put(3,redirect);
                } else setting.clear(2).put(2,list);
            }
            return new ImWire().put(1,new ImWire().set(1,id).put(2,setting));
        }
    }

    final String title;
    final List<Option> options=new ArrayList<>();
    ImOptions(ImWire data) throws IOException {
        title=data.str(1).isEmpty()?"消息设置":data.str(1);
        Map<Long,Option> rows=new TreeMap<>();
        for(ByteString bytes:data.all(2)) {
            ImWire entry=ImWire.parse(bytes);
            Option option=new Option(entry.num(1),entry.child(2),title);
            if(option.toggle || !option.choices.isEmpty() || option.child>0) rows.put(option.id,option);
        }
        options.addAll(rows.values());
    }
}
