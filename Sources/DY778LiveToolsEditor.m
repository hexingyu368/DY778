// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveToolsEditor.h"
#import "DY778LiveToolsPresets.h"
#import "DY778LiveToolsPolicy.h"
#import "DY778Core.h"

@interface DY778LiveToolsEditorController () <UITableViewDataSource, UITableViewDelegate, UITextViewDelegate>
@property(nonatomic, strong) NSMutableArray<NSString *> *presets;
@property(nonatomic, copy) NSString *selectedText;
@property(nonatomic, strong) UISegmentedControl *sendMode;
@property(nonatomic, strong) UILabel *modeHint;
@property(nonatomic, copy) NSString *editingText;
@property(nonatomic) BOOL composing;
@property(nonatomic) BOOL closing;
@property(nonatomic, strong) UIView *card;
@property(nonatomic, strong) UIScrollView *scrollView;
@property(nonatomic, strong) NSLayoutConstraint *scrollBottom;
@property(nonatomic, strong) UIStackView *body;
@property(nonatomic, strong) UIStackView *browser;
@property(nonatomic, strong) UIStackView *composer;
@property(nonatomic, strong) UILabel *titleLabel;
@property(nonatomic, strong) UIButton *addButton;
@property(nonatomic, strong) UITableView *tableView;
@property(nonatomic, strong) NSLayoutConstraint *tableHeight;
@property(nonatomic, strong) UILabel *listLabel;
@property(nonatomic, strong) UIButton *editButton;
@property(nonatomic, strong) UIButton *deleteButton;
@property(nonatomic, strong) UITextView *textView;
@property(nonatomic, strong) UILabel *placeholder;
@property(nonatomic, strong) UILabel *textCount;
@property(nonatomic, strong) UIButton *saveButton;
@property(nonatomic, strong) UITextField *intervalField;
@property(nonatomic, strong) UISegmentedControl *quickIntervals;
@property(nonatomic, strong) UILabel *intervalHint;
@property(nonatomic, strong) UILabel *statusLabel;
@property(nonatomic, strong) UIButton *startButton;
@property(nonatomic, strong) UIButton *stopButton;
@end

@implementation DY778LiveToolsEditorController

- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style color:(UIColor *)color {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}

- (UIStackView *)stack:(NSArray<UIView *> *)views vertical:(BOOL)vertical {
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis = vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    stack.spacing = vertical ? 12 : 8;
    stack.alignment = UIStackViewAlignmentFill;
    return stack;
}

