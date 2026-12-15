// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentStyleEditor.h"
#import "DY778CommentColor.h"
#import "DY778Core.h"

static NSAttributedString *DY778CommentRenderPlan(NSDictionary *plan) {
    NSMutableAttributedString *preview=[[NSMutableAttributedString alloc] initWithString:plan[@"text"]
        attributes:@{NSForegroundColorAttributeName:UIColor.labelColor}];
    NSArray *segments=plan[@"segments"];

    for (NSDictionary *segment in segments.reverseObjectEnumerator) {
        NSRange range=[segment[@"range"] rangeValue];
        if (NSMaxRange(range)>preview.length) continue;
        NSInteger type=[segment[@"type"] integerValue];
        [preview addAttribute:NSForegroundColorAttributeName value:UIColor.systemBlueColor range:range];
        NSDictionary *style=DY778CommentStyleForType(type);
        if ([style[@"textOnly"] boolValue]) continue;
        UIImage *icon=DY778MenuIcon(style[@"icon"]);
        if (!icon) continue;
        NSTextAttachment *attachment=[NSTextAttachment new];
        attachment.image=[icon imageWithTintColor:UIColor.systemBlueColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        attachment.bounds=CGRectMake(0,-3,19,19);
        [preview insertAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]
            atIndex:type==14 ? NSMaxRange(range) : range.location];
    }
    return preview;
}

NSAttributedString *DY778CommentStylePreview(NSString *sample, NSArray *rules, BOOL enabled) {
    NSDictionary *plan=enabled ? DY778CommentSymbolPreview(sample,rules) : @{@"text":sample ?: @"",@"segments":@[]};
    return DY778CommentRenderPlan(plan);
}

NSAttributedString *DY778CommentPresetStylePreview(NSString *sample, NSInteger type, NSString *pattern) {
    return DY778CommentRenderPlan(DY778CommentPresetPreview(sample,type,pattern));
}

