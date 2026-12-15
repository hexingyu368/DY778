// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveClockStyle.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static double DY778ClockStyleNumber(id value, double fallback, double minimum, double maximum) {
    double number = [value isKindOfClass:NSNumber.class] ? [value doubleValue] : fallback;
    return isfinite(number) ? MIN(maximum, MAX(minimum, number)) : fallback;
}
NSDictionary *DY778NormalizeLiveClockStyle(id value) {
    NSDictionary *input = [value isKindOfClass:NSDictionary.class] ? value : @{};
    NSString *prefix = [input[@"prefix"] isKindOfClass:NSString.class] ? input[@"prefix"] : @"开播";
    prefix = [[prefix componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
    NSUInteger end=0;
    for (NSUInteger count=0;count<20 && end<prefix.length;count++)
        end=NSMaxRange([prefix rangeOfComposedCharacterSequenceAtIndex:end]);
    NSString *limited=[prefix substringToIndex:end];
    NSString *foreground = [input[@"textColor"] isKindOfClass:NSString.class] ? input[@"textColor"] : @"#FFFFFF";
    NSString *background = [input[@"backgroundColor"] isKindOfClass:NSString.class] ? input[@"backgroundColor"] : @"#000000";
    return @{@"fontSize": @(DY778ClockStyleNumber(input[@"fontSize"], 13, 9, 26)),
        @"scale": @(DY778ClockStyleNumber(input[@"scale"], 1, .6, 1.8)),
        @"opacity": @(DY778ClockStyleNumber(input[@"opacity"], .64, 0, 1)),
        @"showIcon": [input[@"showIcon"] isKindOfClass:NSNumber.class] ? @([input[@"showIcon"] boolValue]) : @YES,
        @"prefix": limited, @"textColor": foreground, @"backgroundColor": background};
}
NSDictionary *DY778CurrentLiveClockStyle(void) {
    NSMutableDictionary *style = [@{@"fontSize": @(DY778Number(@"liveInfo.fontSize")),
        @"textColor": DY778String(@"liveInfo.textColor"), @"backgroundColor": DY778String(@"liveInfo.backgroundColor"),
        @"opacity": @(DY778Number(@"liveInfo.opacity"))} mutableCopy];
    id stored = [DY778Preferences() objectForKey:@"liveInfo.clockAppearance"];
    if ([stored isKindOfClass:NSDictionary.class]) [style addEntriesFromDictionary:stored];
    return DY778NormalizeLiveClockStyle(style);
}

@interface DY778LiveClockBadge ()
@property(nonatomic, strong) UILabel *label;
@property(nonatomic, strong) UIImageView *symbol;
@property(nonatomic) CGFloat capsuleScale;
@end
@implementation DY778LiveClockBadge
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _label = [UILabel new];
        _label.adjustsFontSizeToFitWidth = YES;
        _label.minimumScaleFactor = .7;
        _label.textAlignment = NSTextAlignmentCenter;
        _symbol = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"clock"]];
        _symbol.contentMode = UIViewContentModeScaleAspectFit;
        _label.userInteractionEnabled = NO;
        _symbol.userInteractionEnabled = NO;
        [self addSubview:_symbol];
        [self addSubview:_label];
        self.isAccessibilityElement = YES;
        self.layer.cornerCurve = kCACornerCurveContinuous;
    }
    return self;
}
- (void)applyStyle:(NSDictionary *)style digits:(NSString *)digits {
    self.capsuleScale = [style[@"scale"] doubleValue];
    self.label.font = [UIFont monospacedDigitSystemFontOfSize:[style[@"fontSize"] doubleValue] weight:UIFontWeightMedium];
    self.label.textColor = DY778ColorFromHex(style[@"textColor"], UIColor.whiteColor);
    self.symbol.tintColor = self.label.textColor;
    self.symbol.hidden = ![style[@"showIcon"] boolValue];
    NSString *prefix = style[@"prefix"];
    NSString *text = prefix.length ? [NSString stringWithFormat:@"%@ %@", prefix, digits] : digits;
    self.label.text = text;
    self.backgroundColor = [DY778ColorFromHex(style[@"backgroundColor"], UIColor.blackColor) colorWithAlphaComponent:[style[@"opacity"] doubleValue]];
    self.accessibilityLabel = [NSString stringWithFormat:@"开播时长 %@", digits];
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}
- (CGSize)intrinsicContentSize {
    CGFloat scale = self.capsuleScale, icon = self.symbol.hidden ? 0 : 18 * scale;
    CGSize text = [self.label sizeThatFits:CGSizeMake(340, CGFLOAT_MAX)];
    return CGSizeMake(ceil(text.width + 20 * scale + icon), ceil(MAX(28 * scale, text.height + 8 * scale)));
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat padding = 10 * self.capsuleScale;
    CGFloat icon = self.symbol.hidden ? 0 : 18 * self.capsuleScale;
    CGFloat symbolSize = 12 * self.capsuleScale;
    self.symbol.frame = CGRectMake(padding, (self.bounds.size.height - symbolSize) / 2, symbolSize, symbolSize);
    self.label.frame = CGRectMake(padding + icon, 0, MAX(0, self.bounds.size.width - padding * 2 - icon), self.bounds.size.height);
    self.layer.cornerRadius = self.bounds.size.height / 2;
}
@end