- (UIButton *)button:(NSString *)title primary:(BOOL)primary action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:primary ? DY778AccentForeground() : DY778Accent() forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.backgroundColor = primary ? DY778Accent() : UIColor.secondarySystemBackgroundColor;
    button.layer.cornerRadius = 12;
    button.contentEdgeInsets = UIEdgeInsetsMake(10, 10, 10, 10);
    NSLayoutConstraint *height = [button.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    height.priority = 999;
    height.active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = DY778InterfaceStyle();
    self.view.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:.42];
    self.view.accessibilityViewIsModal = YES;
    NSUserDefaults *preferences = DY778Preferences();
    NSArray *restored = DY778LiveToolsRestorePresets([preferences objectForKey:@"liveTools.presets"],
                                                    DY778String(@"liveTools.text"), DY778Bool(@"liveTools.presetsMigrated"));
    self.presets = [restored mutableCopy];
    NSString *remembered = DY778String(@"liveTools.selectedText");
    NSString *preferred = self.scheduleActive ? self.initialText : remembered;
    self.selectedText = [self.presets containsObject:preferred ?: @""] ? preferred :
        ([self.presets containsObject:self.initialText ?: @""] ? self.initialText : self.presets.firstObject);
    [self persistPresets];

    self.scrollView = [UIScrollView new];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.scrollView.alwaysBounceVertical = NO;
    [self.view addSubview:self.scrollView];
    self.scrollBottom = [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor];
    UIView *content = [UIView new];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:content];
    self.card = [UIView new];
    self.card.translatesAutoresizingMaskIntoConstraints = NO;
    self.card.backgroundColor = UIColor.systemBackgroundColor;
    self.card.layer.cornerRadius = 20;
    [content addSubview:self.card];
    NSLayoutConstraint *width = [self.card.widthAnchor constraintEqualToAnchor:content.widthAnchor constant:-32];
    width.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor], self.scrollBottom,
        [content.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor],
        [content.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor],
        [content.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor],
        [content.heightAnchor constraintGreaterThanOrEqualToAnchor:self.scrollView.frameLayoutGuide.heightAnchor],
        width, [self.card.widthAnchor constraintLessThanOrEqualToConstant:390],
        [self.card.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [self.card.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
        [self.card.topAnchor constraintGreaterThanOrEqualToAnchor:content.topAnchor constant:16],
        [self.card.bottomAnchor constraintLessThanOrEqualToAnchor:content.bottomAnchor constant:-16]
    ]];
    self.titleLabel = [self label:@"定时发送弹幕" style:UIFontTextStyleHeadline color:UIColor.labelColor];
    self.titleLabel.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.addButton = [self button:@"" primary:NO action:@selector(addPreset)];
    [self.addButton setImage:[UIImage systemImageNamed:@"plus"] forState:UIControlStateNormal];
    self.addButton.accessibilityLabel = @"添加预选弹幕";
    NSLayoutConstraint *addWidth = [self.addButton.widthAnchor constraintEqualToConstant:44];
    addWidth.priority = 999; addWidth.active = YES;
    UIStackView *header = [self stack:@[self.titleLabel, self.addButton] vertical:NO];
    header.alignment = UIStackViewAlignmentCenter;
    self.browser = [self makeBrowser];
    self.composer = [self makeComposer];
    UIStackView *body = [self stack:@[header, self.browser] vertical:YES];
    self.body = body;
    body.translatesAutoresizingMaskIntoConstraints = NO;
    [self.card addSubview:body];
    [NSLayoutConstraint activateConstraints:@[
        [body.topAnchor constraintEqualToAnchor:self.card.topAnchor constant:14],
        [body.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor constant:-18],
        [body.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:18],
        [body.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-18]
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillHideNotification object:nil];
    [self reloadPresets];
    [self updateStatus];
}

