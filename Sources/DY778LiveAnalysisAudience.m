// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisAudience.h"
#import "DY778LiveAnalysisModel.h"
#import "DY778LiveAnalysisScores.h"
#import "DY778LiveAnalysisSession.h"
#import "DY778LiveAnalysisTransport.h"
#import "DY778LiveAnalysisGifts.h"
#import "DY778LiveAnalysisViews.h"
#import "DY778LiveAnalysisDisplay.h"
#import "DY778LiveRoomContext.h"
#import "DY778Core.h"
#import "DY778LiveAudienceProfile.h"

static char LASheetKey, LADecorationKey;
static const char *LAAudienceOverlayMarker="dy778.audience.overlay";
static NSMutableSet<NSString *> *LAAudienceViewHooks;
static NSMutableSet<NSString *> *LAAudienceInstalledHooks;
static NSTimer *LAAudienceInstallTimer;
static NSHashTable *LAActiveAudienceSheets;
static BOOL LAAudienceEnabled(void) {
    return DY778Bool(@"liveAnalysis.enabled") && (DY778Bool(@"liveAnalysis.audienceValues") || DY778Bool(@"liveAnalysis.localGiftRank"));
}
static id LAProperty(id object, NSString *key) {
    return [object respondsToSelector:NSSelectorFromString(key)] ? DY778LiveRoomValue(object,key) : nil;
}
static UIView *LASheetView(id container) {
    if ([container isKindOfClass:UIViewController.class]) return ((UIViewController *)container).viewIfLoaded;
    if ([container isKindOfClass:UIView.class] && ![container isKindOfClass:UIWindow.class]) return container;
    for (NSString *key in @[@"viewControllerOfContainer",@"viewController",@"containerView",@"kitView",@"view"]) {
        id view=LAProperty(container,key);
        if ([view isKindOfClass:UIViewController.class]) view=[view viewIfLoaded];
        if ([view isKindOfClass:UIView.class] && ![view isKindOfClass:UIWindow.class]) return view;
    }
    return nil;
}
static BOOL LAOnScreen(UIView *view, UIView *root) {
    UIWindow *rootWindow=[root isKindOfClass:UIWindow.class] ? (UIWindow *)root : root.window;
    if (!view.window || view.window!=rootWindow || view.hidden || view.alpha<.02 || CGRectIsEmpty(view.bounds)) return NO;
    CGRect rect=[view convertRect:view.bounds toView:root];
    for (UIView *p=view.superview;p;p=p.superview) {
        if (p.hidden || p.alpha<.02) return NO;
        if (p.clipsToBounds || p==root) rect=CGRectIntersection(rect,[p convertRect:p.bounds toView:root]);
        if (CGRectIsEmpty(rect)) return NO;
        if (p==root) break;
    }
    return rect.size.width>2 && rect.size.height>2;
}
static NSString *LAViewCaption(UIView *view) {
    id text=LAProperty(view,@"text");
    if ([text isKindOfClass:NSString.class] && [text length]) return text;
    if ([text isKindOfClass:NSAttributedString.class] && [text length]) return [text string];
    id renderer=LAProperty(view,@"textRenderer"); text=LAProperty(renderer,@"attrStr") ?: LAProperty(renderer,@"textStorage");
    if ([text isKindOfClass:NSAttributedString.class] && [text length]) return [text string];
    if (view.accessibilityLabel.length) return view.accessibilityLabel;
    id value=LAProperty(view,@"accessibilityValue");
    if ([value isKindOfClass:NSString.class] && [value length]) return value;
    value=LAProperty(view,@"accessibilityHint");
    return [value isKindOfClass:NSString.class] ? value : nil;
}
static CGRect LAViewInkBounds(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) return [(UILabel *)view textRectForBounds:view.bounds limitedToNumberOfLines:[(UILabel *)view numberOfLines]];
    id renderer=LAProperty(view,@"textRenderer"), box=LAProperty(renderer,@"textBoundingRect");

    if ([box isKindOfClass:NSValue.class] && !strcmp([box objCType],@encode(CGRect))) {
        CGRect rect=[box CGRectValue]; if (!CGRectIsEmpty(rect)) return CGRectIntersection(view.bounds,rect);
    }
    id value=LAProperty(renderer,@"attrStr") ?: LAProperty(renderer,@"textStorage");
    if (![value isKindOfClass:NSAttributedString.class] || ![(NSAttributedString *)value length]) return view.bounds;
    CGRect fit=[value boundingRectWithSize:view.bounds.size options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingUsesFontLeading context:nil];
    if (CGRectIsEmpty(fit)) return view.bounds;
    CGFloat width=MIN(view.bounds.size.width,ceil(fit.size.width)), height=MIN(view.bounds.size.height,ceil(fit.size.height));
    NSParagraphStyle *style=[value attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
    CGFloat x=CGRectGetMinX(view.bounds);
    if (style.alignment==NSTextAlignmentCenter) x+=(view.bounds.size.width-width)/2;
    else if (style.alignment==NSTextAlignmentRight) x+=view.bounds.size.width-width;
    return CGRectMake(x,CGRectGetMidY(view.bounds)-height/2,width,height);
}

