// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778DrawDismiss.h"
#import "DY778DrawResultPolicy.h"
#import "DY778Core.h"
#import "DY778LuckyBag.h"
#import "DY778LiveTools.h"
#import <WebKit/WebKit.h>
#import <objc/runtime.h>

static char LastCheck,LastAction;
static BOOL Visible(UIView *v) {
    return v.window && !v.hidden && v.alpha>.05 && !CGRectIsEmpty(v.bounds) &&
        CGRectIntersectsRect([v convertRect:v.bounds toView:v.window],v.window.bounds);
}
static BOOL SuperPanelName(NSString *name) {
    return [name containsString:@"superluckybag"] || [name containsString:@"superlottery"] || [name containsString:@"ecommercelottery"];
}
static BOOL IsPanel(UIView *view) {
    NSString *cls=NSStringFromClass(view.class).lowercaseString;
    if ([cls hasPrefix:@"dy778"]) return NO;
    for (NSString *part in @[@"lottery",@"redenvelope",@"redpacket",@"luckybag",@"popup",@"alertview",@"hybridpanel",@"lynxview",@"dialog",@"anniex",@"resultpanel",@"modalsheet"])
        if ([cls containsString:part]) return YES;
    return NO;
}
static BOOL Recent(UIView *view,void *key,double delay) {
    NSNumber *last=objc_getAssociatedObject(view,key);
    return last && CACurrentMediaTime()-last.doubleValue<delay;
}
static void Stamp(UIView *view,void *key) {
    objc_setAssociatedObject(view,key,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void CheckWeb(WKWebView *web,unsigned mask,NSString *room) {
    if (web.loading || Recent(web,&LastAction,1.5)) return;
    Stamp(web,&LastAction);
    NSString *script=
    @"(function(mask,room){"
    @"if(document.hidden||!document.body)return;"
    @"const u=new URL(location.href), compact=t=>(t||'').replace(/\\s+/g,'');"
    @"for(const k of ['room_id','roomId','roomID','room_id_str'])if(u.searchParams.getAll(k).some(id=>id!==room))return;"
    @"function visible(e){let r=e.getBoundingClientRect(),s=getComputedStyle(e);return r.width>0&&r.height>0&&r.bottom>0&&r.right>0&&r.top<innerHeight&&r.left<innerWidth&&s.visibility==='visible'&&s.opacity!=='0'&&s.pointerEvents!=='none';}"
    @"let panels=[...document.querySelectorAll('[role=dialog],[aria-modal=true]')].filter(visible);"
    @"if(panels.length>1)return;"
    @"const panel=panels[0]||document.body,t=compact(panel.innerText);"
    @"if(!t||t.length>1800||!/没抽中|没有抽中|未抽中|未能抽中|没能抽中|未中奖|没中奖|没有中奖|未能中奖|未抢到|没抢到|没有抢到|未能抢到|擦肩而过|手慢了/.test(t))return;"
    @"if(/恭喜|已中奖|中奖了|中奖啦|抽中了|已抽中|领取奖励|领取奖品|确认领奖|去领奖|立即领奖|已获得|已抢到|去领取|立即领取|确认领取|收货地址|填写地址|支付|确认送出|等待开奖|待开奖|开奖中|立即参与|去参与|参与条件/.test(t))return;"
    @"const type=t.includes('超级福袋')||(u.pathname+'/').includes('/fe_lynx_ecommerce_lottery/result_panel/')?4:t.includes('福袋')?2:t.includes('红包')?1:0;"
    @"if(!(mask&type)||(type!==1&&t.includes('红包')))return;"
    @"const labels=e=>compact(e.innerText||e.getAttribute('aria-label'));"
    @"const eligible=e=>!e.disabled&&!e.closest('[aria-disabled=true],[disabled],[aria-hidden=true]')&&visible(e);"
    @"const nodes=[...panel.querySelectorAll('button,[role=button],[aria-label],[class*=close],[class*=Close],div,span')];"
    @"if(nodes.length>1200)return;"
    @"const confirm=nodes.filter(e=>/^(我)?知道了$/.test(labels(e))&&eligible(e));"
    @"const candidates=confirm.length?confirm:nodes.filter(e=>/^(关闭|关闭弹窗|关闭福袋弹窗|×|✕|✖)$/.test(labels(e))&&eligible(e));"
    @"const unique=candidates.filter(e=>!candidates.some(p=>e!==p&&e.contains(p)));"
    @"if(unique.length!==1)return;"
    @"const el=unique[0],r=el.getBoundingClientRect();if(r.height<=160&&el.contains(document.elementFromPoint(r.left+r.width/2,r.top+r.height/2)))el.click();"
    @"})(%@,%@)";
    NSData *json=[NSJSONSerialization dataWithJSONObject:room options:NSJSONWritingFragmentsAllowed error:nil];
    if (!json) return;
    NSString *payload=[NSString stringWithFormat:script,@(mask),[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
    [web evaluateJavaScript:payload completionHandler:nil];
}
static BOOL CheckPanel(UIView *panel,unsigned mask) {
    NSMutableArray *stack=[NSMutableArray arrayWithObject:panel];
    NSMutableString *text=[NSMutableString new];
    UIControl *best=nil;
    BOOL superPanel=NO;
    for (UIView *ancestor=panel.superview;ancestor;ancestor=ancestor.superview) {
        NSString *name=NSStringFromClass(ancestor.class).lowercaseString;
        if (SuperPanelName(name)) { superPanel=YES; break; }
    }
    UIControlEvents event=0; int rank=0; BOOL ambiguous=NO;
    Class lynx=NSClassFromString(@"LynxView");
    for (NSUInteger n=0;stack.count && n<320;n++) {
        UIView *v=stack.lastObject; [stack removeLastObject];
        if (!Visible(v)) continue;
        if ([v isKindOfClass:WKWebView.class] || (lynx && [v isKindOfClass:lynx])) return NO;
        NSString *name=NSStringFromClass(v.class).lowercaseString;
        if ([name hasPrefix:@"dy778"] || [v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class]) continue;
        if (SuperPanelName(name)) superPanel=YES;
        [stack addObjectsFromArray:v.subviews];
        NSString *label=[v isKindOfClass:UILabel.class] ? ((UILabel *)v).text : v.accessibilityLabel;
        if ([v isKindOfClass:UIButton.class]) label=((UIButton *)v).currentTitle ?: ((UIButton *)v).currentAttributedTitle.string ?: label;
        if (!label.length) continue;
        [text appendString:label];
        int priority=DY778DrawButtonRank(DY778DrawText(label));
        if (!priority || priority<rank) continue;
        UIView *node=v;
        for (int i=0;node && node!=panel && i<5;i++,node=node.superview) {
            if (![node isKindOfClass:UIControl.class]) continue;
            UIControl *button=(UIControl *)node;
            UIControlEvents events=button.allControlEvents;
            UIControlEvents action=(events&UIControlEventTouchUpInside) ? UIControlEventTouchUpInside : (events&UIControlEventPrimaryActionTriggered);
            if (!button.enabled || !button.userInteractionEnabled || !action || button.bounds.size.height>160 || !DY778DrawHit(button)) break;
            if (priority==rank) { if (best!=button) ambiguous=YES; break; }
            rank=priority; best=button; event=action; ambiguous=NO; break;
        }
    }
    if (stack.count || !best || ambiguous || !(mask&DY778DrawCategory(text,superPanel)) || Recent(best,&LastAction,3)) return NO;
    Stamp(best,&LastAction);
    [best sendActionsForControlEvents:event];
    return YES;
}
static BOOL CheckRoot(UIView *root,NSString *room,unsigned mask,BOOL presented) {
    if (!Visible(root)) return NO;
    Class lynx=NSClassFromString(@"LynxView");
    NSMutableArray *stack=[NSMutableArray arrayWithObject:root];
    for (NSUInteger n=0;stack.count && n<950;n++) {
        UIView *v=stack.lastObject; [stack removeLastObject];
        if (!Visible(v) || [NSStringFromClass(v.class) hasPrefix:@"DY778"] || [v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class]) continue;
        if (lynx && [v isKindOfClass:lynx]) {
            if (v.bounds.size.height>=135 && v.bounds.size.width>=180 && !Recent(v,&LastAction,3) && DY778LuckyDismissLynxMiss(v,room,mask)) { Stamp(v,&LastAction); return YES; }
            continue;
        }
        if ([v isKindOfClass:WKWebView.class]) {
            WKWebView *web=(WKWebView *)v;
            BOOL relevant=presented || [web.URL.path.lowercaseString containsString:@"lottery"];
            for (UIView *p=v.superview;p && !relevant && p!=root.superview;p=p.superview) relevant=IsPanel(p);
            if (relevant && DY778DrawHit(web)) CheckWeb(web,mask,room);
            continue;
        }
        if ((IsPanel(v) || (presented && v==root)) && CheckPanel(v,mask)) return YES;
        // 普通容器没有弹窗类名时，以明确的福袋结果标题定位卡片。
        if ([v isKindOfClass:UILabel.class] && (mask&6)) {
            NSString *title=((UILabel *)v).text;
            if (title.length<=48 && [title containsString:@"福袋"] && DY778DrawCategory(title,NO)) {
                UIView *card=v.superview;
                for (int i=0;card && card!=root.superview && i<5;i++,card=card.superview) {
                    if (IsPanel(card) || [card isKindOfClass:UIWindow.class] || (card==root && ![root.superview isKindOfClass:UIWindow.class])) break;
                    if (card.bounds.size.height>=100 && card.bounds.size.width>=160 && CheckPanel(card,mask)) return YES;
                }
            }
        }
        [stack addObjectsFromArray:v.subviews];
    }
    return NO;
}
void DY778CheckDrawResults(UIViewController *owner,NSString *room) {
    UIView *root=owner.viewIfLoaded; UIWindow *window=root.window;
    if (!room.length || !window || Recent(root,&LastCheck,.85)) return;
    unsigned mask=(DY778Bool(@"redEnvelope.closeMiss") ? 1 : 0) | (DY778Bool(@"lucky.closeMiss") ? 2 : 0) | (DY778Bool(@"superLucky.closeMiss") ? 4 : 0);
    if (!mask || !DY778LiveToolsOwnerIsCurrent(owner,room)) return;
    Stamp(root,&LastCheck);
    // 结果卡片也可能挂在同一场景的弹层窗口，优先看最上层。
    NSArray *windows=window.windowScene ? window.windowScene.windows : UIApplication.sharedApplication.windows;
    for (UIWindow *other in windows.reverseObjectEnumerator) {
        if (other==window || other.windowLevel<window.windowLevel || !other.userInteractionEnabled || !Visible(other)) continue;
        NSString *cls=NSStringFromClass(other.class);
        if ([cls hasPrefix:@"DY778"] || [cls hasPrefix:@"UIText"] || [cls containsString:@"Keyboard"]) continue;
        if (CheckRoot(other,room,mask,NO)) return;
    }
    UIViewController *presented=owner.presentedViewController ?: window.rootViewController.presentedViewController;
    if (presented) {
        while (presented.presentedViewController) presented=presented.presentedViewController;
        if (!presented.isBeingDismissed && ![NSStringFromClass(presented.class) hasPrefix:@"DY778"] &&
            ![root isDescendantOfView:presented.viewIfLoaded] && CheckRoot(presented.viewIfLoaded,room,mask,YES)) return;
    }
    if (CheckRoot(root,room,mask,NO)) return;
    for (UIView *overlay in window.subviews.reverseObjectEnumerator)
        if (![root isDescendantOfView:overlay] && overlay!=root && CheckRoot(overlay,room,mask,NO)) return;
}
