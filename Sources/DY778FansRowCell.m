// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansRowCell.h"
#import "DY778FansPresentationModel.h"
#import "DY778Avatar.h"
#import "DY778Core.h"
@interface DY778FansRowCell ()
@property(nonatomic,strong) UIImageView *portrait;
@property(nonatomic,strong) UILabel *nameLabel,*handleLabel,*detailLabel,*memberLabel;
@property(nonatomic,copy,readwrite) NSString *representedID;
@end
@implementation DY778FansRowCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self=[super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor=DY778CardBackground();
        _portrait=[UIImageView new]; _portrait.contentMode=UIViewContentModeScaleAspectFill;
        _portrait.clipsToBounds=YES; _portrait.layer.cornerRadius=24;
        _portrait.tintColor=UIColor.tertiaryLabelColor; _portrait.backgroundColor=UIColor.tertiarySystemFillColor;
        _portrait.translatesAutoresizingMaskIntoConstraints=NO;
        _nameLabel=[UILabel new]; _handleLabel=[UILabel new]; _detailLabel=[UILabel new]; _memberLabel=[UILabel new];
        NSArray *labels=@[_nameLabel,_handleLabel,_detailLabel,_memberLabel];
        NSArray *styles=@[UIFontTextStyleBody,UIFontTextStyleFootnote,UIFontTextStyleFootnote,UIFontTextStyleFootnote];
        for (NSUInteger i=0;i<labels.count;i++) {
            UILabel *label=labels[i]; label.font=[UIFont preferredFontForTextStyle:styles[i]];
            label.adjustsFontForContentSizeCategory=YES; label.numberOfLines=i<2 ? 1 : 0;
            label.lineBreakMode=NSLineBreakByTruncatingTail;
            label.textColor=i==0 ? UIColor.labelColor : UIColor.secondaryLabelColor;
        }
        _nameLabel.font=[UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]];
        UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:labels];
        stack.axis=UILayoutConstraintAxisVertical; stack.spacing=5; stack.translatesAutoresizingMaskIntoConstraints=NO;
        [self.contentView addSubview:_portrait]; [self.contentView addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [_portrait.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_portrait.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:16],
            [_portrait.widthAnchor constraintEqualToConstant:48],[_portrait.heightAnchor constraintEqualToConstant:48],
            [_portrait.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-16],
            [stack.leadingAnchor constraintEqualToAnchor:_portrait.trailingAnchor constant:12],
            [stack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [stack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:14],
            [stack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-14]]];
    } return self;
}
- (void)configureEntry:(NSDictionary *)entry detail:(NSString *)detail {
    NSString *(^text)(id)=^NSString *(id value) { return [value isKindOfClass:NSString.class] ? value : @""; };
    self.representedID=text(entry[@"id"]);
    self.nameLabel.text=text(entry[@"name"]).length ? entry[@"name"] : @"主播资料待更新";
    self.handleLabel.text=[NSString stringWithFormat:@"抖音号：%@",text(entry[@"handle"]).length ? entry[@"handle"] : @"暂未提供"];
    self.detailLabel.text=detail; self.detailLabel.hidden=!detail.length;
    self.detailLabel.textColor=UIColor.secondaryLabelColor;
    self.memberLabel.hidden=YES; self.memberLabel.text=nil;
    self.backgroundColor=DY778CardBackground(); self.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    self.selectionStyle=UITableViewCellSelectionStyleDefault;
    DY778LoadAvatar(self.portrait,text(entry[@"avatarURL"]),[NSString stringWithFormat:@"fans/%@",self.representedID]);
}
- (void)configureCheckinRow:(NSDictionary *)row account:(NSString *)account selected:(BOOL)selected {
    self.representedID = row[@"key"];
    self.nameLabel.text = row[@"title"];
    self.detailLabel.text = row[@"subtitle"];
    self.detailLabel.hidden = NO;
    self.handleLabel.hidden = YES;
    self.memberLabel.hidden = YES;
    self.tintColor = DY778Accent();
    self.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    self.accessibilityTraits = (self.accessibilityTraits & ~UIAccessibilityTraitSelected) | (selected ? UIAccessibilityTraitSelected : 0);
    NSString *identity = [NSString stringWithFormat:@"checkin/%@/%@",account,self.representedID];
    DY778LoadAvatarURLs(self.portrait,row[@"avatarURLs"],identity);
}
- (void)configureRelation:(NSDictionary *)row {
    NSMutableDictionary *entry=[([row[@"entry"] isKindOfClass:NSDictionary.class] ? row[@"entry"] : @{}) mutableCopy];
    entry[@"id"]=DY778FansRelationIdentity(row);
    [self configureEntry:entry detail:DY778FansRelationBadgeText(row)];
    self.detailLabel.textColor=[row[@"light"] isEqual:@"lit"] ? DY778Accent() : UIColor.secondaryLabelColor;
    self.memberLabel.text=DY778FansRelationMemberText(row); self.memberLabel.hidden=NO;
    self.memberLabel.textColor=[row[@"memberState"] isEqual:@"member"] ? UIColor.systemOrangeColor : UIColor.secondaryLabelColor;
    self.accessoryType=UITableViewCellAccessoryNone; self.selectionStyle=UITableViewCellSelectionStyleNone;
}
@end