static NSString *LAAudienceTabCaption(NSString *text,BOOL *selected) {
    if (selected) *selected=NO;
    if (![text isKindOfClass:NSString.class]) return nil;
    NSString *value=[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for (NSString *prefix in @[@"已选中,",@"已选中，"]) if ([value hasPrefix:prefix]) {
        value=[[value substringFromIndex:prefix.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (selected) *selected=YES; break;
    }
    for (NSString *name in @[@"贡献榜",@"高等级",@"千钻贡献",@"星守护"]) {
        if ([value isEqual:name]) return name;
        if ([value hasPrefix:name]) {
            NSString *suffix=[[value substringFromIndex:name.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if ([suffix hasPrefix:@"("] || [suffix hasPrefix:@"（"]) return name;
        }
    }
    return nil;
}

static BOOL LAAudienceTemplateURL(NSString *value) {
    if (![value isKindOfClass:NSString.class] || value.length>65536) return NO;
    for (NSUInteger depth=0;depth<4;depth++) {
        if ([value containsString:@"/audience_list_opt/"] || [value containsString:@"/audience_list_rl3/"]) return YES;
        NSString *decoded=value.stringByRemovingPercentEncoding;
        if (!decoded.length || [decoded isEqual:value]) break;
        value=decoded;
    }
    return NO;
}

static BOOL LAAudienceContributionPage(NSInteger index,NSArray *orderedTabs,NSString *selectedTab) {
    if (selectedTab.length) return [selectedTab isEqual:@"贡献榜"];

    return index==0 && [orderedTabs.firstObject isEqual:@"贡献榜"];
}
static NSDictionary *LAAudienceIdentityIndex(NSDictionary *rank,NSDictionary *pushed) {
    NSMutableDictionary *index=[NSMutableDictionary dictionaryWithDictionary:rank ?: @{}];
    for (NSString *uid in pushed) if (!index[uid]) index[uid]=pushed[uid];
    return index;
}
static BOOL LAAudienceBackgroundImage(CGRect frame,CGRect row,BOOL interactive) {
    return !interactive && frame.size.width>=row.size.width*.8 && frame.size.height>=row.size.height*.7;
}
static CGRect LAAudiencePillFrame(CGRect bounds,CGFloat width,CGFloat height,NSArray *occupied) {
    CGFloat x=CGRectGetMaxX(bounds)-10-width;
    if (x<CGRectGetMidX(bounds) || height+4>bounds.size.height) return CGRectNull;
    NSArray *ys=@[@(CGRectGetMidY(bounds)-height/2),@(CGRectGetMaxY(bounds)-height-3),@(CGRectGetMinY(bounds)+3)];
    for (NSNumber *y in ys) {
        CGRect frame=CGRectMake(x,y.doubleValue,width,height); BOOL clear=YES;
        for (NSValue *value in occupied) if (CGRectIntersectsRect(frame,value.CGRectValue)) { clear=NO; break; }
        if (clear) return frame;
    }
    return CGRectNull;
}

static BOOL LAAudiencePager(UIView *view) {
    return [view isKindOfClass:NSClassFromString(@"BDXLynxSwiperCollectionView")];
}
static UICollectionViewCell *LAAudienceCurrentPage(UICollectionView *pager,NSInteger *pageIndex) {
    if (pager.dragging || pager.decelerating || [LAProperty(pager,@"duringCustomScroll") boolValue] ||
        [LAProperty(pager.superview,@"isScrolling") boolValue]) return nil;
    CGPoint center=CGPointMake(CGRectGetMidX(pager.bounds),CGRectGetMidY(pager.bounds));
    NSIndexPath *index=[pager indexPathForItemAtPoint:center];
    UICollectionViewCell *page=index ? [pager cellForItemAtIndexPath:index] : nil;

    if (!page) {
        id current=LAProperty(pager.superview,@"curIndexCell");
        if ([current isKindOfClass:UICollectionViewCell.class] && [current isDescendantOfView:pager]) {
            page=current; index=[pager indexPathForCell:page];
        }
    }
    if (!page || !index || !LAOnScreen(page,pager)) return nil;
    CGRect visible=[page convertRect:page.bounds toView:pager];
    if (visible.size.width<pager.bounds.size.width*.9 || fabs(CGRectGetMidX(visible)-center.x)>2) return nil;
    if (pageIndex) *pageIndex=index.item;
    return page;
}
static NSString *LAAudienceSafeCaptionKind(NSString *caption,BOOL *selected) {
    if (selected) *selected=NO;
    if ([caption isEqual:@"在线观众"]) return @"audience_title";
    NSString *tab=LAAudienceTabCaption(caption,selected);
    if ([tab isEqual:@"贡献榜"]) return @"tab_contribution";
    if ([tab isEqual:@"高等级"]) return @"tab_level";
    if ([tab isEqual:@"千钻贡献"]) return @"tab_diamond";
    if ([tab isEqual:@"星守护"]) return @"tab_guardian";
    return caption.length ? @"other_text" : @"none";
}

static UIView *LASelectionResult(UIView *page,NSMutableDictionary *details,NSString *reason,NSString *path) {
    if (details) { details[@"reject_reason"]=reason ?: @"none"; details[@"selection_path"]=path ?: @"rejected";
        details[@"page_class"]=page ? NSStringFromClass(page.class) : @"none"; }
    return page;
}
static UIView *LASelectedPageProbe(UIView *sheet,BOOL *hasTitle,NSMutableDictionary *details) {
    if (hasTitle) *hasTitle=NO;
    if (!sheet) return LASelectionResult(nil,details,@"sheet_missing",nil);
    BOOL online=NO,knownTemplate=NO; UICollectionView *pager=nil; NSMutableDictionary *tabs=[NSMutableDictionary new];
    NSMutableArray *captionViews=[NSMutableArray new]; NSUInteger captionCount=0;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:sheet]; NSUInteger budget=600; BOOL ambiguous=NO;
    while (pending.count && budget--) {
        UIView *v=pending.lastObject; [pending removeLastObject];
        if (v.hidden || v.alpha<.02 || objc_getAssociatedObject(v,LAAudienceOverlayMarker)!=nil) continue;
        if (!knownTemplate) for (NSString *key in @[@"url",@"bdx_URL"]) {
            id url=LAProperty(v,key);
            knownTemplate |= LAAudienceTemplateURL([url isKindOfClass:NSString.class] ? url : LAProperty(url,@"absoluteString"));
        }
        if (LAAudiencePager(v)) {
            if (LAOnScreen(v,sheet) && v.bounds.size.width>=sheet.bounds.size.width*.6 && v.bounds.size.height>=120) {
                if (pager) ambiguous=YES; else pager=(id)v;

                UIView *current=LAAudienceCurrentPage((UICollectionView *)v,NULL);
                if (current) [pending addObject:current];
            }
            continue;
        }

        if ([v isKindOfClass:NSClassFromString(@"LynxListContainerView")]) continue;
        [pending addObjectsFromArray:v.subviews];
        NSString *text=[LAViewCaption(v) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length && LAOnScreen(v,sheet)) {
            captionCount++;
            if (captionViews.count<96) [captionViews addObject:v];
        }
        if (!text.length || !LAOnScreen(v,sheet)) continue;
        if ([text isEqual:@"在线观众"]) { online=YES; continue; }
        NSString *name=LAAudienceTabCaption(text,NULL); if (!name) continue;
        UIView *previous=tabs[name]; if (!previous || v.bounds.size.width<previous.bounds.size.width) tabs[name]=v;
    }
    if (hasTitle) *hasTitle=online;
    if (details) { details[@"title_found"]=@(online); details[@"tab_count"]=@(tabs.count);
        details[@"selection_scan_truncated"]=@(pending.count>0); details[@"pager_found"]=@(pager!=nil);
        details[@"pager_class"]=pager ? NSStringFromClass(pager.class) : @"none"; details[@"selected_tab"]=@"unmarked";
        details[@"visible_caption_count"]=@(captionCount); }
    NSInteger index=NSNotFound; UICollectionViewCell *page=pager ? LAAudienceCurrentPage(pager,&index) : nil;
    if (details && pager) {
        details[@"page_index"]=index==NSNotFound ? @(-1) : @(index);
        details[@"current_cell_found"]=@(page!=nil);
        details[@"pager_scrolling"]=@(pager.dragging || pager.decelerating || [LAProperty(pager,@"duringCustomScroll") boolValue] || [LAProperty(pager.superview,@"isScrolling") boolValue]);
        details[@"pager_visible_cell_count"]=@(pager.visibleCells.count);
        NSMutableArray *cells=[NSMutableArray new];
        for (UICollectionViewCell *cell in pager.visibleCells) {
            if (cells.count>=8) break;
            NSIndexPath *path=[pager indexPathForCell:cell]; if (!path) continue;
            CGRect frame=[cell convertRect:cell.bounds toView:sheet];
            [cells addObject:@{@"class":NSStringFromClass(cell.class),@"section":@(path.section),@"item":@(path.item),
                @"frame":@[@(round(frame.origin.x)),@(round(frame.origin.y)),@(round(frame.size.width)),@(round(frame.size.height))],
                @"selected_trait":@((cell.accessibilityTraits&UIAccessibilityTraitSelected)!=0)}];
        }
        details[@"pager_visible_cells"]=cells;
        CGRect pagerFrame=[pager convertRect:pager.bounds toView:sheet];
        CGFloat bandTop=MAX(CGRectGetMinY(sheet.bounds),CGRectGetMinY(pagerFrame)-160);
        CGFloat bandBottom=MIN(CGRectGetMaxY(sheet.bounds),CGRectGetMinY(pagerFrame)+160);
        CGRect band=CGRectMake(CGRectGetMinX(sheet.bounds),bandTop,sheet.bounds.size.width,MAX(0,bandBottom-bandTop));
        NSMutableArray *captions=[NSMutableArray new];
        for (UIView *view in captionViews) {
            CGRect frame=[view convertRect:view.bounds toView:sheet];
            if (CGRectIsEmpty(CGRectIntersection(frame,band))) continue;
            NSString *caption=[LAViewCaption(view) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            BOOL spokenSelected=NO; NSString *kind=LAAudienceSafeCaptionKind(caption,&spokenSelected);
            if ([kind isEqual:@"other_text"] && captions.count>=16) continue;
            if (captions.count>=32) break;
            [captions addObject:@{@"class":NSStringFromClass(view.class),@"kind":kind,
                @"length_bucket":@(caption.length<=3 ? 1 : caption.length<=8 ? 2 : caption.length<=24 ? 3 : 4),
                @"selected_spoken":@(spokenSelected),@"selected_trait":@((view.accessibilityTraits&UIAccessibilityTraitSelected)!=0),
                @"control_selected":@([view isKindOfClass:UIControl.class] && [(UIControl *)view isSelected]),
                @"frame":@[@(round(frame.origin.x)),@(round(frame.origin.y)),@(round(frame.size.width)),@(round(frame.size.height))]}];
        }
        details[@"header_text_probes"]=captions;
    }
    if (pending.count) return LASelectionResult(nil,details,@"caption_scan_limit",nil);
    if (!online) return LASelectionResult(nil,details,@"title_missing",nil);
    if (ambiguous) return LASelectionResult(nil,details,@"multiple_pagers",nil);
    if (!tabs[@"贡献榜"]) {

        if (knownTemplate && !tabs.count && page && index==0) {
            NSMutableArray *views=[NSMutableArray arrayWithObject:page]; NSUInteger remaining=300; UIView *list=nil;
            while (views.count && remaining--) {
                UIView *view=views.lastObject; [views removeLastObject];
                if (!LAOnScreen(view,page)) continue;
                if ([view isKindOfClass:NSClassFromString(@"LynxListContainerView")]) {
                    if (list) return LASelectionResult(nil,details,@"multiple_visible_lists",nil);
                    if (view.bounds.size.width>=page.bounds.size.width*.9 && view.bounds.size.height>=120) list=view;
                    continue;
                }
                [views addObjectsFromArray:view.subviews];
            }
            if (list && !views.count) return LASelectionResult(page,details,nil,@"audience_template_first_page");
        }
        return LASelectionResult(nil,details,@"contribution_tab_missing",nil);
    }
    NSString *selected=nil;
    for (NSString *key in tabs) {
        UIView *tab=tabs[key];
        for (NSUInteger d=0;tab && d<3;d++,tab=tab.superview) {
            BOOL spokenSelected=NO; LAAudienceTabCaption(LAViewCaption(tab),&spokenSelected);
            if (spokenSelected || (tab.accessibilityTraits & UIAccessibilityTraitSelected) || ([tab isKindOfClass:UIControl.class] && [(UIControl *)tab isSelected])) {
                if (selected && ![selected isEqual:key]) return LASelectionResult(nil,details,@"conflicting_selected_tabs",nil);
                selected=key; break;
            }
        }
    }
    NSArray *order=[tabs keysSortedByValueUsingComparator:^NSComparisonResult(UIView *a,UIView *b) {
        CGFloat x=CGRectGetMidX([a convertRect:a.bounds toView:sheet]), y=CGRectGetMidX([b convertRect:b.bounds toView:sheet]);
        return x<y ? NSOrderedAscending : x>y ? NSOrderedDescending : NSOrderedSame;
    }];
    if (details && selected) details[@"selected_tab"]=@{@"贡献榜":@"contribution",@"高等级":@"level",@"千钻贡献":@"diamond",@"星守护":@"guardian"}[selected] ?: @"unknown";
    if (selected.length && ![selected isEqual:@"贡献榜"]) return LASelectionResult(nil,details,@"other_tab_selected",nil);
    if (pager && (pager.dragging || pager.decelerating || [LAProperty(pager,@"duringCustomScroll") boolValue] ||
        [LAProperty(pager.superview,@"isScrolling") boolValue])) return LASelectionResult(nil,details,@"pager_transition",nil);
    if (page) return LAAudienceContributionPage(index,order,selected) ? LASelectionResult(page,details,nil,@"pager_cell") : LASelectionResult(nil,details,@"unconfirmed_contribution_page",nil);

    if (![selected isEqual:@"贡献榜"]) return LASelectionResult(nil,details,@"cell_missing_and_selection_unmarked",nil);
    Class listClass=NSClassFromString(@"LynxListContainerView");
    UIView *visibleList=nil; pending=[NSMutableArray arrayWithObject:sheet]; budget=600;
    NSUInteger listSeen=0,listOffscreen=0,listGeometry=0;
    while (pending.count && budget--) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if (view.hidden || view.alpha<.02) continue;
        if ([view isKindOfClass:listClass]) { listSeen++; if (!LAOnScreen(view,sheet)) listOffscreen++; }
        if ([view isKindOfClass:listClass] && LAOnScreen(view,sheet)) {
            CGRect visible=[view convertRect:view.bounds toView:sheet];
            for (UIView *parent=view.superview;parent;parent=parent.superview) {
                if (parent.clipsToBounds || parent==sheet) visible=CGRectIntersection(visible,[parent convertRect:parent.bounds toView:sheet]);
                if (parent==sheet) break;
            }
            if (visible.size.width>=sheet.bounds.size.width*.9 && visible.size.height>=120 &&
                fabs(CGRectGetMidX([view convertRect:view.bounds toView:sheet])-CGRectGetMidX(sheet.bounds))<=2) {
                if (visibleList) return LASelectionResult(nil,details,@"multiple_visible_lists",nil);
                visibleList=view; continue;
            }
            listGeometry++;
        }
        [pending addObjectsFromArray:view.subviews];
    }
    if (details) { details[@"list_candidates"]=@(listSeen); details[@"list_offscreen"]=@(listOffscreen); details[@"list_geometry_rejected"]=@(listGeometry); }
    if (pending.count) return LASelectionResult(nil,details,@"list_scan_limit",nil);
    return LASelectionResult(visibleList,details,visibleList ? nil : listSeen ? @"visible_list_geometry_failed" : @"list_class_missing",visibleList ? @"visible_list" : nil);
}
static UIView *LASelectedPage(UIView *sheet,BOOL *hasTitle) { return LASelectedPageProbe(sheet,hasTitle,nil); }

static UIView *LAAudienceInteractionHost(UIView *sheet) {
    UIView *host=sheet;
    for (UIView *view=sheet;view && ![view isKindOfClass:UIWindow.class];view=view.superview) {
        if (([view isKindOfClass:NSClassFromString(@"LynxView")] || [view isKindOfClass:NSClassFromString(@"BDXLynxView")]) &&
            view.superview && ![view.superview isKindOfClass:UIWindow.class]) host=view.superview;
    }
    return host;
}
static CGRect LAAudienceViewport(UIView *slot,UIView *page,UIView *host) {
    if (!slot || !page || !host || ![slot isDescendantOfView:page] || ![page isDescendantOfView:host] || !LAOnScreen(slot,host)) return CGRectNull;
    CGRect viewport=[slot convertRect:slot.bounds toView:host];
    for (UIView *parent=slot.superview;parent;parent=parent.superview) {
        if (parent.clipsToBounds || parent==page || parent==host)
            viewport=CGRectIntersection(viewport,[parent convertRect:parent.bounds toView:host]);
        if (CGRectIsEmpty(viewport)) return CGRectNull;
        if (parent==host) break;
    }
    return viewport.size.width>=page.bounds.size.width*.6 && viewport.size.height>=120 ? viewport : CGRectNull;
}

static UIView *LAAudienceListInPage(UIView *page) {
    Class listClass=NSClassFromString(@"LynxListContainerView");
    NSMutableArray *pending=[NSMutableArray arrayWithObject:page]; UIView *list=nil; NSUInteger budget=600;
    while (pending.count && budget--) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if (view.hidden || view.alpha<.02) continue;
        if ([view isKindOfClass:listClass] && LAOnScreen(view,page) && view.bounds.size.width>=page.bounds.size.width*.6 && view.bounds.size.height>=120) {
            if (!list || view.bounds.size.width*view.bounds.size.height>list.bounds.size.width*list.bounds.size.height) list=view;
            continue;
        }
        [pending addObjectsFromArray:view.subviews];
    }
    return list;
}

static NSDictionary *LABindingForComponent(id component,id itemKey,NSDictionary *authorizedIndex,BOOL allowExplicitUID) {
    if (!component) return nil;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:component], *dicts=[NSMutableArray new]; NSUInteger budget=120;
    NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    while (pending.count && budget--) {
        id item=pending.lastObject; [pending removeLastObject];
        if ([visited containsObject:item]) continue; [visited addObject:item];
        for (NSString *key in @[@"dataset",@"lynxProps"]) {
            NSDictionary *props=DY778LAObject(LAProperty(item,key)); if (!props.count) continue;
            [dicts addObject:props];
            for (NSString *field in @[@"rankInfo",@"rank_info",@"rankItem",@"item",@"data"])
                if ([props[field] isKindOfClass:NSDictionary.class]) [dicts addObject:props[field]];
        }
        [pending addObjectsFromArray:DY778LAArray(LAProperty(item,@"children"))];
    }
    NSString *uid=DY778LAAudienceItemUID(LAProperty(component,@"itemKey") ?: itemKey,authorizedIndex,allowExplicitUID);
    if (uid) [dicts addObject:@{@"uid":uid}];
    NSMutableArray *audienceRows=[NSMutableArray arrayWithCapacity:dicts.count];
    for (NSDictionary *row in dicts) {
        NSMutableDictionary *tagged=[row mutableCopy];
        tagged[@"dy778_audience_placeholder"]=@YES;
        [audienceRows addObject:tagged];
    }
    return pending.count ? nil : DY778LAAudienceBinding(audienceRows);
}
static NSDictionary *LABindingForWrapper(UIView *wrapper,NSDictionary *authorizedIndex,BOOL allowExplicitUID) {
    return LABindingForComponent(LAProperty(wrapper,@"holdingUI") ?: LAProperty(wrapper,@"ui"),LAProperty(wrapper,@"itemKey"),authorizedIndex,allowExplicitUID);
}
static NSString *LAAudienceMetricScore(NSDictionary *entry) {
    return [entry[@"source"] isEqual:@"pk_contribution"] ? DY778LASignedInteger(entry[@"score"]) : DY778LAInteger(entry[@"score"]);
}

static NSDictionary *LAAudienceMetric(NSDictionary *native,NSDictionary *rank,NSDictionary *pushed) {
    NSArray *candidates=@[pushed ?: @{},rank ?: @{},native ?: @{}];
    for (NSDictionary *entry in candidates) if ([DY778LAText(entry[@"source"]) isEqual:@"room_contribution"] && DY778LAInteger(entry[@"score"]).length) return entry;
    for (NSDictionary *entry in candidates) if (LAAudienceMetricScore(entry).length) return entry;
    return nil;
}

static id LALynxOwner(UIView *view) {
    Class lynxClass=NSClassFromString(@"LynxView");
    for (UIView *parent=view;parent;parent=parent.superview) if ([parent isKindOfClass:lynxClass]) {
        return LAProperty(LAProperty(parent,@"templateRender"),@"uiOwner") ?:
            LAProperty(LAProperty(LAProperty(parent,@"rendererContext"),@"uiContext"),@"uiOwner");
    }
    return nil;
}
static NSArray *LAAudienceListRows(UIView *list) {
    id ui=LAProperty(list,@"ui");
    NSMutableArray *pending=[NSMutableArray arrayWithArray:DY778LAArray(LAProperty(ui,@"children"))];
    for (id cell in DY778LAArray(LAProperty(ui,@"visibleCells"))) {
        id component=LAProperty(cell,@"holdingUI") ?: LAProperty(cell,@"ui");
        if (component) [pending addObject:component];
    }

    NSDictionary *holder=DY778LAObject(LAProperty(LALynxOwner(list),@"uiHolder"));
    if (holder.count<=4000) [pending addObjectsFromArray:holder.allValues];
    NSMutableArray *rows=[NSMutableArray new];
    NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id component in pending) {
        if ([visited containsObject:component]) continue; [visited addObject:component];
        if (![component respondsToSelector:NSSelectorFromString(@"itemKey")]) continue;
        UIView *view=LAProperty(component,@"view");
        if (![view isKindOfClass:UIView.class] || view==list || ![view isDescendantOfView:list] || !LAOnScreen(view,list)) continue;
        if (view.bounds.size.width<list.bounds.size.width*.60 || view.bounds.size.height<36 || view.bounds.size.height>180) continue;
        [rows addObject:@{@"view":view,@"component":component}];
    }
    return rows;
}
@interface DY778LAAudiencePill : UIView
@property(nonatomic,strong) UILabel *label,*sourceLabel;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,copy) NSString *uid,*source;
@property(nonatomic) BOOL waiting;
- (void)updateScore:(NSString *)score source:(NSString *)source waiting:(BOOL)waiting;
@end
@implementation DY778LAAudiencePill
- (instancetype)initWithFrame:(CGRect)rect {
    if ((self=[super initWithFrame:rect])) {
        self.userInteractionEnabled=NO; self.isAccessibilityElement=YES;
        _label=[UILabel new]; _label.textAlignment=NSTextAlignmentCenter; _label.numberOfLines=2;
        _label.lineBreakMode=NSLineBreakByCharWrapping;
        _label.font=[UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold]; _label.adjustsFontSizeToFitWidth=YES; _label.minimumScaleFactor=.85;
        _sourceLabel=[UILabel new]; _sourceLabel.textAlignment=NSTextAlignmentCenter;
        _sourceLabel.font=[UIFont systemFontOfSize:9 weight:UIFontWeightMedium];
        _spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.hidesWhenStopped=YES; _spinner.transform=CGAffineTransformMakeScale(.65,.65);
        [self addSubview:_label]; [self addSubview:_sourceLabel]; [self addSubview:_spinner];
    } return self;
}
- (void)refreshColors {
    UIColor *tint=[self.source isEqual:@"pk_contribution"] ? UIColor.systemIndigoColor : UIColor.systemTealColor;
    self.backgroundColor=[tint colorWithAlphaComponent:.14]; self.label.textColor=[self.label.text hasPrefix:@"-"] ? UIColor.systemRedColor : UIColor.labelColor;
    self.sourceLabel.textColor=UIColor.secondaryLabelColor; self.spinner.color=tint;
}
- (void)updateScore:(NSString *)score source:(NSString *)source waiting:(BOOL)waiting {
    self.source=source; self.waiting=waiting;
    NSString *text=score.length ? [DY778LAGroupedNumber(score) stringByAppendingString:@" 分"] : waiting ? @"获取中" : @"未公开";
    self.sourceLabel.text=[source isEqual:@"pk_contribution"] ? @"本场PK" : @"房间贡献";
    if (![self.label.text isEqual:text]) {
        if (self.window && self.label.text.length && !UIAccessibilityIsReduceMotionEnabled())
            [UIView transitionWithView:self.label duration:.18 options:UIViewAnimationOptionTransitionCrossDissolve|UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{ self.label.text=text; } completion:nil];
        else self.label.text=text;
    }
    if (waiting && self.window) [self.spinner startAnimating]; else [self.spinner stopAnimating];
    self.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",self.sourceLabel.text,text];
    [self refreshColors]; [self setNeedsLayout];
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.waiting && self.window) [self.spinner startAnimating]; else [self.spinner stopAnimating]; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self refreshColors]; }
- (void)layoutSubviews {
    [super layoutSubviews]; self.layer.cornerRadius=self.bounds.size.height/2;
    CGFloat left=self.waiting ? 23 : 6; self.spinner.center=CGPointMake(12,(self.bounds.size.height-12)/2);
    self.label.frame=CGRectMake(left,3,self.bounds.size.width-left-6,self.bounds.size.height-17);
    self.sourceLabel.frame=CGRectMake(5,self.bounds.size.height-14,self.bounds.size.width-10,11);
}
@end
static void LAClearWrapper(UIView *wrapper) {
    [objc_getAssociatedObject(wrapper,&LADecorationKey) removeFromSuperview];
    objc_setAssociatedObject(wrapper,&LADecorationKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static CGRect LAGutter(UIView *row,CGFloat width,CGFloat height) {
    NSMutableArray *occupied=[NSMutableArray new], *views=[NSMutableArray arrayWithArray:row.subviews]; NSUInteger budget=160;
    while (views.count && budget--) {
        UIView *v=views.lastObject; [views removeLastObject];
        if (v.hidden || v.alpha<.02 || [v isKindOfClass:DY778LAAudiencePill.class]) continue;
        CGRect frame=[v convertRect:v.bounds toView:row];
        BOOL text=[v isKindOfClass:UILabel.class] || [v isKindOfClass:UITextView.class] || LAProperty(v,@"textRenderer")!=nil;
        BOOL image=[v isKindOfClass:UIImageView.class] && [(UIImageView *)v image]!=nil;
        BOOL control=[v isKindOfClass:UIControl.class] && !LAAudienceBackgroundImage(frame,row.bounds,NO);
        if (image && LAAudienceBackgroundImage(frame,row.bounds,v.userInteractionEnabled)) image=NO;
        if (text || image || control) {
            CGRect ink=text ? LAViewInkBounds(v) : v.bounds;
            if (!CGRectIsEmpty(ink)) [occupied addObject:[NSValue valueWithCGRect:[v convertRect:ink toView:row]]];
        }
        [views addObjectsFromArray:v.subviews];
    }
    return views.count ? CGRectNull : LAAudiencePillFrame(row.bounds,width,height,occupied);
}

static NSArray *LAAudienceSnapshot(NSDictionary *response) {
    NSMutableArray *rows=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];
    for (id value in DY778LAArray(DY778LAObject(response[@"data"])[@"ranks"])) {
        NSDictionary *raw=DY778LAObject(value), *user=DY778LAObject(raw[@"user"] ?: raw[@"simple_user"] ?: raw);
        NSMutableDictionary *row=[DY778LAUser(user) mutableCopy]; NSString *uid=DY778LAIdentifier(row[@"uid"]);
        if (!uid || [seen containsObject:uid]) continue; [seen addObject:uid];
        BOOL hidden=NO;

        for (NSDictionary *privacy in @[raw,user]) for (NSString *flag in @[@"is_hidden",@"isHidden",@"profile_hidden",@"profileHidden",@"is_anonymous"])
            hidden |= [DY778LAText(privacy[flag]) boolValue];
        row[@"rank"]=DY778LAIdentifier(raw[@"rank"]) ?: [@(rows.count+1) stringValue]; row[@"hidden"]=@(hidden);
        [row addEntriesFromDictionary:DY778LAAudienceProfileFields(raw,user)];
        if (hidden) { row[@"name"]=@"隐身用户"; row[@"avatarURLs"]=@[]; row[@"sec"]=@""; }
        [rows addObject:row]; if (rows.count==9) break;
    }
    return rows;
}
static NSArray *LAAudienceFallbackRows(NSArray *snapshot,NSDictionary *rank,NSDictionary *pushed,BOOL waiting) {
    NSMutableArray *rows=[NSMutableArray new];
    for (NSDictionary *entry in snapshot) {
        NSString *uid=DY778LAIdentifier(entry[@"uid"]); if (!uid) continue;
        NSMutableDictionary *row=[entry mutableCopy];
        BOOL hidden=[entry[@"hidden"] boolValue] || [rank[uid][@"hidden"] boolValue] || [pushed[uid][@"hidden"] boolValue];
        row[@"hidden"]=@(hidden);
        NSDictionary *metric=hidden ? nil : LAAudienceMetric(nil,rank[uid],pushed[uid]);
        row[@"contribution"]=LAAudienceMetricScore(metric);
        row[@"pending"]=@(!hidden && waiting && ![row[@"contribution"] length]);
        row[@"source"]=DY778LAText(metric[@"source"]);
        row[@"sourceLabel"]=[metric[@"source"] isEqual:@"pk_contribution"] ? @"本场PK" : @"房间贡献";
        [rows addObject:row];
    }
    return rows;
}

@interface DY778LAAudienceCell : DY778LAContributorCell
@property(nonatomic,copy) NSDictionary *audienceRow;
@end
@implementation DY778LAAudienceCell
- (void)prepareForReuse { [super prepareForReuse]; self.audienceRow=nil; }
@end

@interface DY778LARoomGiftList : UIView <UITableViewDelegate,UITableViewDataSource>
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) UILabel *info,*empty;
@property(nonatomic,strong) UIButton *back;
@property(nonatomic,weak) DY778LAGiftLedger *ledger;
@property(nonatomic,copy) NSArray *rows;
@property(nonatomic,copy) NSString *senderKey;
@property(nonatomic,strong) NSDate *stamp;
@property(nonatomic) NSTimeInterval nextUpdate;
@property(nonatomic) BOOL incomplete;
@property(nonatomic) CGFloat savedOffset;
@end
@implementation DY778LARoomGiftList
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        _info=[UILabel new]; _info.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        _info.textColor=UIColor.secondaryLabelColor; _info.numberOfLines=2;
        _back=[UIButton buttonWithType:UIButtonTypeSystem]; [_back setTitle:@"‹ 返回本地榜" forState:UIControlStateNormal];
        _back.tintColor=DY778Accent(); _back.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        [_back addTarget:self action:@selector(returnToList) forControlEvents:UIControlEventTouchUpInside]; _back.hidden=YES;
        _empty=[UILabel new]; _empty.numberOfLines=0; _empty.textAlignment=NSTextAlignmentCenter;
        _empty.font=[UIFont systemFontOfSize:14]; _empty.textColor=UIColor.secondaryLabelColor;
        _table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _table.delegate=self; _table.dataSource=self; _table.backgroundColor=UIColor.clearColor;
        _table.rowHeight=UITableViewAutomaticDimension; _table.estimatedRowHeight=70;
        _table.separatorStyle=UITableViewCellSeparatorStyleNone;
        [_table registerClass:DY778LAContributorCell.class forCellReuseIdentifier:@"localSender"];
        _table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
        _table.refreshControl=[UIRefreshControl new];
        [_table.refreshControl addTarget:self action:@selector(refreshNow) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_info]; [self addSubview:_back]; [self addSubview:_table];
    } return self;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat width=self.bounds.size.width, left=self.back.hidden ? 14 : 116;
    self.back.frame=CGRectMake(6,0,106,44);
    self.info.frame=CGRectMake(left,0,MAX(0,width-left-10),44);
    self.table.frame=CGRectMake(0,44,width,MAX(0,self.bounds.size.height-44));
}
- (void)refreshNow { self.nextUpdate=0; [self showLedger:self.ledger]; [self.table.refreshControl endRefreshing]; }
- (void)returnToList {
    self.senderKey=nil; [self refreshNow]; [self.table layoutIfNeeded];
    CGFloat maxY=MAX(0,self.table.contentSize.height-self.table.bounds.size.height);
    self.table.contentOffset=CGPointMake(0,MIN(maxY,self.savedOffset));
}
- (void)showLedger:(DY778LAGiftLedger *)ledger {
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    BOOL changed=self.ledger!=ledger || (!ledger && self.rows.count);
    if (!changed && self.nextUpdate>0 && (now<self.nextUpdate || self.table.dragging || self.table.decelerating)) return;
    if (!changed && self.nextUpdate>0 && self.stamp==ledger.updated && self.incomplete==ledger.incomplete) return;
    if (changed) { self.senderKey=nil; self.savedOffset=0; }
    self.ledger=ledger; self.nextUpdate=now+2; self.stamp=ledger.updated;
    NSArray *senders=ledger.roomSenderRows ?: @[]; NSDictionary *selected=nil;
    if (self.senderKey.length) for (NSDictionary *row in senders) if ([row[@"ledgerKey"] isEqual:self.senderKey]) { selected=row; break; }
    self.incomplete=ledger.incomplete;
    if (!selected) self.senderKey=nil;
    self.back.hidden=!selected;
    NSString *name=DY778LAText(selected[@"name"]);
    self.info.text=selected ? [NSString stringWithFormat:@"%@ · 共 %@ 钻",name.length ? name : @"观众",DY778LAGroupedNumber(selected[@"contribution"])] :
        self.incomplete ? @"仅统计本机入场后收到的礼物，部分消息缺失" : @"仅统计本机入场后收到的礼物，点送礼值看明细";
    self.empty.text=ledger ? @"入场后暂未收到可统计的礼物" : @"正在确认本房间…";
    NSArray *next=selected ? selected[@"gifts"] : senders;
    if (![self.rows isEqual:next]) {
        self.rows=next;
        [UIView performWithoutAnimation:^{ [self.table reloadData]; }];
    }
    self.table.backgroundView=next.count ? nil : self.empty;
    [self setNeedsLayout];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.rows.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    NSDictionary *row=self.rows[path.row];
    if (!self.senderKey.length) {
        DY778LAContributorCell *sender=[table dequeueReusableCellWithIdentifier:@"localSender" forIndexPath:path];
        NSMutableDictionary *display=[row mutableCopy];
        display[@"groupLabel"]=[NSString stringWithFormat:@"%lu 种礼物",(unsigned long)[row[@"gifts"] count]];
        display[@"sourceLabel"]=@"查看明细 ›";
        if (![DY778LAText(row[@"name"]) length]) display[@"name"]=@"观众";
        [sender bind:display avatarURLs:[row[@"hidden"] boolValue] ? @[] : DY778LAArray(row[@"avatarURLs"])
                 rank:[@(path.row+1) stringValue] pk:NO];
        sender.accessibilityTraits|=UIAccessibilityTraitButton;
        sender.accessibilityHint=@"查看该观众送出的礼物、数量和送礼值";
        return sender;
    }
    NSString *key=@"gift";
    UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:key];
    if (!cell) {
        cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:key];
        cell.backgroundColor=UIColor.clearColor; cell.textLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        cell.detailTextLabel.font=[UIFont systemFontOfSize:12]; cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
        cell.selectionStyle=UITableViewCellSelectionStyleNone;
        UILabel *value=[UILabel new]; value.textColor=DY778Accent(); value.textAlignment=NSTextAlignmentRight;
        value.font=[UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold]; value.adjustsFontSizeToFitWidth=YES;
        value.minimumScaleFactor=.65; cell.accessoryView=value;
    }
    NSString *name=DY778LAText(row[@"name"]);
    cell.textLabel.text=name.length ? name : @"未命名礼物";
    NSString *unit=DY778LAText(row[@"unit"]);
    cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ 件 · %@",DY778LAGroupedNumber(row[@"count"]),
        unit.length ? [NSString stringWithFormat:@"%@%@ 钻/件",[row[@"unitSource"] isEqual:@"catalog"] ? @"参考价 " : @"",unit] : @"按各次单价合计"];
    UILabel *value=(UILabel *)cell.accessoryView;
    value.text=[DY778LAGroupedNumber(row[@"total"]) stringByAppendingString:@" 钻"];
    [value sizeToFit]; value.frame=CGRectMake(0,0,MIN(value.bounds.size.width+4,table.bounds.size.width*.48),44);
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (self.senderKey || (NSUInteger)path.row>=self.rows.count) return;
    self.savedOffset=MAX(0,table.contentOffset.y); self.senderKey=self.rows[path.row][@"ledgerKey"];
    [self refreshNow]; table.contentOffset=CGPointZero;
}
@end