@interface DY778CommentPresetTypePicker : UITableViewController
@end
@implementation DY778CommentPresetTypePicker
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"选择蓝字标识"; DY778StyleController(self);
    self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=72;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return DY778CommentStyles().count; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"点选后立即保存。评论和回复直接按所选标识与排列发送，无需添加符号。图标为样式示意，最终显示以抖音为准。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    NSDictionary *style=DY778CommentStyles()[path.row];
    cell.backgroundColor=DY778CardBackground(); cell.tintColor=DY778Accent();
    cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.textLabel.adjustsFontForContentSizeCategory=YES; cell.detailTextLabel.adjustsFontForContentSizeCategory=YES;
    cell.textLabel.numberOfLines=0; cell.detailTextLabel.numberOfLines=0;
    cell.textLabel.text=style[@"name"]; cell.detailTextLabel.text=style[@"hint"];
    cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
    cell.imageView.image=DY778MenuIcon(style[@"icon"]); cell.imageView.tintColor=UIColor.systemBlueColor;
    cell.accessoryType=[style[@"type"] isEqual:[DY778Preferences() objectForKey:@"comments.presetType"]] ?
        UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",style[@"name"],style[@"hint"]];
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (![DY778String(@"comments.publishColor") isEqual:@"preset"]) {
        DY778Toast(@"请先选择预设蓝字"); return;
    }
    NSArray *styles=DY778CommentStyles();
    if (path.section!=0 || (NSUInteger)path.row>=styles.count) return;
    DY778Set(@"comments.presetType",styles[path.row][@"type"]);
    if (self.navigationController.viewControllers.count>1) [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
@end

void DY778PresentCommentPresetTypePicker(UIViewController *source) {
    if (![DY778String(@"comments.publishColor") isEqual:@"preset"]) return;
    DY778PresentController(source,[DY778CommentPresetTypePicker new]);
}

@interface DY778CommentSymbolEditor : UITableViewController
@property(nonatomic,copy) NSArray *originalRules;
@property(nonatomic,strong) NSMutableArray *draft;
@property(nonatomic) NSUInteger index;
@property(nonatomic,weak) UIAlertController *symbolAlert;
@end

@implementation DY778CommentSymbolEditor
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"蓝字符号与标识";
    DY778StyleController(self);
    self.tableView.rowHeight=UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight=66;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone
        target:self action:@selector(save)];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section==2 ? DY778CommentStyles().count : 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"效果预览",@"标记符号",@"选择蓝字标识"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section==1) return @"输入时用左右符号包住文字。支持与其他组混用；嵌套或未闭合符号保留原文。";
    if (section==2) return @"选择后点右上角保存。图标用于区分样式，实际发布显示以抖音为准。";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor=DY778CardBackground(); cell.tintColor=DY778Accent();
    cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.textLabel.adjustsFontForContentSizeCategory=YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory=YES;
    cell.textLabel.numberOfLines=0; cell.detailTextLabel.numberOfLines=0;
    cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
    NSDictionary *rule=self.draft[self.index];
    NSDictionary *style=DY778CommentStyleForType([rule[@"type"] integerValue]);
    if (path.section==0) {
        NSString *sample=[NSString stringWithFormat:@"%@你好呀%@",rule[@"open"],rule[@"close"]];
        cell.textLabel.attributedText=DY778CommentStylePreview(sample,self.draft,YES);
        cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · 输入 %@",style[@"name"],sample];
        cell.selectionStyle=UITableViewCellSelectionStyleNone;
        cell.accessibilityLabel=[NSString stringWithFormat:@"%@，%@，你好呀",style[@"name"],style[@"hint"]];
    } else if (path.section==1) {
        cell.textLabel.text=[NSString stringWithFormat:@"%@文字%@",rule[@"open"],rule[@"close"]];
        cell.detailTextLabel.text=@"点击修改左右符号";
        cell.imageView.image=DY778MenuIcon(@"textformat");
        cell.imageView.tintColor=DY778Accent();
        cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    } else {
        NSDictionary *choice=DY778CommentStyles()[path.row];
        cell.textLabel.text=choice[@"name"]; cell.detailTextLabel.text=choice[@"hint"];
        cell.imageView.image=DY778MenuIcon(choice[@"icon"]); cell.imageView.tintColor=UIColor.systemBlueColor;
        cell.accessoryType=[choice[@"type"] isEqual:rule[@"type"]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        cell.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",choice[@"name"],choice[@"hint"]];
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section==1) { [self editMarkers]; return; }
    if (path.section!=2 || (NSUInteger)path.row>=DY778CommentStyles().count) return;
    NSMutableDictionary *rule=[self.draft[self.index] mutableCopy];
    rule[@"type"]=DY778CommentStyles()[path.row][@"type"];
    self.draft[self.index]=rule;
    [self.tableView reloadData];
}
- (NSArray *)markerDraft {
    if (!self.symbolAlert || self.symbolAlert.textFields.count!=2 || self.index>=self.draft.count) return nil;
    NSMutableArray *rules=[self.draft mutableCopy];
    NSMutableDictionary *rule=[rules[self.index] mutableCopy];
    rule[@"open"]=self.symbolAlert.textFields[0].text ?: @"";
    rule[@"close"]=self.symbolAlert.textFields[1].text ?: @"";
    rules[self.index]=rule;
    return rules;
}
- (void)markersChanged:(UITextField *)field {
    NSArray *rules=[self markerDraft];
    NSString *problem=DY778CommentSymbolValidation(rules);
    self.symbolAlert.actions.lastObject.enabled=problem==nil;
    self.symbolAlert.message=problem ?: @"左右符号可以相同，例如 B文字B。不能与其他组起始符号相同或互为前缀。";
}
- (void)editMarkers {
    NSDictionary *rule=self.draft[self.index];
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"修改标记符号" message:nil preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle=DY778InterfaceStyle(); alert.view.tintColor=DY778Accent(); self.symbolAlert=alert;
    for (NSString *key in @[@"open",@"close"]) [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text=rule[key]; field.placeholder=[key isEqual:@"open"] ? @"起始符号" : @"结束符号";
        field.accessibilityLabel=field.placeholder;
        field.autocorrectionType=UITextAutocorrectionTypeNo; field.autocapitalizationType=UITextAutocapitalizationTypeNone;
        field.smartQuotesType=UITextSmartQuotesTypeNo; field.smartDashesType=UITextSmartDashesTypeNo;
        [field addTarget:self action:@selector(markersChanged:) forControlEvents:UIControlEventEditingChanged];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSArray *rules=[weakSelf markerDraft];
        if (DY778CommentSymbolValidation(rules)) return;
        weakSelf.draft=[rules mutableCopy]; [weakSelf.tableView reloadData];
    }]];
    [self markersChanged:nil]; [self presentViewController:alert animated:YES completion:nil];
}
- (void)save {
    NSString *problem=DY778CommentSymbolValidation(self.draft);
    if (problem) { DY778Toast(problem); return; }
    if (![DY778String(@"comments.publishColor") isEqual:@"symbols"]) {
        DY778Toast(@"请先开启符号标记蓝字"); return;
    }
    NSArray *current=DY778CommentSymbolRules([DY778Preferences() objectForKey:@"comments.colorSymbols"]);
    if (![current isEqualToArray:self.originalRules]) {
        DY778ShowNotice(self,@"符号设置已更新",@"请返回评论设置后重新打开，避免覆盖刚保存的修改。"); return;
    }
    DY778Set(@"comments.colorSymbols",[self.draft copy]);
    if (self.navigationController.viewControllers.count>1)
        [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
@end

void DY778PresentCommentSymbolEditor(UIViewController *source, NSUInteger index) {
    NSArray *rules=DY778CommentSymbolRules([DY778Preferences() objectForKey:@"comments.colorSymbols"]);
    if (index>rules.count || index>=8) return;
    DY778CommentSymbolEditor *editor=[DY778CommentSymbolEditor new];
    editor.originalRules=rules; editor.draft=[rules mutableCopy]; editor.index=index;
    if (index==rules.count) {
        NSDictionary *rule=DY778CommentSuggestedSymbolRule(rules);
        if (!rule) { DY778Toast(@"请先调整已有符号，避免新组与它们重叠"); return; }
        [editor.draft addObject:rule];
    }
    DY778PresentController(source,editor);
}

#pragma mark - Comment sorting button appearance (iOS 14+)
#import "DY778CommentSortAppearance.h"
#import "DY778ButtonAsset.h"
#import "DY778LiveEntryAsset.h"
#import <PhotosUI/PhotosUI.h>
#import <dlfcn.h>

#import "DY778CommentIconCrop.h"
typedef NS_ENUM(NSInteger, DY778SortIconRow) {
    DY778SortIconPhotos, DY778SortIconFiles, DY778SortIconCrop, DY778SortIconBackground, DY778SortIconReset
};
@interface DY778CommentSortAppearanceEditor : UITableViewController <PHPickerViewControllerDelegate>
@property(nonatomic) NSUInteger selectionGeneration;
@property(nonatomic) UIUserInterfaceStyle selectingStyle;
@property(nonatomic) BOOL loading;
@end
@implementation DY778CommentSortAppearanceEditor
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title=@"排序按钮外观"; DY778StyleController(self); }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section<2 ? 5 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return section==0?@"浅色模式":section==1?@"深色模式":@"全部外观"; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section<2 ? @"原图导入保留透明像素和 GIF、APNG 动画。需要调整静态图时可选裁剪。" : @"深浅色配置分别保存，随当前主题切换。取消选图或裁剪会保留原设置。";
}
- (UIUserInterfaceStyle)styleForSection:(NSInteger)section { return section==1?UIUserInterfaceStyleDark:UIUserInterfaceStyleLight; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.textColor=UIColor.labelColor; cell.backgroundColor=DY778CardBackground(); cell.detailTextLabel.numberOfLines=0;
    UIUserInterfaceStyle style=[self styleForSection:indexPath.section];
    if (indexPath.section==2) { cell.textLabel.text=@"全部恢复默认"; cell.detailTextLabel.text=@"恢复浅色和深色的图标与背景"; }
    else if (indexPath.row==DY778SortIconCrop) {
        cell.textLabel.text=self.loading&&self.selectingStyle==style ? @"正在读取图片…" : @"选择图片并裁剪";
        cell.detailTextLabel.text=@"拖动定位 · 双指缩放 · 圆形 / 方形";
        UIImage *icon=DY778CommentSortIconForStyle(style);
        UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat]; format.opaque=NO;
        cell.imageView.image=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(40,40) format:format] imageWithActions:^(__unused UIGraphicsImageRendererContext *c){
            CGFloat scale=MIN(40/MAX(1,icon.size.width),40/MAX(1,icon.size.height));
            CGSize size=CGSizeMake(icon.size.width*scale,icon.size.height*scale);
            [icon drawInRect:CGRectMake((40-size.width)/2,(40-size.height)/2,size.width,size.height)];
        }];
        cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row==DY778SortIconBackground) {
        cell.textLabel.text=@"透明背景"; UISwitch *control=[UISwitch new]; control.tag=style;
        control.on=DY778CommentSortTransparentForStyle(style); [control addTarget:self action:@selector(toggleBackground:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView=control; cell.selectionStyle=UITableViewCellSelectionStyleNone;
    } else if (indexPath.row==DY778SortIconPhotos || indexPath.row==DY778SortIconFiles) {
        cell.textLabel.text=indexPath.row==DY778SortIconPhotos ? @"从相册导入原图" : @"从文件导入原图";
        cell.detailTextLabel.text=@"透明 PNG、GIF、APNG";
        NSString *token=DY778String(DY778SortButtonAssetKey(style));
        if (indexPath.row==DY778SortIconPhotos && DY778IsLiveEntryAsset(token)) {
            DY778LiveEntryImageView *preview=[[DY778LiveEntryImageView alloc] initWithFrame:CGRectMake(0,0,36,36)];
            cell.accessoryView=preview;
            DY778LoadLiveEntryAsset(token,^(UIImage *image){ preview.image=image; });
        }
    } else { cell.textLabel.text=indexPath.section==1?@"仅恢复深色默认":@"仅恢复浅色默认"; cell.detailTextLabel.text=@"恢复本模式的图标与背景，保留另一模式"; }
    return cell;
}
- (void)toggleBackground:(UISwitch *)control { DY778CommentSortSetTransparentForStyle(control.on,(UIUserInterfaceStyle)control.tag); }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section==2 || indexPath.row==DY778SortIconReset) {
        self.selectionGeneration++; self.loading=NO;
        for (NSNumber *theme in @[@(UIUserInterfaceStyleLight),@(UIUserInterfaceStyleDark)])
            if (indexPath.section==2 || theme.integerValue==[self styleForSection:indexPath.section])
                DY778SetButtonAsset(DY778SortButtonAssetKey(theme.integerValue),nil);
        if (indexPath.section==2) DY778CommentSortResetAllAppearance(); else DY778CommentSortResetAppearanceForStyle([self styleForSection:indexPath.section]);
        [self.tableView reloadData]; return;
    }
    if (indexPath.row==DY778SortIconFiles || indexPath.row==DY778SortIconPhotos) {
        self.selectionGeneration++;
        self.loading=NO;
        NSString *key=DY778SortButtonAssetKey([self styleForSection:indexPath.section]);
        UIUserInterfaceStyle chosen=[self styleForSection:indexPath.section];
        DY778ChooseButtonAsset(self,key,indexPath.row==DY778SortIconFiles,^{ DY778CommentSortSetTransparentForStyle(YES,chosen); [self.tableView reloadData]; });
        return;
    }
    if (indexPath.row!=DY778SortIconCrop || self.loading || self.presentedViewController) return;
    static void *framework; if (!framework) framework=dlopen("/System/Library/Frameworks/PhotosUI.framework/PhotosUI",RTLD_LAZY|RTLD_LOCAL);
    Class configClass=NSClassFromString(@"PHPickerConfiguration"), pickerClass=NSClassFromString(@"PHPickerViewController"),filterClass=NSClassFromString(@"PHPickerFilter");
    if (!framework || !configClass || !pickerClass || !filterClass) { DY778Toast(@"系统照片选择器暂不可用"); return; }
    self.selectingStyle=[self styleForSection:indexPath.section];
    PHPickerConfiguration *configuration=[[configClass alloc] init]; configuration.selectionLimit=1; configuration.filter=[filterClass imagesFilter];
    configuration.preferredAssetRepresentationMode=PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker=[[pickerClass alloc] initWithConfiguration:configuration]; picker.delegate=self; [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSUInteger generation=++self.selectionGeneration; UIUserInterfaceStyle style=self.selectingStyle;
    NSItemProvider *provider=results.firstObject.itemProvider;
    __weak typeof(self) weak=self;
    [picker dismissViewControllerAnimated:YES completion:^{
        typeof(self) owner=weak; if (!owner || !provider || generation!=owner.selectionGeneration) return;
        [owner loadProvider:provider style:style generation:generation];
    }];
}
- (void)loadProvider:(NSItemProvider *)provider style:(UIUserInterfaceStyle)style generation:(NSUInteger)generation {
    NSString *type=[provider hasItemConformingToTypeIdentifier:@"public.png"] ? @"public.png" : @"public.image";
    if (![provider hasItemConformingToTypeIdentifier:type]) { DY778Toast(@"请选择可读取的图片"); return; }
    self.loading=YES; [self.tableView reloadData]; __weak typeof(self) weak=self;
    [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url,NSError *readError) {
        NSNumber *size=nil; if (url.isFileURL) [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        NSData *data=nil;
        if (!readError && size.unsignedLongLongValue>0 && size.unsignedLongLongValue<=12*1024*1024)
            data=[NSData dataWithContentsOfURL:url options:0 error:nil];
        UIImage *image=data ? DY778CommentSortDecodeCropSource(data) : nil;
        dispatch_async(dispatch_get_main_queue(),^{
            typeof(self) strong=weak; if (!strong || generation!=strong.selectionGeneration) return;
            strong.loading=NO; [strong.tableView reloadData];
            if (!image) { DY778Toast(@"读取图片失败或超过12MB，原图标未改变"); return; }
            if (strong.navigationController.topViewController!=strong) return;
            DY778PresentCommentIconCrop(strong,image,^(NSData *png){
                typeof(self) editor=weak; if (!editor || editor.selectionGeneration!=generation) return;
                NSError *error=nil; if (!DY778CommentSortSaveIconDataForStyle(png,style,&error)) DY778Toast(error.localizedDescription ?: @"保存失败，原图标未改变");
                else DY778SetButtonAsset(DY778SortButtonAssetKey(style),nil);
                [editor.tableView reloadData];
            });
        });
    }];
}
@end
void DY778PresentCommentSortAppearanceEditor(UIViewController *source) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778PresentCommentSortAppearanceEditor(source); }); return; }
    if (source) DY778PresentController(source,[DY778CommentSortAppearanceEditor new]);
}