- (UIStackView *)makeBrowser {
    self.sendMode = [[UISegmentedControl alloc] initWithItems:@[@"单条重复",@"顺序循环",@"随机发送"]];
    self.sendMode.accessibilityLabel = @"定时弹幕发送模式";
    self.sendMode.selectedSegmentTintColor = DY778Accent();
    [self.sendMode setTitleTextAttributes:@{NSForegroundColorAttributeName:DY778AccentForeground()} forState:UIControlStateSelected];
    NSInteger mode = (NSInteger)DY778Number(@"liveTools.sendMode");
    self.sendMode.selectedSegmentIndex = mode>=0 && mode<=2 ? mode : 0;
    [self.sendMode addTarget:self action:@selector(updateModeHint) forControlEvents:UIControlEventValueChanged];
    self.modeHint = [self label:@"" style:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    [self updateModeHint];
    self.listLabel = [self label:@"预选弹幕" style:UIFontTextStyleSubheadline color:UIColor.labelColor];
    self.editButton = [self button:@"编辑" primary:NO action:@selector(editSelected)];
    self.deleteButton = [self button:@"删除" primary:NO action:@selector(deleteSelected)];
    [self.deleteButton setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    [self.editButton.widthAnchor constraintEqualToConstant:56].active = YES;
    [self.deleteButton.widthAnchor constraintEqualToConstant:56].active = YES;
    UIStackView *listHeader = [self stack:@[self.listLabel, self.editButton, self.deleteButton] vertical:NO];
    listHeader.alignment = UIStackViewAlignmentCenter;
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    self.tableView.backgroundColor = UIColor.secondarySystemBackgroundColor;
    self.tableView.layer.cornerRadius = 12;
    self.tableView.clipsToBounds = YES;
    self.tableView.tableFooterView = [UIView new];
    self.tableView.tintColor = DY778Accent();
    self.tableView.accessibilityLabel = @"预选弹幕列表";
    self.tableHeight = [self.tableView.heightAnchor constraintEqualToConstant:128];
    self.tableHeight.priority = 999;
    self.tableHeight.active = YES;
    UILabel *intervalTitle = [self label:@"发送间隔" style:UIFontTextStyleSubheadline color:UIColor.labelColor];
    self.intervalField = [UITextField new];
    self.intervalField.text = [NSString stringWithFormat:@"%.0f", DY778LiveToolsInterval(self.initialInterval)];
    self.intervalField.placeholder = @"10";
    self.intervalField.keyboardType = UIKeyboardTypeNumberPad;
    self.intervalField.borderStyle = UITextBorderStyleRoundedRect;
    self.intervalField.textAlignment = NSTextAlignmentCenter;
    self.intervalField.textColor = UIColor.labelColor;
    self.intervalField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.intervalField.accessibilityLabel = @"自定义发送间隔，3 到 600 秒";
    [self.intervalField.widthAnchor constraintEqualToConstant:92].active = YES;
    [self.intervalField.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [self.intervalField addTarget:self action:@selector(intervalChanged) forControlEvents:UIControlEventEditingChanged];
    UIToolbar *toolbar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    toolbar.items = @[[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil],
                      [[UIBarButtonItem alloc] initWithTitle:@"完成" style:UIBarButtonItemStyleDone target:self action:@selector(endInput)]];
    self.intervalField.inputAccessoryView = toolbar;
    UILabel *unit = [self label:@"秒" style:UIFontTextStyleSubheadline color:UIColor.secondaryLabelColor];
    [unit setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *intervalRow = [self stack:@[intervalTitle, self.intervalField, unit] vertical:NO];
    intervalRow.alignment = UIStackViewAlignmentCenter;
    self.quickIntervals = [[UISegmentedControl alloc] initWithItems:@[@"10 秒", @"30 秒", @"60 秒", @"300 秒", @"600 秒"]];
    self.quickIntervals.selectedSegmentTintColor = DY778Accent();
    [self.quickIntervals setTitleTextAttributes:@{NSForegroundColorAttributeName:DY778AccentForeground()} forState:UIControlStateSelected];
    [self.quickIntervals addTarget:self action:@selector(quickIntervalChanged) forControlEvents:UIControlEventValueChanged];
    self.quickIntervals.accessibilityLabel = @"常用发送间隔";
    self.intervalHint = [self label:@"" style:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    UILabel *risk = [self label:@"注意抖音风控\n频繁或重复发送可能被限制，无法保证每次正常发送。建议延长发送间隔。" style:UIFontTextStyleFootnote color:UIColor.systemRedColor];
    UIStackView *riskBox = [self stack:@[risk] vertical:YES];
    riskBox.backgroundColor = [UIColor.systemRedColor colorWithAlphaComponent:.07];
    riskBox.layer.cornerRadius = 10;
    riskBox.layoutMarginsRelativeArrangement = YES;
    riskBox.layoutMargins = UIEdgeInsetsMake(10, 12, 10, 12);
    self.statusLabel = [self label:@"" style:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    UIButton *close = [self button:@"关闭" primary:NO action:@selector(close)];
    self.stopButton = [self button:@"停止" primary:NO action:@selector(stop)];
    [self.stopButton setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    self.startButton = [self button:@"开始定时" primary:YES action:@selector(start)];
    UIStackView *actions = [self stack:@[close, self.stopButton, self.startButton] vertical:NO];
    actions.distribution = UIStackViewDistributionFillEqually;
    UIStackView *browser = [self stack:@[self.sendMode, self.modeHint, listHeader, self.tableView, intervalRow, self.quickIntervals,
                                       self.intervalHint, riskBox, self.statusLabel, actions] vertical:YES];
    browser.spacing = 10;
    return browser;
}

- (UIStackView *)makeComposer {
    UILabel *help = [self label:@"保存后加入预选列表，选中后即可定时发送。" style:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    self.textView = [UITextView new];
    self.textView.backgroundColor = UIColor.secondarySystemBackgroundColor;
    self.textView.layer.cornerRadius = 12;
    self.textView.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.textView.adjustsFontForContentSizeCategory = YES;
    self.textView.textColor = UIColor.labelColor;
    self.textView.textContainerInset = UIEdgeInsetsMake(12, 10, 12, 10);
    self.textView.delegate = self;
    self.textView.accessibilityLabel = @"预选弹幕内容，最多 120 字";
    NSLayoutConstraint *height = [self.textView.heightAnchor constraintEqualToConstant:120];
    height.priority = 999;
    height.active = YES;
    self.placeholder = [self label:@"输入弹幕内容（最多 120 字）" style:UIFontTextStyleBody color:UIColor.placeholderTextColor];
    self.placeholder.translatesAutoresizingMaskIntoConstraints = NO;
    self.placeholder.userInteractionEnabled = NO;
    [self.textView addSubview:self.placeholder];
    [NSLayoutConstraint activateConstraints:@[
        [self.placeholder.topAnchor constraintEqualToAnchor:self.textView.frameLayoutGuide.topAnchor constant:12],
        [self.placeholder.leadingAnchor constraintEqualToAnchor:self.textView.frameLayoutGuide.leadingAnchor constant:15],
        [self.placeholder.trailingAnchor constraintLessThanOrEqualToAnchor:self.textView.frameLayoutGuide.trailingAnchor constant:-12]
    ]];
    self.textCount = [self label:@"0 / 120 字" style:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    self.textCount.textAlignment = NSTextAlignmentRight;
    UIButton *cancel = [self button:@"取消" primary:NO action:@selector(cancelCompose)];
    self.saveButton = [self button:@"保存并选中" primary:YES action:@selector(savePreset)];
    UIStackView *actions = [self stack:@[cancel, self.saveButton] vertical:NO];
    actions.distribution = UIStackViewDistributionFillEqually;
    return [self stack:@[help, self.textView, self.textCount, actions] vertical:YES];
}

- (void)persistPresets {
    DY778Set(@"liveTools.presets", [self.presets copy]);
    DY778Set(@"liveTools.presetsMigrated", @YES);
    DY778Set(@"liveTools.selectedText", self.selectedText ?: @"");
}

- (void)reloadPresets {
    self.listLabel.text = [NSString stringWithFormat:@"预选弹幕（%lu）", (unsigned long)self.presets.count];
    self.editButton.enabled = self.deleteButton.enabled = self.selectedText.length > 0;
    self.editButton.alpha = self.deleteButton.alpha = self.selectedText.length ? 1 : .4;
    self.tableHeight.constant = self.presets.count ? MIN(216, MAX(76, self.presets.count * 72)) : 96;
    if (!self.presets.count) {
        UILabel *empty = [self label:@"暂无预选弹幕\n点击右上角＋添加" style:UIFontTextStyleSubheadline color:UIColor.secondaryLabelColor];
        empty.textAlignment = NSTextAlignmentCenter;
        self.tableView.backgroundView = empty;
    } else self.tableView.backgroundView = nil;
    [self.tableView reloadData];
    [self intervalChanged];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.presets.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"preset"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"preset"];
    NSString *text = self.presets[(NSUInteger)path.row];
    BOOL selected = [text isEqualToString:self.selectedText];
    cell.backgroundColor = selected ? [DY778Accent() colorWithAlphaComponent:.10] : UIColor.clearColor;
    cell.textLabel.text = text;
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.textColor = UIColor.labelColor;
    cell.detailTextLabel.text = selected ? @"已选中" : @"点击选中";
    cell.detailTextLabel.textColor = selected ? DY778Accent() : UIColor.secondaryLabelColor;
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    cell.accessibilityLabel = text;
    cell.accessibilityValue = selected ? @"已选中" : @"未选中";
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    if ((NSUInteger)path.row >= self.presets.count) return;
    self.selectedText = self.presets[(NSUInteger)path.row];
    DY778Set(@"liveTools.selectedText", self.selectedText);
    [self.view endEditing:YES];
    [self reloadPresets];
}

- (void)addPreset {
    if (self.presets.count >= DY778_LIVE_TOOLS_MAX_PRESETS) {
        DY778ShowNotice(self, @"预选已满", @"最多保存 50 条，请先删除不再使用的弹幕。");
        return;
    }
    [self beginCompose:nil];
}

- (void)editSelected { if (self.selectedText.length) [self beginCompose:self.selectedText]; }

- (void)beginCompose:(NSString *)text {
    if (self.closing) return;
    self.composing = YES;
    self.editingText = text;
    self.titleLabel.text = text ? @"编辑预选弹幕" : @"添加预选弹幕";
    self.addButton.hidden = YES;
    [self.body removeArrangedSubview:self.browser];
    [self.browser removeFromSuperview];
    [self.body addArrangedSubview:self.composer];
    self.textView.text = text ?: @"";
    [self textViewDidChange:self.textView];
    [self.view layoutIfNeeded];
    [self.scrollView setContentOffset:CGPointZero animated:NO];
    [self.textView becomeFirstResponder];
}

- (void)cancelCompose {
    [self.view endEditing:YES];
    self.composing = NO;
    self.editingText = nil;
    self.titleLabel.text = @"定时发送弹幕";
    self.addButton.hidden = NO;
    [self.body removeArrangedSubview:self.composer];
    [self.composer removeFromSuperview];
    [self.body addArrangedSubview:self.browser];
    [self reloadPresets];
}

- (void)savePreset {
    if (self.textView.markedTextRange || self.closing) return;
    NSString *text = DY778LiveToolsNormalizeText(self.textView.text);
    if (!text.length) return;
    NSUInteger existing = [self.presets indexOfObject:text];
    NSUInteger editing = self.editingText ? [self.presets indexOfObject:self.editingText] : NSNotFound;
    BOOL duplicate = existing != NSNotFound && existing != editing;
    if (existing == NSNotFound) {
        if (editing != NSNotFound) self.presets[editing] = text;
        else if (self.presets.count < DY778_LIVE_TOOLS_MAX_PRESETS) [self.presets addObject:text];
        else return;
    }
    self.selectedText = text;
    [self persistPresets];
    [self cancelCompose];
    NSUInteger selected = [self.presets indexOfObject:text];
    if (selected != NSNotFound) [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)selected inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    if (duplicate) DY778ShowToast(@"liveTools", @"已有相同内容，已选中该条", NO, NO);
}

- (void)deleteSelected {
    NSString *text = self.selectedText;
    if (!text.length) return;
    [self.view endEditing:YES];
    __weak typeof(self) weakSelf = self;
    DY778Confirm(self, @"删除这条预选弹幕？", @"删除后将从预选列表移除。正在运行的任务会保留已设置的内容，如需停止请点击“停止”。", @"删除", YES, ^{
        DY778LiveToolsEditorController *editor = weakSelf;
        if (!editor || editor.closing) return;
        [editor.presets removeObject:text];
        if ([editor.selectedText isEqualToString:text]) editor.selectedText = editor.presets.firstObject;
        [editor persistPresets];
        [editor reloadPresets];
    });
}

- (void)textViewDidChange:(UITextView *)textView {
    if (!textView.markedTextRange) {
        NSString *limited = DY778LiveToolsLimitText(textView.text);
        if (![limited isEqualToString:textView.text]) {
            NSRange selection = textView.selectedRange;
            textView.text = limited;
            textView.selectedRange = NSMakeRange(MIN(selection.location, limited.length), 0);
        }
    }
    self.placeholder.hidden = textView.text.length > 0;
    self.textCount.text = [NSString stringWithFormat:@"%lu / 120 字", (unsigned long)DY778LiveToolsTextLength(textView.text)];
    self.saveButton.enabled = !textView.markedTextRange && DY778LiveToolsNormalizeText(textView.text).length > 0;
    self.saveButton.alpha = self.saveButton.enabled ? 1 : .45;
}

- (BOOL)readInterval:(NSTimeInterval *)interval {
    NSString *text = [self.intervalField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return DY778LiveToolsParseSeconds(text.UTF8String, interval);
}

- (void)intervalChanged {
    NSTimeInterval interval = 0;
    BOOL valid = [self readInterval:&interval];
    self.intervalHint.text = valid ? @"支持 3–600 秒的整数 · 默认 10 秒" : @"请输入 3–600 的整数秒数";
    self.intervalHint.textColor = valid ? UIColor.secondaryLabelColor : UIColor.systemRedColor;
    NSArray<NSNumber *> *values = @[@10, @30, @60, @300, @600];
    NSUInteger index = valid ? [values indexOfObject:@(interval)] : NSNotFound;
    self.quickIntervals.selectedSegmentIndex = index == NSNotFound ? UISegmentedControlNoSegment : (NSInteger)index;
    self.startButton.enabled = valid && [self.presets containsObject:self.selectedText ?: @""] && !self.closing;
    self.startButton.alpha = self.startButton.enabled ? 1 : .45;
}

- (void)quickIntervalChanged {
    NSInteger index = self.quickIntervals.selectedSegmentIndex;
    NSArray<NSNumber *> *values = @[@10, @30, @60, @300, @600];
    if (index < 0 || (NSUInteger)index >= values.count) return;
    self.intervalField.text = values[(NSUInteger)index].stringValue;
    [self.view endEditing:YES];
    [self intervalChanged];
}

- (void)setScheduleActive:(BOOL)scheduleActive {
    _scheduleActive = scheduleActive;
    if (self.isViewLoaded) [self updateStatus];
}

- (void)updateModeHint {
    switch (self.sendMode.selectedSegmentIndex) {
        case DY778LiveSendOrdered: self.modeHint.text=@"从选中项开始，按列表顺序循环发送全部预选。"; break;
        case DY778LiveSendRandom: self.modeHint.text=@"从全部预选中随机发送，多条时不会连续发送同一条。"; break;
        default: self.modeHint.text=@"仅定时发送选中的一条弹幕。"; break;
    }
}

- (void)updateStatus {
    self.stopButton.hidden = !self.scheduleActive;
    [self.startButton setTitle:self.scheduleActive ? @"更新并开始" : @"开始定时" forState:UIControlStateNormal];
    self.statusLabel.text = self.scheduleActive ? @"已有任务继续运行；修改模式、列表或间隔后，点击“更新并开始”生效。" : @"首次发送会等待一个完整间隔；离开直播间或进入后台后停止。";
}

- (void)endInput { [self.view endEditing:YES]; }

- (void)keyboardChanged:(NSNotification *)note {
    CGRect keyboard = [self.view convertRect:[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil];
    CGRect overlap = CGRectIntersection(self.view.bounds, keyboard);
    BOOL hidden = [note.name isEqualToString:UIKeyboardWillHideNotification] || CGRectIsNull(overlap) || CGRectIsEmpty(overlap);
    CGFloat covered = hidden ? 0 : MAX(0, CGRectGetMaxY(self.view.bounds) - self.view.safeAreaInsets.bottom - CGRectGetMinY(keyboard));
    self.scrollBottom.constant = -MIN(covered, MAX(0, self.view.bounds.size.height - self.view.safeAreaInsets.top - self.view.safeAreaInsets.bottom - 80));
    NSTimeInterval duration = [note.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    [UIView animateWithDuration:duration animations:^{
        [self.view layoutIfNeeded];
        if (!hidden) {
            UIView *field = self.composing ? self.textView : self.intervalField;
            CGRect rect = [field convertRect:field.bounds toView:self.scrollView];
            [self.scrollView scrollRectToVisible:CGRectInset(rect, 0, -12) animated:NO];
        }
    }];
}

- (void)start {
    NSTimeInterval interval = 0;
    if (self.closing || ![self readInterval:&interval] || ![self.presets containsObject:self.selectedText ?: @""]) return;
    self.closing = YES;
    NSString *text = self.selectedText;
    DY778Set(@"liveTools.sendMode", @(self.sendMode.selectedSegmentIndex));
    [self.view endEditing:YES];
    void (^action)(NSString *, NSTimeInterval) = self.startAction;
    self.startAction = nil; self.stopAction = nil;
    [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:^{ if (action) action(text, interval); }];
}

- (void)stop {
    if (self.closing) return;
    self.closing = YES;
    [self.view endEditing:YES];
    dispatch_block_t action = self.stopAction;
    self.startAction = nil; self.stopAction = nil;
    if (action) action();
    [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:^{ DY778ShowToast(@"liveTools", @"定时弹幕已停止", NO, NO); }];
}

- (void)close {
    if (self.closing) return;
    self.closing = YES;
    [self.view endEditing:YES];
    self.startAction = nil; self.stopAction = nil;
    [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
@end