@interface DY778LAAudienceFallback : UIView <UITableViewDataSource,UITableViewDelegate,UIGestureRecognizerDelegate>
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) UITapGestureRecognizer *profileTap;
@property(nonatomic,weak) DY778LAAudienceCell *touchedCell;
@property(nonatomic,copy) NSDictionary *touchedRow;
@property(nonatomic,copy) NSString *profileMessage;
@property(nonatomic) NSTimeInterval profileMessageUntil;
@property(nonatomic,strong) DY778LAStateView *state;
@property(nonatomic,strong) UILabel *caption;
@property(nonatomic,copy) NSDictionary *displayPreferences;
@property(nonatomic) BOOL displayOnlyUpdate;
@property(nonatomic,strong) UIButton *original,*retry,*alternate;
@property(nonatomic,strong) DY778LARoomGiftList *giftList;
@property(nonatomic) BOOL localMode;
@property(nonatomic,copy) dispatch_block_t switchRank;
- (void)updateRoomGifts:(UIView *)sheet room:(NSString *)room;
@property(nonatomic,copy) NSArray *officialRows,*rows;
@property(nonatomic,copy) dispatch_block_t refresh,showOriginal,loadMore;
@property(nonatomic,copy) void (^openProfile)(NSDictionary *);
@property(nonatomic) BOOL hasMore,loadingMore;
@property(nonatomic) BOOL originalMode;
- (void)updateRows:(NSArray *)rows loading:(BOOL)loading failed:(BOOL)failed authMissing:(BOOL)authMissing;
- (void)updateDisplayedRows:(NSArray *)rows;