@interface DY778LiveClockStyleEditor : UITableViewController <UIColorPickerViewControllerDelegate>
@property(nonatomic, strong) NSMutableDictionary *draft;
@property(nonatomic, strong) UIView *preview;
@property(nonatomic, strong) DY778LiveClockBadge *badge;
@property(nonatomic, copy) NSString *colorKey;
@end
@implementation DY778LiveClockStyleEditor
- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = @"直播时长样式";
        _draft = [DY778CurrentLiveClockStyle() mutableCopy];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    DY778StyleController(self);
    self.tableView.backgroundColor = DY778Background();
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    self.preview = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 180)];
    self.preview.backgroundColor = [UIColor colorWithWhite:.22 alpha:1];
    self.preview.layer.cornerRadius = 18;
    self.preview.clipsToBounds = YES;
    self.badge = [DY778LiveClockBadge new];
    [self.preview addSubview:self.badge];
    [self updatePreview];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; [self updatePreview]; }
- (void)updatePreview {
    [self.badge applyStyle:self.draft digits:@"01:23:45"];
    CGSize size = self.badge.intrinsicContentSize;
    size.width = MIN(size.width, MAX(0, self.preview.bounds.size.width - 24));
    self.badge.frame = CGRectMake((self.preview.bounds.size.width - size.width) / 2,
        (self.preview.bounds.size.height - size.height) / 2, size.width, size.height);
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 5; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 1 ? 2 : section == 2 ? 2 : section == 3 ? 3 : 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"实时预览", @"显示内容", @"大小", @"颜色", @""][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"示例时长用于预览，保存后立即应用。";
    if (section == 1) return @"关闭图标并清空前缀，即可只显示时分秒。";
    if (section == 2) return @"文字大小与胶囊大小独立调整。直播间内可拖至屏幕顶部，横竖屏分别记忆位置。";
    return nil;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 0) return 180;
    if (path.section == 2 || (path.section == 3 && path.row == 2)) return 86;
    return 54;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.backgroundColor = DY778CardBackground();
    cell.textLabel.textColor = UIColor.labelColor;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    if (path.section == 0) {
        self.preview.frame = CGRectInset(cell.contentView.bounds, 12, 12);
        self.preview.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [cell.contentView addSubview:self.preview];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (path.section == 1 && path.row == 0) {
        cell.textLabel.text = @"显示时钟图标";
        UISwitch *toggle = [UISwitch new];
        toggle.on = [self.draft[@"showIcon"] boolValue]; toggle.onTintColor = DY778Accent();
        [toggle addTarget:self action:@selector(iconChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (path.section == 1) {
        cell.textLabel.text = @"自定义前缀"; cell.detailTextLabel.text = [self.draft[@"prefix"] length] ? self.draft[@"prefix"] : @"仅时分秒";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (path.section == 2 || (path.section == 3 && path.row == 2)) {
        NSString *key = path.section == 3 ? @"opacity" : path.row == 0 ? @"fontSize" : @"scale";
        UISlider *slider = [UISlider new]; slider.accessibilityIdentifier = key;
        slider.minimumValue = path.section == 3 ? 0 : path.row == 0 ? 9 : .6;
        slider.maximumValue = path.section == 3 ? 1 : path.row == 0 ? 26 : 1.8;
        slider.value = [self.draft[key] floatValue]; slider.tintColor = DY778Accent();
        UILabel *label = [UILabel new]; label.tag = 701; label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        label.frame = CGRectMake(16, 10, cell.contentView.bounds.size.width - 32, 24);
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [cell.contentView addSubview:label];
        slider.frame = CGRectMake(16, 42, cell.contentView.bounds.size.width - 32, 32);
        slider.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [cell.contentView addSubview:slider];
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [self updateSliderLabel:slider]; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (path.section == 3) {
        NSString *key = path.row == 0 ? @"textColor" : @"backgroundColor";
        cell.textLabel.text = path.row == 0 ? @"文字颜色" : @"胶囊颜色";
        UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 28, 28)]; swatch.layer.cornerRadius = 14;
        swatch.layer.borderWidth = 1; swatch.layer.borderColor = UIColor.separatorColor.CGColor;
        swatch.backgroundColor = DY778ColorFromHex(self.draft[key], UIColor.whiteColor); cell.accessoryView = swatch;
    } else {
        cell.textLabel.text = @"恢复默认样式"; cell.textLabel.textColor = DY778Accent();
    }
    return cell;
}
- (void)updateSliderLabel:(UISlider *)slider {
    UILabel *label = (UILabel *)[slider.superview viewWithTag:701]; NSString *key = slider.accessibilityIdentifier;
    NSString *title = [key isEqual:@"fontSize"] ? @"文字大小" : [key isEqual:@"scale"] ? @"胶囊大小" : @"背景不透明度";
    slider.accessibilityLabel=title;
    label.text = [key isEqual:@"fontSize"] ? [NSString stringWithFormat:@"%@  %.0f pt", title, slider.value] :
        [NSString stringWithFormat:@"%@  %.0f%%", title, slider.value * 100];
}
- (void)sliderChanged:(UISlider *)slider {
    BOOL font = [slider.accessibilityIdentifier isEqual:@"fontSize"];
    slider.value = font ? round(slider.value) : round(slider.value * 100) / 100;
    self.draft[slider.accessibilityIdentifier] = @(slider.value);
    [self updateSliderLabel:slider]; [self updatePreview];
}
- (void)iconChanged:(UISwitch *)toggle { self.draft[@"showIcon"] = @(toggle.on); [self updatePreview]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 1 && path.row == 1) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自定义前缀" message:@"最多 20 个字，留空只显示时分秒。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.text = self.draft[@"prefix"]; field.placeholder = @"开播"; }];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"完成" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            weakSelf.draft[@"prefix"] = alert.textFields.firstObject.text ?: @"";
            weakSelf.draft = [DY778NormalizeLiveClockStyle(weakSelf.draft) mutableCopy];
            [weakSelf.tableView reloadData]; [weakSelf updatePreview];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    } else if (path.section == 3 && path.row < 2) {
        self.colorKey = path.row == 0 ? @"textColor" : @"backgroundColor";
        UIColorPickerViewController *picker = [UIColorPickerViewController new]; picker.supportsAlpha = NO;
        picker.selectedColor = DY778ColorFromHex(self.draft[self.colorKey], UIColor.whiteColor); picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    } else if (path.section == 4) {
        self.draft = [DY778NormalizeLiveClockStyle(nil) mutableCopy]; [tableView reloadData]; [self updatePreview];
    }
}
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)picker {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![picker.selectedColor getRed:&r green:&g blue:&b alpha:&a] || !self.colorKey.length) return;
    self.draft[self.colorKey] = [NSString stringWithFormat:@"#%02X%02X%02X", (unsigned)lround(r * 255), (unsigned)lround(g * 255), (unsigned)lround(b * 255)];
    [self.tableView reloadData]; [self updatePreview];
}
- (void)save {
    DY778Set(@"liveInfo.clockAppearance", DY778NormalizeLiveClockStyle(self.draft));
    DY778SuccessToast(@"直播时长样式已保存");
    if (self.navigationController.viewControllers.count > 1) [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
@end
void DY778PresentLiveClockStyle(UIViewController *source) { DY778PresentController(source, [DY778LiveClockStyleEditor new]); }
