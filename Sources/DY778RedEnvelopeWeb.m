// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RedEnvelopeWeb.h"
#import <QuartzCore/QuartzCore.h>
#import "DY778Core.h"

@interface DY778REWebPage ()
@property(nonatomic, weak, readwrite) WKWebView *webView;
@property(nonatomic, copy, readwrite) NSString *box, *room, *text, *conditionText;
@property(nonatomic, copy, readwrite) NSString *fingerprint, *documentToken, *reason, *errorText;
@property(nonatomic, copy, readwrite) NSArray<NSString *> *texts;
@property(nonatomic, readwrite) BOOL identified, complete, blocked;
@property(nonatomic, readwrite) NSUInteger targets;
@property(nonatomic, copy) NSDictionary *binding;
@property(nonatomic, copy) NSString *documentURL;
@property(nonatomic) CFTimeInterval observedAt;
@property(nonatomic) BOOL claimAttempted, cancelled;
@end
@implementation DY778REWebPage
- (instancetype)init {
    if ((self=[super init])) {
        _box=@""; _room=@""; _text=@""; _conditionText=@""; _fingerprint=@"";
        _documentToken=@""; _reason=@"unavailable"; _errorText=@""; _texts=@[];
    }
    return self;
}
@end

static BOOL DY778REWebID(NSString *value) {
    if (![value isKindOfClass:NSString.class] || !value.length || value.length>95 ||
        [value characterAtIndex:0]<'1' || [value characterAtIndex:0]>'9') return NO;
    for (NSUInteger i=1;i<value.length;i++) {
        unichar c=[value characterAtIndex:i]; if (c<'0' || c>'9') return NO;
    }
    return YES;
}
static BOOL DY778REWebVisible(UIView *view) {
    UIWindow *window=view.window;
    if (!window || CGRectIsEmpty(view.bounds)) return NO;
    NSUInteger depth=0;
    for (UIView *p=view;p;p=p.superview)
        if (++depth>64 || p.hidden || p.alpha<=0.01) return NO;
    CGRect rect=[view convertRect:view.bounds toView:window];
    return !CGRectIsEmpty(CGRectIntersection(rect,window.bounds));
}
WKWebView *DY778REFindWebView(UIView *root) {
    if (!NSThread.isMainThread || !root || !DY778REWebVisible(root)) return nil;
    NSMutableArray<UIView *> *stack=[NSMutableArray arrayWithObject:root];
    WKWebView *found=nil; NSUInteger visited=0;
    while (stack.count) {
        if (++visited>2048) return nil;
        UIView *view=stack.lastObject; [stack removeLastObject];
        if (!DY778REWebVisible(view)) continue;
        if ([view isKindOfClass:WKWebView.class]) {
            if (found) return nil;
            found=(WKWebView *)view; continue;
        }
        NSArray<UIView *> *children=view.subviews;
        if (children.count>2048-visited || stack.count>2048-visited-children.count) return nil;
        [stack addObjectsFromArray:children];
    }
    return found;
}
static NSString *DY778REWebFunction(void) {

    return
    @"function(spec){\n"
    @"'use strict';\n"
    @"const LIMIT={nodes:2048,depth:48,chars:16384,attrs:64,records:256,boxes:256,ttl:3000};\n"
    @"const BOX=['data-box-id','data-box-id-str','data-boxid','data-boxid-str'];\n"
    @"const ROOM=['data-room-id','data-room-id-str','data-roomid'];\n"
    @"const labels=new Set(['抢','抢红包','立即抢','领取','立即领取','领取红包','免费领取','免费无条件领取']);\n"
    @"const compact=s=>String(s).replace(/[\\s\\u200b-\\u200d\\ufeff]/g,'');\n"
    @"const valid=s=>typeof s==='string' && /^[1-9][0-9]{0,94}$/.test(s);\n"
    @"let errorText='';\n"
    @"const fail=reason=>({delivered:false,identified:false,complete:false,blocked:false,targets:0,text:errorText,conditionText:'',texts:[],reason,errorText});\n"
    @"try{\n"
    @" if(!spec || !valid(spec.box) || !valid(spec.room)) return fail('invalid-identity');\n"
    @" const key='__dy778RedEnvelopeWeb1';\n"
    @" let state=window[key];\n"
    @" if(spec.mode==='cancel'){\n"
    @"   if(state && state.document===document && state.token===spec.documentToken){\n"
    @"     const old=state.snapshots.get(spec.box);\n"
    @"     if(state.ticket && state.ticket.fingerprint===spec.fingerprint)state.ticket=null; if(old && old.fingerprint===spec.fingerprint){old.dirty=true;state.snapshots.delete(spec.box);}\n"
    @"   }\n"
    @"   return {delivered:false,reason:'cancelled'};\n"
    @" }\n"
    @" if(document.hidden || document.readyState!=='complete' || !document.documentElement)return fail('inactive');\n"
    @" const reset=()=>{\n"
    @"   const attempted=state && state.document===document?state.attempted:new Set();\n"
    @"   if(state && state.observer) state.observer.disconnect();\n"
    @"   state={document,root:document.documentElement,token:spec.seed,serial:0,snapshots:new Map(),attempted};\n"
    @"   const dirty=records=>{\n"
    @"     if(records.length>LIMIT.records){for(const v of state.snapshots.values())v.dirty=true;return;}\n"
    @"     for(const v of state.snapshots.values()) for(const r of records){\n"
    @"       if(v.dirty)break;\n"
    @"       if(r.target===v.card || v.card.contains(r.target) || v.ancestors.includes(r.target))v.dirty=true;\n"
    @"     }\n"
    @"   };\n"
    @"   state.observer=new MutationObserver(dirty);\n"
    @"   state.observer.observe(document.documentElement,{subtree:true,childList:true,characterData:true,attributes:true});\n"
    @"   state.flush=()=>dirty(state.observer.takeRecords());\n"
    @"   window[key]=state;\n"
    @" };\n"
    @" if(spec.mode==='read'){\n"
    @"   if(typeof spec.seed!=='string' || !spec.seed.length)return fail('missing-seed');\n"
    @"   if(!state || state.document!==document || state.root!==document.documentElement)reset();\n"
    @" }else if((spec.mode!=='claim' && spec.mode!=='confirmTicket') || !state || state.document!==document || state.root!==document.documentElement){\n"
    @"   return {delivered:false,reason:'document-changed'};\n"
    @" }\n"
    @" state.flush();\n"
    @" const href=String(location.href);\n"
    @" const own=(el,names)=>{\n"
    @"   let id=null;\n"
    @"   for(const name of names){\n"
    @"     const value=el.getAttribute(name);\n"
    @"     if(value===null)continue;\n"
    @"     if(!valid(value) || (id!==null && id!==value))throw Error('conflicting-identity');\n"
    @"     id=value;\n"
    @"   }\n"
    @"   return id;\n"
    @" };\n"
    @" const urlScope=()=>{\n"
    @"   if(href.length>8192)throw Error('budget');\n"
    @"   const u=new URL(href), sets=[u.searchParams];\n"
    @"   const q=u.hash.indexOf('?');\n"
    @"   if(q>=0)sets.push(new URLSearchParams(u.hash.slice(q+1)));\n"
    @"   let room=null;\n"
    @"   for(const params of sets){\n"
    @"     for(const name of ['room_id','room_id_str','roomId']){\n"
    @"       for(const value of params.getAll(name)){\n"
    @"         if(!valid(value) || value!==spec.room)throw Error('conflicting-room');\n"
    @"         room=value;\n"
    @"       }\n"
    @"     }\n"
    @"     for(const name of ['box_id','box_id_str','boxIdStr']){\n"
    @"       for(const value of params.getAll(name))if(!valid(value) || value!==spec.box)throw Error('conflicting-box');\n"
    @"     }\n"
    @"   }\n"
    @"   return room;\n"
    @" };\n"
    @" const elements=[], nodes=[];\n"
    @" const stack=[[document.documentElement,0]];\n"
    @" while(stack.length){\n"
    @"   const [node,depth]=stack.pop();\n"
    @"   if(nodes.length>=LIMIT.nodes || depth>LIMIT.depth)throw Error('budget');\n"
    @"   nodes.push(node);\n"
    @"   if(node.nodeType===1)elements.push(node);\n"
    @"   const children=node.childNodes;\n"
    @"   if(children){\n"
    @"     if(children.length>LIMIT.nodes-nodes.length-stack.length)throw Error('budget');\n"
    @"     for(let i=children.length-1;i>=0;i--)stack.push([children[i],depth+1]);\n"
    @"   }\n"
    @" }\n"
    @" const styleCache=new Map();\n"
    @" const style=el=>{if(!styleCache.has(el))styleCache.set(el,getComputedStyle(el));return styleCache.get(el);};\n"
    @" const visible=el=>{\n"
    @"   if(!el || !el.isConnected || el.ownerDocument!==document)return false;\n"
    @"   let count=0;\n"
    @"   for(let p=el;p;p=p.parentElement){\n"
    @"     if(++count>LIMIT.depth)return false;\n"
    @"     const s=style(p);\n"
    @"     if(p.hidden || p.getAttribute('aria-hidden')==='true' || s.display==='none' ||\n"
    @"        s.visibility==='hidden' || s.visibility==='collapse' || Number(s.opacity)<=0.01)return false;\n"
    @"   }\n"
    @"   const rects=el.getClientRects();\n"
    @"   for(let i=0;i<Math.min(rects.length,16);i++){\n"
    @"     const r=rects[i];\n"
    @"     if(r.width>0 && r.height>0 && r.right>0 && r.bottom>0 && r.left<innerWidth && r.top<innerHeight)return true;\n"
    @"   }\n"
    @"   return false;\n"
    @" };\n"
    @" const diagnostics=[];let diagnosticChars=0;\n"
    @" for(const node of nodes)if(node.nodeType===3 && node.parentElement && visible(node.parentElement)){\n"
    @"   const text=node.nodeValue||'';diagnosticChars+=text.length;\n"
    @"   if(diagnosticChars>LIMIT.chars)break;\n"
    @"   if(/网络错误|网络异常|加载失败|请求失败|连接失败|稍后重试/.test(text))diagnostics.push(text.trim());\n"
    @" }\n"
    @" errorText=diagnostics.join('\\n');\n"
    @" const cardIDs=new Map();\n"
    @" for(const el of elements){\n"
    @"   if(el.attributes.length>LIMIT.attrs)throw Error('budget');\n"
    @"   const id=own(el,BOX);\n"
    @"   if(id!==null)cardIDs.set(el,id);\n"
    @" }\n"
    @" const cards=[];\n"
    @" for(const [el,id] of cardIDs){\n"
    @"   if(id!==spec.box || !visible(el))continue;\n"
    @"   let nested=false;\n"
    @"   for(let p=el.parentElement;p;p=p.parentElement){\n"
    @"     if(cardIDs.has(p)){\n"
    @"       if(cardIDs.get(p)!==spec.box)throw Error('conflicting-box');\n"
    @"       nested=true;break;\n"
    @"     }\n"
    @"   }\n"
    @"   if(!nested)cards.push(el);\n"
    @" }\n"
    @" if(cards.length!==1)return fail(cards.length?'ambiguous-box':'missing-box');\n"
    @" const card=cards[0], ancestors=[];\n"
    @" if(['BUTTON','INPUT','A'].includes(card.tagName) || card.getAttribute('role')==='button')return fail('missing-card-boundary');\n"
    @" let room=urlScope();\n"
    @" for(let p=card;p;p=p.parentElement){\n"
    @"   ancestors.push(p);\n"
    @"   const id=own(p,ROOM);\n"
    @"   if(id!==null){if(id!==spec.room)throw Error('conflicting-room');room=id;}\n"
    @" }\n"
    @" if(room!==spec.room)return fail('missing-room');\n"
    @" const texts=[], conditions=[], rawTexts=[];\n"
    @" let chars=0, blocked=false;\n"
    @" const add=value=>{\n"
    @"   if(typeof value!=='string')return;\n"
    @"   chars+=value.length;\n"
    @"   if(chars>LIMIT.chars)throw Error('budget');\n"
    @"   const s=value.replace(/\\s+/g,' ').trim();\n"
    @"   if(s){\n"
    @"     rawTexts.push(s);\n"
    @"     if(compact(s)==='可抢红包'&&texts.length&&compact(texts[texts.length-1])==='送人气票')texts[texts.length-1]='送人气票可抢红包';\n"
    @"     else texts.push(s);\n"
    @"   }\n"
    @" };\n"
    @" const decode=(value,depth=0)=>{\n"
    @"   if(depth>4)throw Error('budget');\n"
    @"   if(typeof value==='string'){\n"
    @"     add(value);\n"
    @"     const t=value.trim();\n"
    @"     if((t.startsWith('{')&&t.endsWith('}')) || (t.startsWith('[')&&t.endsWith(']')) ||\n"
    @"        (t.startsWith('\"')&&t.endsWith('\"'))){\n"
    @"       let parsed;\n"
    @"       try{parsed=JSON.parse(t);}catch(_){return;}\n"
    @"       if(parsed!==value)decode(parsed,depth+1);\n"
    @"     }\n"
    @"   }else if(value && typeof value==='object'){\n"
    @"     const keys=Object.keys(value);\n"
    @"     if(keys.length>64)throw Error('budget');\n"
    @"     for(const k of keys)decode(value[k],depth+1);\n"
    @"   }\n"
    @" };\n"
    @" const cardElements=[], textByNode=new Map();\n"
    @" for(const node of nodes){\n"
    @"   if(node!==card && !card.contains(node))continue;\n"
    @"   if(node.nodeType===3){\n"
    @"     const p=node.parentElement;\n"
    @"     if(p && !['SCRIPT','STYLE','NOSCRIPT','TEMPLATE'].includes(p.tagName)){\n"
    @"       add(node.nodeValue||'');\n"
    @"       textByNode.set(node,node.nodeValue||'');\n"
    @"     }\n"
    @"     continue;\n"
    @"   }\n"
    @"   if(node.nodeType!==1)continue;\n"
    @"   const el=node;\n"
    @"   cardElements.push(el);\n"
    @"   if(cardIDs.has(el) && cardIDs.get(el)!==spec.box)throw Error('mixed-card');\n"
    @"   const r=own(el,ROOM); if(r!==null && r!==spec.room)throw Error('conflicting-room');\n"
    @"   if(el.shadowRoot || ['IFRAME','OBJECT','EMBED','CANVAS'].includes(el.tagName))throw Error('opaque-card');\n"
    @"   for(const attr of el.attributes){\n"
    @"     if(['aria-label','title','alt','value'].includes(attr.name) ||\n"
    @"        (attr.name.startsWith('data-') && !BOX.includes(attr.name) && !ROOM.includes(attr.name))){\n"
    @"       decode(attr.value);\n"
    @"     }\n"
    @"   }\n"
    @"   for(const pseudo of ['::before','::after']){\n"
    @"     const content=getComputedStyle(el,pseudo).content;\n"
    @"     if(content && !['none','normal','\"\"',\"''\"].includes(content)){\n"
    @"       let decoded=content;\n"
    @"       try{decoded=JSON.parse(content);}catch(_){}\n"
    @"       add(decoded);\n"
    @"     }\n"
    @"   }\n"
    @" }\n"
    @" const all=compact(rawTexts.join(''));\n"
    @" const priceText=s=>/^抢?(?:需(?:支付)?1(?:钻石?|抖钻)|[(]需(?:支付)?1钻[)]|（需(?:支付)?1钻）)$/.test(compact(s));\n"
    @" const pricedRush=s=>s.startsWith('抢')&&priceText(s);\n"
    @" const hearts=s=>/^(?:送小心心(?:💞)?抢红包|送(?:1个)?人气票(?:礼物)?(?:可)?抢红包)$/.test(compact(s));\n"
    @" const price=spec.allowOne===true && [...textByNode].some(([n,t])=>visible(n.parentElement)&&priceText(t));\n"
    @" const remaining=price?compact(rawTexts.filter(t=>!priceText(t)&&!hearts(t)).join('')):all;\n"
    @" const safe=(price?remaining.replace(/送人气票可抢红包/g,''):remaining).replace(/免费且无需条件|免费无条件领取|免费领取[，,]无需任何条件|无需任何条件|无需额外条件|无需条件|无参与条件|无条件领取/g,'')\n"
    @"   .replace(/随机开奖[，,]?开奖时需在直播间内?|开奖时需在直播间内?/g,'');\n"
    @" const prohibited=/送小心心|付费|支付|充值|送礼|赠送|消耗|扣除|购买|花费|开通|人气票|粉丝|灯牌|关注|任务|分享|评论|口令|观看满|邀请|条件|要求|需要|需|非免费|不免费|登录|验证|认证|绑定|门槛|等级/;\n"
    @" if((price && /免费/.test(all)) || prohibited.test(safe) || /非(?:免费|无条件|无需)|并非|并不|不是|不满足/.test(all)){\n"
    @"   blocked=true;\n"
    @"   for(const text of texts)if(prohibited.test(compact(text)))conditions.push(text);\n"
    @"   if(!conditions.length)conditions.push(texts.join('\\n'));\n"
    @" }\n"
    @" const textOf=el=>{\n"
    @"   let value='';\n"
    @"   for(const [node,text] of textByNode)if(el.contains(node))value+=text;\n"
    @"   if(el.tagName==='INPUT')value=el.getAttribute('value')||'';\n"
    @"   return compact(value);\n"
    @" };\n"
    @" const enabled=el=>{\n"
    @"   if(!visible(el) || typeof el.click!=='function')return false;\n"
    @"   if(el.tagName==='A' && el.getAttribute('href') && el.getAttribute('href')!=='#')return false;\n"
    @"   if(el.tagName==='INPUT' && !['button','submit'].includes((el.getAttribute('type')||'').toLowerCase()))return false;\n"
    @"   let n=0;\n"
    @"   for(let p=el;p;p=p.parentElement){\n"
    @"     if(++n>LIMIT.depth || p.disabled || p.hasAttribute('disabled') || p.hasAttribute('inert') ||\n"
    @"        p.getAttribute('aria-disabled')==='true' || p.getAttribute('aria-busy')==='true' ||\n"
    @"        /(?:^|[\\s_-])(disabled|loading|pending)(?:$|[\\s_-])/i.test(p.className||'') ||\n"
    @"        style(p).pointerEvents==='none')return false;\n"
    @"   }\n"
    @"   const r=el.getBoundingClientRect();\n"
    @"   if(!(r.width>0 && r.height>0))return false;\n"
    @"   const x=Math.max(0,Math.min(innerWidth-1,(Math.max(0,r.left)+Math.min(innerWidth,r.right))/2));\n"
    @"   const y=Math.max(0,Math.min(innerHeight-1,(Math.max(0,r.top)+Math.min(innerHeight,r.bottom))/2));\n"
    @"   const hit=document.elementFromPoint(x,y);\n"
    @"   return !!hit && (hit===el || el.contains(hit));\n"
    @" };\n"
    @" if(spec.mode==='confirmTicket'){\n"
    @"   const tx=state.ticket;\n"
    @"   if(!spec.allowOne||!tx||tx.done||state.token!==spec.documentToken||tx.box!==spec.box||tx.room!==room||tx.href!==href||tx.card!==card||tx.fingerprint!==spec.fingerprint||Date.now()-tx.at>5000||Date.now()<tx.at||errorText)return fail('wrong-attempt');\n"
    @"   const message=/^送出礼物送出1个人气票礼物需要支付1钻[，,]确定支付吗[？?]取消确认$/;\n"
    @"   const matches=[];\n"
    @"   for(const el of elements){\n"
    @"     if((el.tagName!=='BUTTON'&&el.getAttribute('role')!=='button')||!enabled(el))continue;\n"
    @"     let text='';\n"
    @"     for(const n of nodes)if(n.nodeType===3&&el.contains(n))text+=n.nodeValue;\n"
    @"     if(compact(text)!=='确认'||(el.getAttribute('aria-label')&&compact(el.getAttribute('aria-label'))!=='确认'))continue;\n"
    @"     for(let p=el.parentElement;p;p=p.parentElement){\n"
    @"       if((own(p,BOX)&&own(p,BOX)!==spec.box)||(own(p,ROOM)&&own(p,ROOM)!==spec.room))return fail('unrelated-dialog');\n"
    @"       if(p===card||p===document.body)break;\n"
    @"       let words='';for(const n of nodes)if(n.nodeType===3&&p.contains(n)&&visible(n.parentElement))words+=n.nodeValue;\n"
    @"       if(message.test(compact(words))){matches.push(el);break;}\n"
    @"     }\n"
    @"   }\n"
    @"   if(matches.length!==1)return fail('wait-ticket');\n"
    @"   tx.done=true;HTMLElement.prototype.click.call(matches[0]);return {delivered:true,reason:'ticket-confirmed'};\n"
    @" }\n"
    @" const targets=[];\n"
    @" for(const el of cardElements){\n"
    @"   const role=el.getAttribute('role');\n"
    @"   if(!['BUTTON','INPUT','A'].includes(el.tagName) && role!=='button')continue;\n"
    @"   if(!(labels.has(textOf(el)) || (price && pricedRush(textOf(el)))) || !enabled(el))continue;\n"
    @"   const aria=el.getAttribute('aria-label');\n"
    @"   if(aria && compact(aria)!==textOf(el))continue;\n"
    @"   targets.push(el);\n"
    @" }\n"
    @" if(price && (targets.length!==1 || !(['抢','抢红包','立即抢'].includes(textOf(targets[0]))||pricedRush(textOf(targets[0])))))blocked=true;\n"
    @" const signature=JSON.stringify([spec.box,spec.room,href,rawTexts,targets.map(textOf),price]);\n"
    @" const result={identified:true,complete:true,blocked,targets:blocked?0:targets.length,errorText,\n"
    @"   text:texts.join('\\n'),conditionText:blocked?conditions.join('\\n'):'',texts,reason:blocked?'conditions':targets.length===1?'ready':'no-unique-target'};\n"
    @" if(spec.mode==='read'){\n"
    @"   if(state.attempted.has(spec.box)){result.targets=0;result.reason='already-dispatched';}\n"
    @"   if(!state.snapshots.has(spec.box) && state.snapshots.size>=LIMIT.boxes)return fail('budget');\n"
    @"   if(!Number.isSafeInteger(++state.serial))return fail('budget');\n"
    @"   const fingerprint=state.token+':'+state.serial;\n"
    @"   state.snapshots.set(spec.box,{card,ancestors,target:targets.length===1?targets[0]:null,\n"
    @"     signature,fingerprint,room:spec.room,at:Date.now(),dirty:false});\n"
    @"   return Object.assign(result,{fingerprint,documentToken:state.token});\n"
    @" }\n"
    @" const old=state.snapshots.get(spec.box);\n"
    @" state.flush();\n"
    @" const age=old?Date.now()-old.at:-1;\n"
    @" if(!old || state.token!==spec.documentToken || old.fingerprint!==spec.fingerprint ||\n"
    @"    old.room!==spec.room || old.dirty || age<0 || age>LIMIT.ttl || old.card!==card ||\n"
    @"    old.signature!==signature || blocked || targets.length!==1 || old.target!==targets[0] ||\n"
    @"    state.attempted.has(spec.box) || state.attempted.size>=LIMIT.boxes){\n"
    @"   return {delivered:false,reason:'stale-or-ineligible'};\n"
    @" }\n"
    @" state.attempted.add(spec.box);\n"
    @" state.ticket=price?{card,box:spec.box,room:spec.room,fingerprint:spec.fingerprint,href,at:Date.now()}:null;\n"
    @" // Never combine click with touchend: two event paths can submit twice.\n"
    @" try{HTMLElement.prototype.click.call(targets[0]);return {delivered:true,reason:'event-dispatched'};}\n"
    @" catch(_){return {delivered:false,reason:'click-error'};}\n"
    @"}catch(e){return spec && spec.mode==='claim'?{delivered:false,reason:'rejected'}:fail(e.message||'rejected');}\n"
    @"}\n"

    ;
}
static NSString *DY778REWebScript(NSDictionary *spec) {
    NSMutableDictionary *current=[spec mutableCopy];
    current[@"allowOne"]=@(DY778Bool(@"redEnvelope.allowOneDiamond"));
    NSData *data=[NSJSONSerialization dataWithJSONObject:current options:0 error:NULL];
    NSString *json=data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    return json ? [NSString stringWithFormat:@"(%@)(%@)",DY778REWebFunction(),json] : nil;
}
static BOOL DY778REWebReady(WKWebView *web) {
    return NSThread.isMainThread && [web isKindOfClass:WKWebView.class] &&
        !web.loading && DY778REWebVisible(web) &&
        UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
}
static NSString *DY778REWebString(id value, NSUInteger limit) {
    return [value isKindOfClass:NSString.class] && [value length]<=limit ? value : nil;
}
void DY778REReadWebPage(WKWebView *web, NSString *box, NSString *room, void (^completion)(DY778REWebPage *)) {
    if (!completion) return;
    if (!NSThread.isMainThread) {
        NSString *boxCopy=[box copy], *roomCopy=[room copy];
        dispatch_async(dispatch_get_main_queue(),^{ DY778REReadWebPage(web,boxCopy,roomCopy,completion); }); return;
    }
    DY778REWebPage *page=[DY778REWebPage new]; page.webView=web;
    if (!DY778REWebID(box) || !DY778REWebID(room) || !DY778REWebReady(web)) { completion(page); return; }
    page.box=box; page.room=room; page.documentURL=web.URL.absoluteString ?: @"";
    page.observedAt=CACurrentMediaTime();
    NSDictionary *spec=@{@"mode":@"read",@"box":box,@"room":room,@"seed":NSUUID.UUID.UUIDString};
    NSString *script=DY778REWebScript(spec);
    if (!script) { completion(page); return; }
    __weak WKWebView *weakWeb=web;
    [web evaluateJavaScript:script inFrame:nil inContentWorld:[WKContentWorld worldWithName:@"DY778RedEnvelopeWeb"]
         completionHandler:^(id value,NSError *error) {
        WKWebView *current=weakWeb;
        if (error || page.cancelled || !DY778REWebReady(current) || CACurrentMediaTime()-page.observedAt>3 ||
            ![page.documentURL isEqual:current.URL.absoluteString ?: @""] ||
            ![value isKindOfClass:NSDictionary.class]) { page.reason=@"stale-or-unavailable"; completion(page); return; }
        NSDictionary *result=value;
        page.reason=DY778REWebString(result[@"reason"],128) ?: @"invalid-result";
        page.errorText=DY778REWebString(result[@"errorText"],16384) ?: @"";
        NSString *text=DY778REWebString(result[@"text"],32768), *conditions=DY778REWebString(result[@"conditionText"],32768);
        page.text=text ?: page.errorText;
        page.conditionText=conditions ?: @"";
        NSString *fingerprint=DY778REWebString(result[@"fingerprint"],256), *document=DY778REWebString(result[@"documentToken"],128);
        NSArray *texts=[result[@"texts"] isKindOfClass:NSArray.class] ? result[@"texts"] : nil;
        BOOL valid=text && conditions && fingerprint.length && document.length && texts && texts.count<=16384;
        for (id item in texts) if (!DY778REWebString(item,16384)) { valid=NO; break; }
        if (!valid || ![result[@"identified"] isEqual:@YES] || ![result[@"complete"] isEqual:@YES] ||
            ![result[@"targets"] isKindOfClass:NSNumber.class] || [result[@"targets"] unsignedIntegerValue]>2048) {
            completion(page); return;
        }
        page.identified=YES; page.complete=YES; page.blocked=[result[@"blocked"] isEqual:@YES];
        page.targets=page.blocked ? 0 : [result[@"targets"] unsignedIntegerValue];
        page.text=text; page.conditionText=conditions; page.texts=texts;
        page.fingerprint=fingerprint; page.documentToken=document;
        page.binding=@{@"mode":@"claim",@"box":page.box,@"room":page.room,@"fingerprint":fingerprint,@"documentToken":document};
        completion(page);
    }];
}
void DY778REClaimWebPage(DY778REWebPage *page, void (^completion)(BOOL)) {
    if (!completion) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(),^{ DY778REClaimWebPage(page,completion); }); return;
    }
    WKWebView *web=page.webView;
    if (!page.identified || !page.complete || page.blocked || page.cancelled || page.targets!=1 || page.claimAttempted ||
        !page.binding || !DY778REWebReady(web) || CACurrentMediaTime()-page.observedAt>3 ||
        ![page.documentURL isEqual:web.URL.absoluteString ?: @""]) { completion(NO); return; }
    NSString *script=DY778REWebScript(page.binding);
    if (!script) { completion(NO); return; }
    page.claimAttempted=YES;
    [web evaluateJavaScript:script inFrame:nil inContentWorld:[WKContentWorld worldWithName:@"DY778RedEnvelopeWeb"]
         completionHandler:^(id result,NSError *error) {

        completion(!error && [result isKindOfClass:NSDictionary.class] && [result[@"delivered"] isEqual:@YES]);
    }];
}
void DY778REConfirmTicket(DY778REWebPage *page, void (^completion)(BOOL)) {
    WKWebView *web=page.webView;
    if (!page.claimAttempted || page.cancelled || !DY778REWebReady(web) || !page.binding ||
        ![page.documentURL isEqual:web.URL.absoluteString ?: @""] || !DY778Bool(@"redEnvelope.allowOneDiamond")) { completion(NO); return; }
    NSMutableDictionary *spec=[page.binding mutableCopy]; spec[@"mode"]=@"confirmTicket";
    NSString *script=DY778REWebScript(spec);
    if (!script) { completion(NO); return; }
    [web evaluateJavaScript:script inFrame:nil inContentWorld:[WKContentWorld worldWithName:@"DY778RedEnvelopeWeb"]
          completionHandler:^(id result,NSError *error) {
        completion(!error && [result isKindOfClass:NSDictionary.class] && [result[@"delivered"] isEqual:@YES]);
    }];
}
void DY778RECancelWebPage(DY778REWebPage *page) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(),^{ DY778RECancelWebPage(page); }); return;
    }
    if (!page || page.cancelled) return;
    page.cancelled=YES; page.claimAttempted=YES; page.targets=0; page.reason=@"cancelled";
    WKWebView *web=page.webView;
    if (!web || !page.binding) return;
    NSMutableDictionary *spec=[page.binding mutableCopy]; spec[@"mode"]=@"cancel";
    NSString *script=DY778REWebScript(spec);
    if (script) [web evaluateJavaScript:script inFrame:nil
        inContentWorld:[WKContentWorld worldWithName:@"DY778RedEnvelopeWeb"] completionHandler:nil];
}