- (void)updateContextWaiting:(BOOL)waiting;
- (void)adoptHostStyle:(UIView *)view;
- (void)showProfileMessage:(NSString *)message;
@end
@implementation DY778LAAudienceFallback
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        objc_setAssociatedObject(self,LAAudienceOverlayMarker,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        self.clipsToBounds=YES; self.backgroundColor=UIColor.systemBackgroundColor;
        _caption=[UILabel new]; _caption.font=[UIFont systemFontOfSize:11 weight:UIFontWeightMedium]; _caption.textColor=UIColor.secondaryLabelColor;
        _original=[UIButton buttonWithType:UIButtonTypeSystem]; [_original setTitle:@"原榜" forState:UIControlStateNormal];
        _original.accessibilityLabel=@"返回原始观众榜"; [_original addTarget:self action:@selector(originalPressed) forControlEvents:UIControlEventTouchUpInside];
        _retry=[UIButton buttonWithType:UIButtonTypeSystem]; [_retry setTitle:@"刷新" forState:UIControlStateNormal];
        _retry.accessibilityLabel=@"刷新在线观众贡献"; [_retry addTarget:self action:@selector(refreshPressed) forControlEvents:UIControlEventTouchUpInside];
        _alternate=[UIButton buttonWithType:UIButtonTypeSystem];
        [_alternate addTarget:self action:@selector(switchPressed) forControlEvents:UIControlEventTouchUpInside];
        _alternate.hidden=YES; [self addSubview:_alternate]; _caption.numberOfLines=2;
        for (UIButton *button in @[_original,_retry,_alternate]) {
            button.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; button.tintColor=DY778Accent();
            button.backgroundColor=[DY778Accent() colorWithAlphaComponent:.14]; button.layer.cornerRadius=16;
            button.layer.cornerCurve=kCACornerCurveContinuous;
        }
        _table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain]; _table.dataSource=self; _table.delegate=self;
        _table.backgroundColor=UIColor.clearColor; _table.separatorStyle=UITableViewCellSeparatorStyleNone; _table.rowHeight=UITableViewAutomaticDimension; _table.estimatedRowHeight=70;
        _table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
        [self installProfileTap];
        if (@available(iOS 15.0,*)) _table.sectionHeaderTopPadding=0;
        [_table registerClass:DY778LAAudienceCell.class forCellReuseIdentifier:@"audience"];
        _table.refreshControl=[UIRefreshControl new]; [_table.refreshControl addTarget:self action:@selector(refreshPressed) forControlEvents:UIControlEventValueChanged];
        _state=[DY778LAStateView new];
        [self addSubview:_caption]; [self addSubview:_original]; [self addSubview:_retry]; [self addSubview:_table];
        _displayPreferences=DY778LADisplaySnapshot();
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(displayChanged:) name:DY778PreferencesChangedNotification object:nil];
    } return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)displayChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self displayChanged:note]; }); return; }
    NSDictionary *next=DY778LADisplaySnapshot(); if ([next isEqual:self.displayPreferences]) return; self.displayPreferences=next;
    self.touchedCell=nil; self.touchedRow=nil; self.displayOnlyUpdate=YES;
    [UIView performWithoutAnimation:^{ [self.table reloadData]; [self.table layoutIfNeeded]; }];
    self.displayOnlyUpdate=NO;
}

- (void)showProfileMessage:(NSString *)message {
    self.profileMessage=message; self.profileMessageUntil=NSProcessInfo.processInfo.systemUptime+4;
    self.caption.text=message;
}
- (void)installProfileTap {
    if (self.profileTap) return;
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(profileTapped:)];

    tap.cancelsTouchesInView=YES; tap.delaysTouchesBegan=NO; tap.delaysTouchesEnded=YES; tap.delegate=self;

    [tap requireGestureRecognizerToFail:self.table.panGestureRecognizer];
    [self.table addGestureRecognizer:tap]; self.profileTap=tap;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (gesture!=self.profileTap) return NO;
    self.touchedCell=nil; self.touchedRow=nil;
    if (self.originalMode || !self.window || self.table.dragging || self.table.decelerating) return NO;
    if (![touch.view isDescendantOfView:self.table]) return NO;
    NSIndexPath *path=[self.table indexPathForRowAtPoint:[touch locationInView:self.table]];
    if (!path || path.section!=0 || path.row<0 || (NSUInteger)path.row>=self.rows.count) return NO;
    DY778LAAudienceCell *cell=(id)[self.table cellForRowAtIndexPath:path];
    if (![cell isKindOfClass:DY778LAAudienceCell.class] || !cell.audienceRow) return NO;
    self.touchedCell=cell; self.touchedRow=cell.audienceRow;
     return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return gesture==self.profileTap && [other isKindOfClass:UITapGestureRecognizer.class];
}
- (void)profileTapped:(UITapGestureRecognizer *)tap {
    if (tap!=self.profileTap || tap.state!=UIGestureRecognizerStateRecognized) return;
    DY778LAAudienceCell *cell=self.touchedCell; NSDictionary *rendered=self.touchedRow;
    self.touchedCell=nil; self.touchedRow=nil;
    if (self.originalMode || !self.window || self.table.dragging || self.table.decelerating || !rendered) return;
    NSIndexPath *path=[self.table indexPathForRowAtPoint:[tap locationInView:self.table]];
    if (!path || path.section!=0 || path.row<0 || (NSUInteger)path.row>=self.rows.count ||
        [self.table cellForRowAtIndexPath:path]!=cell ||
        ![DY778LAText(cell.audienceRow[@"uid"]) isEqual:DY778LAText(rendered[@"uid"])] ||
        ![DY778LAText(cell.audienceRow[@"sec"]) isEqual:DY778LAText(rendered[@"sec"])]) {
        [self showProfileMessage:@"榜单刚刚更新，请再点一次"]; return;
    }

    if (self.openProfile) self.openProfile(rendered);
}

- (void)adoptHostStyle:(UIView *)view {
    self.overrideUserInterfaceStyle=view.traitCollection.userInterfaceStyle;
    self.backgroundColor=UIColor.systemBackgroundColor;

    NSUInteger depth=0;
    for (UIView *parent=view;parent && ![parent isKindOfClass:UIWindow.class] && depth++<8;parent=parent.superview) {
        UIColor *color=[parent.backgroundColor resolvedColorWithTraitCollection:parent.traitCollection];
        CGFloat r=0,g=0,b=0,a=0;
        if (![color getRed:&r green:&g blue:&b alpha:&a] || a<.98) continue;
        self.overrideUserInterfaceStyle=(.2126*r+.7152*g+.0722*b)>.45 ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
        self.backgroundColor=color; break;
    }
    if (self.originalMode) self.backgroundColor=UIColor.clearColor;
}
- (void)updateRoomGifts:(UIView *)sheet room:(NSString *)room {
    if (!self.giftList) { self.giftList=[DY778LARoomGiftList new]; [self addSubview:self.giftList]; [self setNeedsLayout]; }
    self.caption.text=@"本地礼物榜";
    [self.giftList showLedger:DY778LARoomGifts(sheet,room)];
}
- (void)switchPressed { if (self.switchRank) self.switchRank(); }
- (void)setOriginalMode:(BOOL)originalMode {
    _originalMode=originalMode;
    BOOL front=DY778Bool(@"liveAnalysis.audienceValues");
    self.alternate.hidden=!front || !DY778Bool(@"liveAnalysis.localGiftRank");
    [self.alternate setTitle:self.localMode ? @"前 9" : @"本地榜" forState:UIControlStateNormal];
    if (!self.localMode && self.giftList) { [self.giftList removeFromSuperview]; self.giftList=nil; }
    self.table.hidden=originalMode || self.localMode; self.caption.hidden=originalMode; self.retry.hidden=originalMode;
    [self.original setTitle:originalMode ? (front ? @"前9送礼值" : @"本地榜") : @"原榜" forState:UIControlStateNormal];
    self.original.backgroundColor=originalMode ? UIColor.secondarySystemBackgroundColor : [DY778Accent() colorWithAlphaComponent:.14];
    self.original.accessibilityLabel=originalMode ? (front ? @"切换并刷新在线观众前9送礼值" : @"切换到本地礼物榜") : @"查看原始观众榜";
    self.alternate.backgroundColor=self.original.backgroundColor;
    self.retry.accessibilityLabel=self.localMode ? @"刷新本地礼物榜" : @"刷新在线观众贡献";
    if (originalMode || self.localMode) [self.table.refreshControl endRefreshing];
    [self setNeedsLayout];
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.originalMode) return CGRectContainsPoint(self.original.frame,point) || (!self.alternate.hidden && CGRectContainsPoint(self.alternate.frame,point));
    return [super pointInside:point withEvent:event];
}
- (void)layoutSubviews { [super layoutSubviews];
    CGFloat width=self.bounds.size.width; self.caption.frame=CGRectMake(12,0,MAX(0,width-(self.alternate.hidden ? 140 : 202)),48);
    self.giftList.frame=CGRectMake(0,48,width,MAX(0,self.bounds.size.height-48));
    self.alternate.frame=CGRectMake(MAX(2,width-188),self.originalMode ? MAX(0,self.bounds.size.height-44) : 8,56,32);
    self.retry.frame=CGRectMake(width-126,8,54,32);
    self.original.frame=self.originalMode ? CGRectMake(MAX(8,width-126),MAX(0,self.bounds.size.height-44),114,32) : CGRectMake(width-66,8,54,32);
    self.table.frame=CGRectMake(0,48,width,MAX(0,self.bounds.size.height-48));
}

- (void)originalPressed { if (self.showOriginal) self.showOriginal(); }
- (void)refreshPressed { if (self.localMode) [self.giftList refreshNow]; else if (self.refresh) self.refresh(); }
- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (!self.displayOnlyUpdate && self.rows.count && self.hasMore && !self.loadingMore && scroll.contentOffset.y+scroll.bounds.size.height>=scroll.contentSize.height-180 && self.loadMore) self.loadMore();
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.rows.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    DY778LAAudienceCell *cell=[table dequeueReusableCellWithIdentifier:@"audience" forIndexPath:path];
    NSDictionary *row=self.rows[path.row];
    cell.audienceRow=row;
    cell.accessibilityTraits|=UIAccessibilityTraitButton; cell.accessibilityHint=[row[@"profileUnavailable"] boolValue] ? @"暂无可打开的主页资料" : @"点按查看该用户主页";
    [cell bind:row avatarURLs:DY778LAArray(row[@"avatarURLs"]) rank:DY778LAText(row[@"rank"]) pk:[row[@"source"] isEqual:@"pk_contribution"]];
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (self.originalMode || table!=self.table || path.section!=0 || path.row<0 || (NSUInteger)path.row>=self.rows.count) return;
    DY778LAAudienceCell *cell=(id)[table cellForRowAtIndexPath:path];
    NSDictionary *row=[cell isKindOfClass:DY778LAAudienceCell.class] ? cell.audienceRow : nil;

    if (self.profileTap.state==UIGestureRecognizerStateRecognized) return;

    if (row && self.openProfile) self.openProfile(row);
}
- (void)updateContextWaiting:(BOOL)waiting {
    [self updateRows:@[] loading:waiting failed:!waiting authMissing:NO];
    self.caption.text=waiting ? @"正在确认本房间…" : @"暂未确认本房间";
    [self.state setTitle:waiting ? @"正在连接本房间贡献数据" : @"本房间信息暂未就绪"
        detail:waiting ? @"确认后将按用户显示贡献值" : @"可刷新重试，或返回原榜查看" loading:waiting];
}
- (void)updateDisplayedRows:(NSArray *)rows {
    NSArray *next=[rows isKindOfClass:NSArray.class] ? [rows copy] : @[];
    if (![self.rows isEqual:next]) {
        BOOL first=!self.rows.count && next.count;
        NSArray *oldIDs=[self.rows valueForKey:@"uid"], *newIDs=[next valueForKey:@"uid"];
        BOOL reordered=![oldIDs isEqual:newIDs];
        if (reordered && (self.table.dragging || self.table.decelerating)) return;
        if (reordered) {
            NSIndexPath *firstPath=[self.table.indexPathsForVisibleRows sortedArrayUsingSelector:@selector(compare:)].firstObject;
            NSString *top=firstPath && firstPath.row>=0 && (NSUInteger)firstPath.row<self.rows.count ? self.rows[firstPath.row][@"uid"] : nil;
            CGFloat distance=firstPath ? self.table.contentOffset.y-CGRectGetMinY([self.table rectForRowAtIndexPath:firstPath]) : 0;
            self.rows=next; [self.table reloadData]; [self.table layoutIfNeeded];
            BOOL atTop=self.table.contentOffset.y<=0 || (firstPath.row==0 && distance<=0);
            NSUInteger position=top && !atTop ? [newIDs indexOfObject:top] : NSNotFound;
            if (position!=NSNotFound) {
                CGFloat y=CGRectGetMinY([self.table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:position inSection:0]])+distance;
                self.table.contentOffset=CGPointMake(0,MAX(0,MIN(y,self.table.contentSize.height-self.table.bounds.size.height)));
            }
        } else {
            self.rows=next;
            for (NSIndexPath *path in self.table.indexPathsForVisibleRows) if (path.row>=0 && (NSUInteger)path.row<next.count) {
                DY778LAAudienceCell *cell=(id)[self.table cellForRowAtIndexPath:path]; NSDictionary *row=next[path.row];
                cell.audienceRow=row;
                [cell bind:row avatarURLs:DY778LAArray(row[@"avatarURLs"]) rank:DY778LAText(row[@"rank"]) pk:[row[@"source"] isEqual:@"pk_contribution"]];
            }
        }
        if (first && !UIAccessibilityIsReduceMotionEnabled()) {
            self.table.alpha=0; [UIView animateWithDuration:.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{ self.table.alpha=1; } completion:nil];
        }
    }
    self.table.backgroundView=self.rows.count ? nil : self.state;
}
- (void)updateRows:(NSArray *)rows loading:(BOOL)loading failed:(BOOL)failed authMissing:(BOOL)authMissing {
    self.retry.enabled=!loading && !self.loadingMore;
    self.caption.text=self.profileMessage.length && NSProcessInfo.processInfo.systemUptime<self.profileMessageUntil ? self.profileMessage :
        loading ? (self.rows.count ? @"正在刷新前9名…" : @"正在读取前9名…") : failed || authMissing ? @"刷新未完成，可重试" : @"在线观众 · 前9送礼值";
    if (!loading) [self.table.refreshControl endRefreshing];
    self.officialRows=[rows isKindOfClass:NSArray.class] ? [rows copy] : @[];
    [self updateDisplayedRows:self.officialRows];
    if (!self.rows.count) [self.state setTitle:loading ? @"正在读取在线观众" : authMissing ? @"登录状态暂不可用" : failed ? @"观众列表读取失败" : @"暂无在线观众数据"
        detail:loading ? @"正在连接本房间贡献数据" : authMissing ? @"可刷新重试，或返回原榜查看" : failed ? @"点击刷新重试，或返回原榜查看" : @"下拉刷新，查看最新观众" loading:loading];
}
@end

@interface DY778LAAudienceSheet : NSObject
@property(nonatomic,weak) UIView *sheet,*page;
@property(nonatomic,weak) id container;
@property(nonatomic,weak) id fragment;
@property(nonatomic,copy) NSString *room,*owner,*anchor,*anchorSec,*pushAnchor;
@property(nonatomic) NSUInteger revision, ticket;
@property(nonatomic,strong) NSHashTable<UIView *> *decorated;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) DY778LAClient *client;
@property(nonatomic,strong) DY778LAPush *push;
@property(nonatomic,copy) NSDictionary *scores;
@property(nonatomic,copy) NSArray *snapshot,*pendingRows;
@property(nonatomic) NSUInteger nextOffset,pageOffset,refreshTarget,pageFailures;
@property(nonatomic) BOOL hasMore,loadingMore,inFlight;
@property(nonatomic) NSTimeInterval retryAt,requestDeadline;
@property(nonatomic,strong) DY778LAAudienceFallback *fallback;
@property(nonatomic,weak) UIView *fallbackSlot;
@property(nonatomic) BOOL slotInteraction,slotAccessibility,prefersOriginal,prefersLocal;
@property(nonatomic) BOOL openingProfile;
@property(nonatomic) BOOL opened,requested,loading,authMissing,readFailed,stopped,contextMissing,ticking;
@property(nonatomic) NSTimeInterval created,lastVisible,lastRequest;
@property(nonatomic) NSTimeInterval loadingDeadline,contextDeadline;
@end
@implementation DY778LAAudienceSheet
- (void)clearRows { for (UIView *v in self.decorated.allObjects) LAClearWrapper(v); [self.decorated removeAllObjects]; }
- (void)leaveTab {
    [self removeFallback]; self.snapshot=nil; self.page=nil; self.pendingRows=nil;
    self.nextOffset=0; self.pageOffset=0; self.hasMore=NO; self.loadingMore=NO; self.inFlight=NO; self.retryAt=0; self.requestDeadline=0;
    if (self.opened || self.loading || self.authMissing) { self.ticket++; [self.client cancel]; [self.push close]; self.push=nil; self.scores=nil; self.loading=NO; self.loadingDeadline=0; self.authMissing=NO; self.readFailed=NO; self.requested=NO; self.opened=NO; }
    [self clearRows];
}
- (void)stop {  self.stopped=YES; [self.timer invalidate]; self.timer=nil; [self leaveTab]; [LAActiveAudienceSheets removeObject:self]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [self removeFallback]; [_timer invalidate]; [_client cancel]; [_push close]; for (UIView *v in _decorated.allObjects) LAClearWrapper(v); }
- (void)start {

    NSString *preferred=DY778String(@"liveAnalysis.audienceDefault");
    self.prefersOriginal=[preferred isEqual:@"original"];
    self.prefersLocal=!self.prefersOriginal && DY778Bool(@"liveAnalysis.localGiftRank") &&
        ([preferred isEqual:@"local"] || !DY778Bool(@"liveAnalysis.audienceValues"));
    self.owner=DY778CurrentAccountID() ?: @""; self.revision=DY778LACredentialRevision(); self.created=NSProcessInfo.processInfo.systemUptime;
    self.contextDeadline=self.created+8;
    if (!LAActiveAudienceSheets) LAActiveAudienceSheets=[NSHashTable weakObjectsHashTable]; [LAActiveAudienceSheets addObject:self];
    self.decorated=[NSHashTable weakObjectsHashTable]; self.client=[DY778LAClient new]; __weak typeof(self) weak=self;
    self.timer=[NSTimer timerWithTimeInterval:.4 repeats:YES block:^(NSTimer *timer){ if (weak) [weak tick]; else [timer invalidate]; }];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes]; [self tick];
}
- (void)connectPush {
    if (!self.room.length || (self.push && [self.pushAnchor ?: @"" isEqual:self.anchor ?: @""])) return;
    [self.push close]; self.pushAnchor=self.anchor;
    self.push=[DY778LAPush new];
    __weak typeof(self) weak=self; __weak DY778LAPush *connection=self.push;
    self.push.changed=^{
        if (!weak.opened || weak.push!=connection) return;
        [weak tick];
    };
    [self.push connectAudienceRoom:self.room anchor:self.anchor];
}
- (void)loadScores:(NSString *)anchor {
    if (self.requested) return;
    self.requested=anchor.length>0; self.anchor=anchor;
    if (!self.loadingDeadline) self.loadingDeadline=NSProcessInfo.processInfo.systemUptime+45;
    self.loading=YES; [self connectPush];
    if (!anchor.length) {  return; }
    self.pendingRows=@[]; self.pageOffset=0; self.pageFailures=0; self.retryAt=0;
    self.refreshTarget=9;
    [self requestAudiencePage];
}
- (void)requestAudiencePage {
    if (self.inFlight || self.stopped || !self.opened || !self.anchor.length) return;
    self.inFlight=YES; self.retryAt=0; self.requestDeadline=NSProcessInfo.processInfo.systemUptime+28;

    NSUInteger ticket=++self.ticket, offset=self.pageOffset; NSString *room=self.room; __weak typeof(self) weak=self;
    [self.client get:@"audience" params:@{@"room_id":room,@"anchor_id":self.anchor,@"rank_type":@"30",@"sec_anchor_id":self.anchorSec ?: @"",@"count":@"9",@"offset":[@(offset) stringValue],@"req_from":@"2"} completion:^(NSDictionary *response,NSError *error) {
        if (!weak || weak.stopped || !weak.opened || weak.ticket!=ticket || ![weak.room isEqual:room]) return;
        weak.inFlight=NO; weak.requestDeadline=0;
        NSString *type=DY778LAInteger(DY778LAObject(response[@"data"])[@"rank_type"] ?: response[@"dy778_rank_type"]);
        if (error || !DY778LAAudienceResponseMatches(response,room) || (type.length && ![type isEqual:@"30"])) {
            [weak audiencePageFailed:error]; [weak tick]; return;
        }

        weak.authMissing=NO; weak.readFailed=NO; weak.pageFailures=0;
        NSDictionary *data=DY778LAObject(response[@"data"]), *incoming=DY778LAAudienceScoreIndex(response);
        NSMutableDictionary *scores=[weak.scores mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *uid in incoming) {
            NSDictionary *fresh=incoming[uid], *old=scores[uid];

            NSMutableDictionary *entry=[fresh mutableCopy];
            if (![fresh[@"hidden"] boolValue] && ![old[@"hidden"] boolValue] && !DY778LAInteger(fresh[@"score"]).length && DY778LAInteger(old[@"score"]).length)
                for (NSString *key in @[@"score",@"source",@"sourceLabel"]) if (old[key]) entry[key]=old[key];
            scores[uid]=entry;
        }
        NSMutableArray *rows=[weak.pendingRows mutableCopy] ?: [NSMutableArray new];
        NSMutableSet *seen=[NSMutableSet setWithArray:[rows valueForKey:@"uid"]]; NSUInteger added=0;
        for (NSDictionary *row in LAAudienceSnapshot(response)) {
            if ([seen containsObject:row[@"uid"]]) continue;
            [seen addObject:row[@"uid"]]; [rows addObject:row]; added++;
            if (rows.count>=9) break;
        }
        weak.pendingRows=rows; weak.scores=scores;
        NSUInteger count=DY778LAArray(data[@"ranks"]).count;
        NSUInteger next=offset+count;
        NSString *serverOffset=DY778LAInteger(data[@"offset"] ?: data[@"next_offset"]);
        uint64_t cursor=strtoull(serverOffset.UTF8String,NULL,10);
        if (cursor>offset && cursor<=9) next=(NSUInteger)cursor;
        BOOL more=[DY778LAText(data[@"has_more"]) boolValue];
        more=more && added>0 && next>offset && next<9 && rows.count<9;
        weak.pageOffset=next;
        if (more && rows.count<weak.refreshTarget) { [weak requestAudiencePage]; [weak tick]; return; }
        weak.snapshot=rows; weak.pendingRows=nil; weak.nextOffset=next; weak.hasMore=more;
        weak.loading=NO; weak.loadingMore=NO; weak.retryAt=0; weak.lastRequest=NSProcessInfo.processInfo.systemUptime;

        NSMutableDictionary *visible=[NSMutableDictionary new];
        for (NSDictionary *row in rows) if (scores[row[@"uid"]]) visible[row[@"uid"]]=scores[row[@"uid"]];
        weak.scores=visible; [weak tick];
    }];
}
- (void)audiencePageFailed:(NSError *)error {

    self.authMissing=error.code==401 && [error.domain isEqual:@"DY778.LiveAnalysis"];
    self.readFailed=!self.authMissing;
    BOOL retry=error && ![@[@401,@403,@409,@429] containsObject:@(error.code)] && self.pageFailures<2;
    self.loading=NO; self.loadingMore=NO;
    if (retry) { self.pageFailures++; self.retryAt=NSProcessInfo.processInfo.systemUptime+(self.pageFailures==1 ? 2 : 5); }
    else { self.pendingRows=nil; self.retryAt=0; }
}
- (void)loadMoreScores {
    if (self.stopped || !self.opened || self.loading || self.loadingMore || self.inFlight || self.retryAt || !self.hasMore) return;
    self.loadingMore=YES; self.readFailed=NO; self.pageFailures=0;
    self.pendingRows=self.snapshot; self.pageOffset=self.nextOffset; self.refreshTarget=self.snapshot.count+1;
    self.lastRequest=NSProcessInfo.processInfo.systemUptime;
    [self requestAudiencePage]; [self tick];
}
- (BOOL)waitingForScore {
    return self.loading || ((self.push.connecting || self.push.receiving) && self.loadingDeadline>NSProcessInfo.processInfo.systemUptime);
}
- (void)bindRow:(UIView *)wrapper component:(id)component seen:(NSHashTable *)seen {
    NSDictionary *index=LAAudienceIdentityIndex(self.scores,self.push.audienceScores);
    NSDictionary *row=component ? LABindingForComponent(component,nil,index,YES) : LABindingForWrapper(wrapper,index,YES);
    NSString *uid=row[@"uid"];
    if (!uid) {  return; }
    if (![[self.snapshot valueForKey:@"uid"] containsObject:uid]) return;
    if ([row[@"hidden"] boolValue] || [self.scores[uid][@"hidden"] boolValue] || [self.push.audienceScores[uid][@"hidden"] boolValue]) {  return; }
    NSDictionary *metric=LAAudienceMetric(row,self.scores[uid],self.push.audienceScores[uid]);
    NSString *score=LAAudienceMetricScore(metric); BOOL waiting=!score.length && [self waitingForScore];
    DY778LAAudiencePill *pill=objc_getAssociatedObject(wrapper,&LADecorationKey) ?: [DY778LAAudiencePill new];
    if (![pill.uid isEqual:uid]) { pill.uid=uid; pill.label.text=nil; }
    NSString *text=score.length ? [DY778LAGroupedNumber(score) stringByAppendingString:@" 分"] : waiting ? @"获取中" : @"未公开";
    CGFloat natural=ceil([text sizeWithAttributes:@{NSFontAttributeName:pill.label.font}].width)+(waiting ? 32 : 18);
    CGFloat width=MIN(MAX(76,natural),floor(wrapper.bounds.size.width*.40));
    CGFloat height=natural>width ? 48 : 38;
    CGRect frame=LAGutter(wrapper,width,height); if (CGRectIsNull(frame)) {  return; }

    [seen addObject:wrapper]; BOOL added=!pill.superview;
    if (added) { [wrapper addSubview:pill]; objc_setAssociatedObject(wrapper,&LADecorationKey,pill,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    [wrapper bringSubviewToFront:pill];
    [pill updateScore:score source:DY778LAText(metric[@"source"]) waiting:waiting]; pill.frame=frame;
    if (added && !UIAccessibilityIsReduceMotionEnabled()) {
        pill.alpha=0; pill.transform=CGAffineTransformMakeTranslation(0,3);
        [UIView animateWithDuration:.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{ pill.alpha=1; pill.transform=CGAffineTransformIdentity; } completion:nil];
    }
}
- (void)removeFallback {
    [self.fallback removeFromSuperview]; self.fallback=nil;
    if (self.fallbackSlot) { self.fallbackSlot.userInteractionEnabled=self.slotInteraction; self.fallbackSlot.accessibilityElementsHidden=self.slotAccessibility; }
    self.fallbackSlot=nil;
}
- (void)refreshScores {
    if (self.stopped || self.prefersLocal || !DY778Bool(@"liveAnalysis.audienceValues") || self.loading || self.loadingMore || self.inFlight) return;
    if (self.contextMissing) { self.contextDeadline=NSProcessInfo.processInfo.systemUptime+8; [self tick]; return; }
    if (!self.opened) return;
    self.lastRequest=NSProcessInfo.processInfo.systemUptime; self.ticket++; [self.client cancel]; self.requested=NO; self.retryAt=0; self.readFailed=NO; self.authMissing=NO;
    [self loadScores:self.anchor];
    if (self.push && !self.push.receiving && !self.push.connecting)
        [self.push connectAudienceRoom:self.room anchor:self.anchor];
    [self tick];
}
- (void)openProfileRow:(NSDictionary *)rendered from:(DY778LAAudienceFallback *)fallback {
    if (!NSThread.isMainThread) return;
    UIView *sheet=self.sheet; NSString *issue=nil;
    if (self.stopped || fallback!=self.fallback || !fallback.window) issue=@"观众榜已变化，请重新打开后再试";
    else if (self.openingProfile) issue=@"正在打开主页，请稍候";
    else if (self.prefersOriginal || self.prefersLocal) issue=@"请在前9送礼值榜单中点按用户";
    else if (!DY778Bool(@"liveAnalysis.enabled") || !DY778Bool(@"liveAnalysis.audienceValues")) issue=@"观众贡献榜功能已关闭";
    else if (self.revision!=DY778LACredentialRevision() || ![self.owner isEqual:DY778CurrentAccountID() ?: @""])
        issue=@"账号状态已变化，请重新打开观众榜";
    else if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) issue=@"回到直播画面后再试";
    else if (!LASelectedPage(sheet,NULL)) issue=@"榜单正在切换，请停稳后再点一次";
    else if (!DY778LAAudienceContext(sheet,self.room)) issue=@"暂未确认当前直播间，请刷新榜单后重试";
    if (issue) {  [fallback showProfileMessage:issue]; DY778Toast(issue); return; }

    NSString *uid=DY778LAIdentifier(rendered[@"uid"]); NSDictionary *current=nil;
    for (NSDictionary *row in LAAudienceFallbackRows(self.snapshot,self.scores,self.push.audienceScores,NO))
        if (uid && [uid isEqual:row[@"uid"]]) { current=row; break; }

    BOOL private=[current[@"hidden"] boolValue] || [current[@"profileHidden"] boolValue] ||
        [rendered[@"hidden"] boolValue] || [rendered[@"profileHidden"] boolValue];
    if (!current || (!private && ![DY778LAText(current[@"sec"]) isEqual:DY778LAText(rendered[@"sec"])])) {
        [fallback showProfileMessage:@"用户资料已变化，请刷新榜单后重试"];
        DY778Toast(@"暂时无法打开该用户主页，请稍后重试"); return;
    }
    NSMutableDictionary *target=[current mutableCopy];
    if ([rendered[@"hidden"] boolValue] || [rendered[@"profileHidden"] boolValue]) target[@"profileHidden"]=@YES;
    if ([rendered[@"profileUnavailable"] boolValue]) target[@"profileUnavailable"]=@YES;
    NSString *owner=self.owner,*room=self.room; NSUInteger revision=self.revision;

    UIWindow *window=sheet.window; __weak typeof(self) weak=self; __weak id fragment=self.fragment;
    [fallback showProfileMessage:@"正在打开用户主页…"];
    self.openingProfile=YES;
    __weak DY778LAAudienceFallback *weakFallback=fallback;
    DY778LAAudienceOpenProfile(target,sheet,^BOOL{
        id active=objc_getAssociatedObject(fragment,&LASheetKey);
        NSString *rejected=nil;
        if (active && active!=weak) rejected=@"profile.scope_session_replaced";
        else if (!window) rejected=@"profile.scope_window_missing";
        else if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) rejected=@"profile.scope_background";
        else if (!DY778Bool(@"liveAnalysis.enabled") || !DY778Bool(@"liveAnalysis.audienceValues")) rejected=@"profile.scope_disabled";
        else if (revision!=DY778LACredentialRevision() || ![owner isEqual:DY778CurrentAccountID() ?: @""]) rejected=@"profile.scope_account_changed";
        else if (!DY778LAAudienceContextForWindow(window,room)) rejected=@"profile.scope_room_window_rejected";

        return rejected==nil;
    },^(BOOL opened){
         weak.openingProfile=NO;
        if (opened) [weak stop]; else [weakFallback showProfileMessage:@"主页未打开，请刷新榜单后重试"];
    });
}
- (void)showFallbackIn:(UIView *)slot page:(UIView *)page {
    if (!slot || !LAOnScreen(slot,page)) {  [self removeFallback]; return; }
    UIView *host=LAAudienceInteractionHost(self.sheet);
    CGRect viewport=LAAudienceViewport(slot,page,host);
    if (CGRectIsNull(viewport) || CGRectIsEmpty(viewport)) {  [self removeFallback]; return; }

    if (self.fallbackSlot!=slot || self.fallback.superview!=host) {
        [self removeFallback]; self.fallbackSlot=slot; self.slotInteraction=slot.userInteractionEnabled; self.slotAccessibility=slot.accessibilityElementsHidden;
        self.fallback=[[DY778LAAudienceFallback alloc] initWithFrame:viewport];
        __weak typeof(self) weak=self;
        __weak DY778LAAudienceFallback *mounted=self.fallback;
        self.fallback.openProfile=^(NSDictionary *row){ [weak openProfileRow:row from:mounted]; };
        self.fallback.refresh=^{ weak.loadingDeadline=NSProcessInfo.processInfo.systemUptime+15; [weak refreshScores]; };
        self.fallback.loadMore=^{ [weak loadMoreScores]; };
        self.fallback.showOriginal=^{
            weak.prefersOriginal=!weak.prefersOriginal;
            weak.prefersLocal=!weak.prefersOriginal && !DY778Bool(@"liveAnalysis.audienceValues");
            [weak clearRows];
            if (!weak.prefersOriginal && !weak.prefersLocal) {
                weak.loadingDeadline=NSProcessInfo.processInfo.systemUptime+15;
                [weak refreshScores];
            }
            [weak tick];
        };
        self.fallback.switchRank=^{
            if (!DY778Bool(@"liveAnalysis.localGiftRank") || !DY778Bool(@"liveAnalysis.audienceValues")) return;
            weak.prefersLocal=!weak.prefersLocal; weak.prefersOriginal=NO; [weak clearRows];
            if (!weak.prefersLocal) { weak.loadingDeadline=NSProcessInfo.processInfo.systemUptime+15; [weak refreshScores]; }
            [weak tick];
        };
        [host addSubview:self.fallback];
        if (!UIAccessibilityIsReduceMotionEnabled()) { self.fallback.alpha=0;
            [UIView animateWithDuration:.2 animations:^{ weak.fallback.alpha=1; }]; }
    }
    slot.userInteractionEnabled=self.prefersOriginal ? self.slotInteraction : NO;
    slot.accessibilityElementsHidden=self.prefersOriginal ? self.slotAccessibility : YES;
    self.fallback.localMode=self.prefersLocal;
    self.fallback.originalMode=self.prefersOriginal; [self.fallback adoptHostStyle:slot];
    self.fallback.frame=viewport; [host bringSubviewToFront:self.fallback];
    if (self.prefersLocal) {
        self.fallback.hasMore=NO;
        [self.fallback updateRoomGifts:self.sheet room:self.contextMissing ? nil : self.room];
        return;
    }
    NSArray *rows=LAAudienceFallbackRows(self.snapshot,self.scores,self.push.audienceScores,[self waitingForScore]);
    if (self.contextMissing) [self.fallback updateContextWaiting:self.loading];
    else {
        self.fallback.hasMore=self.hasMore; self.fallback.loadingMore=self.loadingMore || self.retryAt>0;
        [self.fallback updateRows:rows loading:self.loading failed:self.readFailed authMissing:self.authMissing];
    }
}

- (void)tick {
    if (self.stopped || self.ticking) return;
    self.ticking=YES;
    @try { [self updateVisiblePage]; } @finally { self.ticking=NO; }
}
- (void)updateVisiblePage {
    if (self.stopped) return;
    if (!self.fragment || (!LAAudienceEnabled()) || self.revision!=DY778LACredentialRevision() ||
        ![self.owner isEqual:DY778CurrentAccountID() ?: @""]) {  [self stop]; return; }
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {  [self leaveTab]; return; }
    if (!self.sheet.window && !self.opened) self.sheet=LASheetView(self.container) ?: DY778TopController().viewIfLoaded;
    if (!self.sheet.window) {  if (self.opened || NSProcessInfo.processInfo.systemUptime-self.created>5) [self stop]; return; }
    BOOL hasTitle=NO; UIView *page=LASelectedPage(self.sheet,&hasTitle);
    if (!page) {

        [self leaveTab];
        if (!hasTitle && ((self.lastVisible && NSProcessInfo.processInfo.systemUptime-self.lastVisible>1.2) || (!self.lastVisible && NSProcessInfo.processInfo.systemUptime-self.created>6))) { [self stop]; return; }

        if (!self.lastVisible && NSProcessInfo.processInfo.systemUptime-self.created<5) self.sheet=LASheetView(self.container) ?: DY778TopController().viewIfLoaded;
        return;
    }
    if (self.prefersLocal && !DY778Bool(@"liveAnalysis.localGiftRank")) self.prefersLocal=NO;
    if (!self.prefersOriginal && !DY778Bool(@"liveAnalysis.audienceValues")) self.prefersLocal=YES;
    self.lastVisible=NSProcessInfo.processInfo.systemUptime; self.page=page;
    UIView *list=LAAudienceListInPage(page);
    NSDictionary *ctx=DY778LAAudienceContext(self.sheet,self.room);
    if (!ctx) {

        if (self.opened) [self leaveTab];
        self.page=page; self.contextMissing=YES;
        self.loading=NSProcessInfo.processInfo.systemUptime<self.contextDeadline; self.readFailed=!self.loading;
        [self clearRows]; [self showFallbackIn:list ?: page page:page]; return;
    }
    self.contextMissing=NO;
    if (!self.requested) self.lastRequest=NSProcessInfo.processInfo.systemUptime;
    self.room=ctx[@"room"]; self.anchorSec=DY778LAText(ctx[@"sec"]); self.opened=YES;
    if (self.prefersLocal || !DY778Bool(@"liveAnalysis.audienceValues")) {
        if (self.requested || self.inFlight || self.push || self.retryAt) {
            self.ticket++; [self.client cancel]; [self.push close]; self.push=nil; self.pushAnchor=nil;
            self.requested=NO; self.inFlight=NO; self.retryAt=0; self.loadingMore=NO; self.pendingRows=nil;
        }
        self.anchor=DY778LAIdentifier(ctx[@"uid"]); self.loading=NO;
        [self clearRows]; [self showFallbackIn:list ?: page page:page]; return;
    }
    [self loadScores:DY778LAIdentifier(ctx[@"uid"])];
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if (self.inFlight && now>=self.requestDeadline) {
        self.ticket++; [self.client cancel]; self.inFlight=NO;
        [self audiencePageFailed:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
    }
    if (self.retryAt>0 && now>=self.retryAt) {
        self.loading=self.pageOffset==0; self.loadingMore=!self.loading; [self requestAudiencePage];
    }
    if (!self.requested && now>=self.loadingDeadline) self.loading=NO;

    [self clearRows]; [self showFallbackIn:list ?: page page:page];
    if (!self.fallback && !self.prefersOriginal && list) {
        for (NSDictionary *candidate in LAAudienceListRows(list))
            [self bindRow:candidate[@"view"] component:candidate[@"component"] seen:self.decorated];
    }
    BOOL missing=NO;
    for (NSDictionary *row in LAAudienceFallbackRows(self.snapshot,self.scores,self.push.audienceScores,NO))
        if (![row[@"hidden"] boolValue] && ![row[@"contribution"] length]) { missing=YES; break; }

    NSTimeInterval interval=missing && self.push.audienceScores.count && [self waitingForScore] ? 5 : 30;
    if (!self.prefersOriginal && self.fallback && !self.loading && !self.loadingMore && !self.inFlight && !self.retryAt && self.lastRequest>0 && now-self.lastRequest>=interval) [self refreshScores];
}
@end

static void LAEndSheet(id fragment) {
    [objc_getAssociatedObject(fragment,&LASheetKey) stop];
    objc_setAssociatedObject(fragment,&LASheetKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void LABeginSheet(id fragment, id container) {

    if (!NSThread.isMainThread || (!LAAudienceEnabled())) return;
    UIView *sheet=LASheetView(container);
    DY778LAAudienceSheet *old=objc_getAssociatedObject(fragment,&LASheetKey);
    if (old && !old.stopped && (old.sheet==sheet || (container && old.container==container))) { if (sheet) old.sheet=sheet; return; }
    for (DY778LAAudienceSheet *active in LAActiveAudienceSheets.allObjects) {
        if (active.stopped || !sheet || !active.sheet) continue;
        if (active.sheet==sheet || [active.sheet isDescendantOfView:sheet] || [sheet isDescendantOfView:active.sheet]) {
            if ([sheet isDescendantOfView:active.sheet]) active.sheet=sheet; return;
        }
    }
    LAEndSheet(fragment); DY778LAAudienceSheet *session=[DY778LAAudienceSheet new]; session.fragment=fragment; session.sheet=sheet; session.container=container;
    session.room=DY778LiveContextRoomID(LAProperty(fragment,@"room"));
    objc_setAssociatedObject(fragment,&LASheetKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [session start];
}

static void LAObserveAudiencePopup(UIViewController *controller) {

    if (!NSThread.isMainThread || (!LAAudienceEnabled()) || !controller.viewIfLoaded.window || controller.isBeingDismissed) return;
    DY778LAAudienceSheet *existing=objc_getAssociatedObject(controller,&LASheetKey);
    if (existing && !existing.stopped) return;
    id config=LAProperty(controller,@"config");
    NSArray *urls=@[LAProperty(controller,@"originURL") ?: NSNull.null,
        LAProperty(config,@"originURL") ?: NSNull.null,LAProperty(config,@"resolvedURL") ?: NSNull.null];
    BOOL identified=NO;
    for (id url in urls) {
        NSString *value=[url isKindOfClass:NSString.class] ? url : LAProperty(url,@"absoluteString");
        if (LAAudienceTemplateURL(value)) { identified=YES; break; }
    }
    if (!identified) {
        BOOL title=NO; UIView *page=LASelectedPage(controller.viewIfLoaded,&title);
        identified=title && page!=nil;
    }
    if (identified) {  LABeginSheet(controller,controller); }
}

static void LAObserveAudienceView(UIView *view) {

    if (!NSThread.isMainThread || (!LAAudienceEnabled()) || !view.window) return;
    Class lynxClass=NSClassFromString(@"LynxView"); UIView *root=nil;
    for (UIView *parent=view;parent && ![parent isKindOfClass:UIWindow.class];parent=parent.superview)
        if ([parent isKindOfClass:lynxClass]) { root=parent; break; }
    if (!root) return;
    DY778LAAudienceSheet *existing=objc_getAssociatedObject(root,&LASheetKey);
    if (existing && !existing.stopped) return;
    BOOL identified=NO;
    for (NSString *key in @[@"url",@"bdx_URL"]) {
        id url=LAProperty(root,key); NSString *value=[url isKindOfClass:NSString.class] ? url : LAProperty(url,@"absoluteString");
        if (LAAudienceTemplateURL(value)) { identified=YES; break; }
    }
    if (!identified) { BOOL title=NO; identified=LASelectedPage(root,&title)!=nil && title; }
    if (identified) {  LABeginSheet(root,root); }
}
static BOOL LAInstanceMethod(Class cls,SEL sel,const char *result,NSUInteger arguments) {
    Method method=class_getInstanceMethod(cls,sel); char ret[24]={0}; if (!method || method_getNumberOfArguments(method)!=arguments) return NO;
    method_getReturnType(method,ret,sizeof(ret)); return ret[0]==result[0];
}
static void LAClearComponentRows(id component) {
    UIView *view=LAProperty(component,@"view");
    for (NSUInteger depth=0;[view isKindOfClass:UIView.class] && depth<5;depth++,view=view.superview)
        if (objc_getAssociatedObject(view,&LADecorationKey)) LAClearWrapper(view);
}

static BOOL LAInstallAudienceHook(Class cls,SEL selector,IMP replacement,IMP *previous) {
    if (!cls || !selector) return NO;
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),NSStringFromSelector(selector)];
    if (!LAAudienceInstalledHooks) LAAudienceInstalledHooks=[NSMutableSet new];
    if ([LAAudienceInstalledHooks containsObject:key]) return NO;
    BOOL installed=DY778Hook(cls,selector,replacement,previous);
    DY778RecordHook([@"liveAnalysis.audience." stringByAppendingString:key],installed);
    if (installed) [LAAudienceInstalledHooks addObject:key];
    return installed;
}

static void LAInstallAudienceWindowHooks(void) {
    Class cls=NSClassFromString(@"AWEMaskWindow"); SEL selector=@selector(hitTest:withEvent:);
    Method method=class_getInstanceMethod(cls,selector); char pointType[128]={0},eventType[24]={0};
    if (method) { method_getArgumentType(method,2,pointType,sizeof(pointType)); method_getArgumentType(method,3,eventType,sizeof(eventType)); }
    if (!LAInstanceMethod(cls,selector,"@",4) || strcmp(pointType,@encode(CGPoint)) || strcmp(eventType,"@")) return;
    Method uiMethod=class_getInstanceMethod(class_getSuperclass(cls),selector);
    IMP uiHit=uiMethod ? method_getImplementation(uiMethod) : NULL; if (!uiHit) return;
    __block IMP previous=NULL;
    IMP replacement=imp_implementationWithBlock(^UIView *(UIWindow *window,CGPoint point,UIEvent *event) {
        UIView *native=((UIView *(*)(id,SEL,CGPoint,id))previous)(window,selector,point,event);
        if (!NSThread.isMainThread || !LAActiveAudienceSheets.count || !LAAudienceEnabled()) return native;

        UIView *ui=((UIView *(*)(id,SEL,CGPoint,id))uiHit)(window,selector,point,event);
        if (!ui || ui==native) return native;
        for (DY778LAAudienceSheet *session in LAActiveAudienceSheets.allObjects) {
            DY778LAAudienceFallback *fallback=session.fallback;
            if (session.stopped || !fallback || fallback.window!=window || !LAOnScreen(fallback,window) ||
                session.revision!=DY778LACredentialRevision() || ![session.owner isEqual:DY778CurrentAccountID() ?: @""] ||
                ![ui isDescendantOfView:fallback]) continue;
             return ui;
        }
        return native;
    });
    if (!LAInstallAudienceHook(cls,selector,replacement,&previous)) imp_removeBlock(replacement);
}

static void LAInstallAudiencePopupHooks(void) {

    Class popup=NSClassFromString(@"BDXPopupViewController");
    for (NSString *name in @[@"viewDidAppear:",@"viewWillDisappear:"]) {
        SEL sel=NSSelectorFromString(name); Method m=class_getInstanceMethod(popup,sel); char flagType[12]={0};
        if (m) method_getArgumentType(m,2,flagType,sizeof(flagType));
        if (!LAInstanceMethod(popup,sel,"v",3) || (flagType[0]!='B' && flagType[0]!='c')) continue;
        BOOL enter=[name isEqual:@"viewDidAppear:"]; __block IMP previous=NULL;
        IMP replacement=imp_implementationWithBlock(^(UIViewController *controller,BOOL animated) {
            if (!enter) {
                for (DY778LAAudienceSheet *session in LAActiveAudienceSheets.allObjects)
                    if ([session.page isDescendantOfView:controller.viewIfLoaded] || [session.sheet isDescendantOfView:controller.viewIfLoaded]) [session stop];
                LAEndSheet(controller);
            }
            ((void (*)(id,SEL,BOOL))previous)(controller,sel,animated);
            if (enter) LAObserveAudiencePopup(controller);
        }); if (!LAInstallAudienceHook(popup,sel,replacement,&previous)) imp_removeBlock(replacement);
    }
    SEL layout=NSSelectorFromString(@"viewDidLayoutSubviews");
    if (LAInstanceMethod(popup,layout,"v",2)) {
        __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(UIViewController *controller) {
            ((void (*)(id,SEL))previous)(controller,layout);
            LAObserveAudiencePopup(controller);
        });
        if (!LAInstallAudienceHook(popup,layout,replacement,&previous)) imp_removeBlock(replacement);
    }
    for (NSString *name in @[@"container:didFinishLoadWithURL:",@"containerDidPageReady:sourceParam:"]) {
        SEL sel=NSSelectorFromString(name); if (!LAInstanceMethod(popup,sel,"v",4)) continue;
        Method method=class_getInstanceMethod(popup,sel); char first[16]={0},second[16]={0};
        method_getArgumentType(method,2,first,sizeof(first)); method_getArgumentType(method,3,second,sizeof(second));
        if (first[0]!='@' || second[0]!='@') continue;
        __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(UIViewController *controller,id container,id value) {
            ((void (*)(id,SEL,id,id))previous)(controller,sel,container,value);
            LAObserveAudiencePopup(controller);
        });
        if (!LAInstallAudienceHook(popup,sel,replacement,&previous)) imp_removeBlock(replacement);
    }
}
static void LAInstallAudienceViewHooks(void) {
    if (!LAAudienceViewHooks) LAAudienceViewHooks=[NSMutableSet new];
    for (NSString *className in @[@"LynxView",@"LynxListContainerView"]) {
        Class cls=NSClassFromString(className);
        for (NSString *methodName in @[@"didMoveToWindow",@"layoutSubviews"]) {
            NSString *key=[NSString stringWithFormat:@"%@.%@",className,methodName];
            if ([LAAudienceViewHooks containsObject:key]) continue;
            SEL selector=NSSelectorFromString(methodName);
            if (!LAInstanceMethod(cls,selector,"v",2)) continue;
            __block IMP previous=NULL;
            IMP replacement=imp_implementationWithBlock(^(UIView *view) {
                ((void (*)(id,SEL))previous)(view,selector);
                if (view.window) LAObserveAudienceView(view);
                else LAEndSheet(view);
            });
            BOOL installed=LAInstallAudienceHook(cls,selector,replacement,&previous);
            DY778RecordHook([@"liveAnalysis.audience." stringByAppendingString:key],installed);
            if (installed) [LAAudienceViewHooks addObject:key]; else imp_removeBlock(replacement);
        }
    }
}
static void LAInstallAudienceHooksPass(void) {
    LAInstallAudienceWindowHooks();

    LAInstallAudienceViewHooks();
    Class cls=NSClassFromString(@"IESLiveAudienceRankListSwiftFragment");
    LAInstallAudiencePopupHooks();

        Class pager=NSClassFromString(@"BDXLynxSwiperCollectionView"); SEL offset=NSSelectorFromString(@"setContentOffset:");
        Method offsetMethod=class_getInstanceMethod(pager,offset); char pointType[80]={0};
        if (offsetMethod) method_getArgumentType(offsetMethod,2,pointType,sizeof(pointType));
        if (LAInstanceMethod(pager,offset,"v",3) && !strcmp(pointType,@encode(CGPoint))) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(UICollectionView *view,CGPoint point) {
                if (NSThread.isMainThread && fabs(view.contentOffset.x-point.x)>.1) for (DY778LAAudienceSheet *session in LAActiveAudienceSheets.allObjects)
                    if (session.fallback && [view isDescendantOfView:session.sheet]) { [session removeFallback]; [session clearRows]; }
                ((void (*)(id,SEL,CGPoint))previous)(view,offset,point);
            }); if (!LAInstallAudienceHook(pager,offset,replacement,&previous)) imp_removeBlock(replacement);
        }
        for (NSString *method in @[@"iesHYControllerDidFinishLoad:",@"iesHYControllerWillDismiss:",@"iesHYControllerDidDismiss:",@"puzzleHybridPopControllerDismissedWithObject:"]) {
            SEL sel=NSSelectorFromString(method); if (!LAInstanceMethod(cls,sel,"v",3)) continue;
            BOOL enter=[method isEqual:@"iesHYControllerDidFinishLoad:"]; __block IMP previous=NULL;
            IMP replacement=imp_implementationWithBlock(^(id fragment,id container) {
                if (!enter) LAEndSheet(fragment);
                ((void (*)(id,SEL,id))previous)(fragment,sel,container);
                if (enter) LABeginSheet(fragment,container);
            });
            if (!LAInstallAudienceHook(cls,sel,replacement,&previous)) imp_removeBlock(replacement);
        }
        SEL open=NSSelectorFromString(@"openHybridURL:fromInside:");
        Method method=class_getInstanceMethod(cls,open); char arg[16]={0}; if (method) method_getArgumentType(method,3,arg,sizeof(arg));
        if (LAInstanceMethod(cls,open,"@",4) && arg[0]=='@') {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^id(id fragment,id url,id inside) {
                id container=((id (*)(id,SEL,id,id))previous)(fragment,open,url,inside); LABeginSheet(fragment,container); return container;
            }); if (!LAInstallAudienceHook(cls,open,replacement,&previous)) imp_removeBlock(replacement);
        } else if (LAInstanceMethod(cls,open,"@",4) && (arg[0]=='B' || arg[0]=='c')) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^id(id fragment,id url,BOOL inside) {
                id container=((id (*)(id,SEL,id,BOOL))previous)(fragment,open,url,inside); LABeginSheet(fragment,container); return container;
            }); if (!LAInstallAudienceHook(cls,open,replacement,&previous)) imp_removeBlock(replacement);
        }

        SEL custom=NSSelectorFromString(@"showAudienceRankListWithCustomParam:");
        if (LAInstanceMethod(cls,custom,"@",3)) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^id(id fragment,id params) {
                id container=((id (*)(id,SEL,id))previous)(fragment,custom,params);
                LABeginSheet(fragment,container); return container;
            }); if (!LAInstallAudienceHook(cls,custom,replacement,&previous)) imp_removeBlock(replacement);
        }
        SEL kross=NSSelectorFromString(@"showLynxAudienceListWith:customParam:useKrossRouter:");
        Method krossMethod=class_getInstanceMethod(cls,kross); char kind[16]={0}, flag[16]={0}, customType[16]={0};
        if (krossMethod) { method_getArgumentType(krossMethod,2,kind,sizeof(kind)); method_getArgumentType(krossMethod,3,customType,sizeof(customType)); method_getArgumentType(krossMethod,4,flag,sizeof(flag)); }
        if (LAInstanceMethod(cls,kross,"@",5) && kind[0]=='q' && customType[0]=='@' && (flag[0]=='B' || flag[0]=='c')) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^id(id fragment,long long type,id params,BOOL useKross) {
                id container=((id (*)(id,SEL,long long,id,BOOL))previous)(fragment,kross,type,params,useKross);
                LABeginSheet(fragment,container); return container;
            }); if (!LAInstallAudienceHook(cls,kross,replacement,&previous)) imp_removeBlock(replacement);
        }
        for (NSString *name in @[@"showAudienceRankList",@"componentUnmount"]) {
            SEL sel=NSSelectorFromString(name); if (!LAInstanceMethod(cls,sel,"v",2)) continue;
            BOOL entering=[name isEqual:@"showAudienceRankList"]; __block IMP previous=NULL;
            IMP replacement=imp_implementationWithBlock(^(id fragment) {
                if (!entering) LAEndSheet(fragment);
                ((void (*)(id,SEL))previous)(fragment,sel);
                DY778LAAudienceSheet *existing=objc_getAssociatedObject(fragment,&LASheetKey);
                if (entering && (!existing || existing.stopped)) LABeginSheet(fragment,nil);
            }); if (!LAInstallAudienceHook(cls,sel,replacement,&previous)) imp_removeBlock(replacement);
        }

        NSDictionary *rebind=@{@"LynxListContainerComponentWrapper":@"setHoldingUI:",@"LynxListViewCellLightLynxUI":@"addLynxUI:"};
        for (NSString *name in rebind) {
            Class rowClass=NSClassFromString(name); SEL sel=NSSelectorFromString(rebind[name]);
            if (!LAInstanceMethod(rowClass,sel,"v",3)) continue;
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(UIView *row,id ui){
                if (objc_getAssociatedObject(row,&LADecorationKey)) LAClearWrapper(row);
                ((void (*)(id,SEL,id))previous)(row,sel,ui);
            }); if (!LAInstallAudienceHook(rowClass,sel,replacement,&previous)) imp_removeBlock(replacement);
        }
        Class owner=NSClassFromString(@"LynxUIOwner"); SEL willReuse=NSSelectorFromString(@"listWillReuseNode:withItemKey:");
        Method reuseMethod=class_getInstanceMethod(owner,willReuse); char signType[16]={0};
        if (reuseMethod) method_getArgumentType(reuseMethod,2,signType,sizeof(signType));
        if (LAInstanceMethod(owner,willReuse,"v",4) && signType[0]=='q') {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(id uiOwner,long long sign,id key) {
                if (NSThread.isMainThread && LAActiveAudienceSheets.count) {
                    NSDictionary *holder=DY778LAObject(LAProperty(uiOwner,@"uiHolder")); LAClearComponentRows(holder[@(sign)]);
                }
                ((void (*)(id,SEL,long long,id))previous)(uiOwner,willReuse,sign,key);
            }); if (!LAInstallAudienceHook(owner,willReuse,replacement,&previous)) imp_removeBlock(replacement);
        }
        Class component=NSClassFromString(@"LynxUIComponent"); SEL directKey=NSSelectorFromString(@"setItemKey:");
        if (LAInstanceMethod(component,directKey,"v",3)) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(id ui,id key) {
                if (NSThread.isMainThread && LAActiveAudienceSheets.count && ![LAProperty(ui,@"itemKey") isEqual:key]) LAClearComponentRows(ui);
                ((void (*)(id,SEL,id))previous)(ui,directKey,key);
            }); if (!LAInstallAudienceHook(component,directKey,replacement,&previous)) imp_removeBlock(replacement);
        }
        SEL rekey=NSSelectorFromString(@"setItemKey:requestReset:");
        Method rekeyMethod=class_getInstanceMethod(component,rekey); char resetType[16]={0};
        if (rekeyMethod) method_getArgumentType(rekeyMethod,3,resetType,sizeof(resetType));
        if (LAInstanceMethod(component,rekey,"v",4) && (resetType[0]=='B' || resetType[0]=='c')) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(id ui,id key,BOOL reset){
                if (NSThread.isMainThread && LAActiveAudienceSheets.count) LAClearComponentRows(ui);
                ((void (*)(id,SEL,id,BOOL))previous)(ui,rekey,key,reset);
            }); if (!LAInstallAudienceHook(component,rekey,replacement,&previous)) imp_removeBlock(replacement);
        }
}

static BOOL LAAudienceCoreHooksReady(void) {
    for (NSString *key in @[@"LynxView.didMoveToWindow",@"LynxView.layoutSubviews",@"LynxListContainerView.layoutSubviews",
        @"BDXPopupViewController.viewDidLayoutSubviews",@"IESLiveAudienceRankListSwiftFragment.showAudienceRankList"])
        if (![LAAudienceInstalledHooks containsObject:key]) return NO;
    return YES;
}
void DY778LAInstallAudienceHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778LAInstallAudienceHooks(); }); return; }
    LAInstallAudienceHooksPass();
    static dispatch_once_t observe; dispatch_once(&observe,^{
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(__unused NSNotification *note) { if (LAAudienceEnabled()) DY778LAInstallAudienceHooks(); }];
    });
    if (LAAudienceCoreHooksReady()) { [LAAudienceInstallTimer invalidate]; LAAudienceInstallTimer=nil; return; }
    if (LAAudienceInstallTimer) return;

    LAAudienceInstallTimer=[NSTimer timerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
        if ((!LAAudienceEnabled())) { [timer invalidate]; LAAudienceInstallTimer=nil; return; }
        if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
        LAInstallAudienceHooksPass();
        if (LAAudienceCoreHooksReady()) { [timer invalidate]; LAAudienceInstallTimer=nil; }
    }];
    [NSRunLoop.mainRunLoop addTimer:LAAudienceInstallTimer forMode:NSRunLoopCommonModes];
}
