// The iPad and iPhone app's launcher: a settings screen with the port's
// options (the Mac launcher's, launcher_options.h, plus the device's
// resolution and frame limit) and a Play button. Shown on the main thread before the game
// starts (main.cpp, in SDL's main); the run loop turns until Play, then the
// options go into the environment and the game starts in this process.

#import <UIKit/UIKit.h>

#include <TargetConditionals.h>

#if !TARGET_OS_TV
void PresentIosModsManager(UIViewController* presenter);
#endif

#include <algorithm>
#include <array>
#include <cstdio>
#include <string>
#include <vector>

#include "achievements.h"
#include "launcher_options.h"
#if !TARGET_OS_TV
#include "launcher_shader_preparation.h"
#endif
#include "launcher_text_ios.h"
namespace {

// The game's resolution (its -width/-height) and frame limit.
NSString* const kIosResolutionKey = @"IosResolution";  // index into Resolutions()
// Stored choices: 0: 60, 1: 40, 2: 30, 3: unlimited (kept for
// compatibility with existing installs), 4: 24.

NSString* const kIosFrameLimitKey = @"IosFrameLimit";
struct Resolution {
  int w, h;
  NSString* title;
};
const std::array<Resolution, 4> kIpadResolutions = {{
    {1536, 1152, @"1536×1152"},
    {1792, 1344, @"1792×1344"},
    {2048, 1536, @"2048×1536"},
    {2732, 2048, @"2732×2048"},
}};

bool IsPhone() { return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone; }

// The resolutions the launcher offers. On an iPhone they are also the
// display modes the game is given besides the usual ones (IosPhoneDisplay).
const std::array<Resolution, 4>& Resolutions() {
  if (!IsPhone()) return kIpadResolutions;
  // Use the phone's landscape aspect at every quality level. The renderer
  // preserves the back buffer's aspect, so the iPad's 4:3 presets leave bars.
  static const auto phone = [] {
    const CGSize size = UIScreen.mainScreen.nativeBounds.size;
    const double width = std::max(size.width, size.height);
    const double height = std::min(size.width, size.height);
    const double scales[] = {0.5, 2.0 / 3.0, 5.0 / 6.0, 1.0};
    std::array<Resolution, 4> result;
    for (size_t i = 0; i < result.size(); ++i) {
      const int w = std::max(2, int(width * scales[i]) / 2 * 2);
      const int h = std::max(2, int(height * scales[i]) / 2 * 2);
      result[i] = {w, h, [NSString stringWithFormat:@"%d×%d", w, h]};
    }
    return result;
  }();
  return phone;
}
// GTAIV_FPS_LIMIT for a stored frame limit (0: none). The first choice is
// 60: no limiter on a 60 Hz screen, which paces the frames itself (as
// before there were faster screens here), a limiter of 60 on a faster one.
int FrameLimit(NSInteger choice) {
  switch (choice) {
    case 1: return 40;
    case 2: return 30;
    case 3: return 0;
    case 4: return 24;
    case 5: return (int)std::min<NSInteger>(90,UIScreen.mainScreen.maximumFramesPerSecond);
    case 6: return (int)std::min<NSInteger>(120,UIScreen.mainScreen.maximumFramesPerSecond);
    default: return UIScreen.mainScreen.maximumFramesPerSecond > 60 ? 60 : 0;
  }
}
// Keep the old saved value 3 as Unlimited while showing 24 before Unlimited.
NSInteger FrameLimitSegment(NSInteger stored) {
  if(stored==5||stored==6) return UIScreen.mainScreen.maximumFramesPerSecond>=120 ? stored : 0;
  return stored == 3 ? 4 : stored == 4 ? 3 : std::clamp<NSInteger>(stored, 0, 2);
}
NSInteger FrameLimitStoredValue(NSInteger segment) {
  return FrameLimitSegment(segment);
}

NSString* const kInterfaceLanguageKey = @"LauncherInterfaceLanguage";
NSString* const kTrainerGodModeKey = @"TrainerGodMode";
NSString* const kTrainerAutoHealKey = @"TrainerAutoHeal";
NSString* InterfaceLanguageCode(NSUserDefaults* defaults) {
  NSString* saved = [defaults stringForKey:kInterfaceLanguageKey];
  if ([saved isEqualToString:@"en"] || [saved isEqualToString:@"fr"] ||
      [saved isEqualToString:@"de"] || [saved isEqualToString:@"it"] ||
      [saved isEqualToString:@"es"] || [saved isEqualToString:@"ru"]) return saved;
  if (saved && ![saved isEqualToString:@"system"]) return @"en";
  NSString* preferred = NSLocale.preferredLanguages.firstObject.lowercaseString ?: @"en";
  for (NSString* code in @[@"fr", @"de", @"it", @"es", @"ru"])
    if ([preferred hasPrefix:code]) return code;
  return @"en";
}
NSString* UiText(NSString* key, NSUserDefaults* defaults);
NSInteger InterfaceLanguageIndex(NSUserDefaults* defaults) {
  NSString* saved = [defaults stringForKey:kInterfaceLanguageKey] ?: @"system";
  NSArray* codes = @[@"system", @"en", @"fr", @"de", @"it", @"es", @"ru"];
  NSUInteger index = [codes indexOfObject:saved];
  return index == NSNotFound ? 0 : NSInteger(index);
}
NSArray<NSString*>* InterfaceLanguageTitles(NSUserDefaults* defaults) {
  return @[
    UiText(@"Same as the system", defaults), @"English", @"Français",
    @"Deutsch", @"Italiano", @"Español", @"Русский"
  ];
}
NSString* UiText(NSString* key, NSUserDefaults* defaults) {
  NSDictionary* en = @{
    @"Same as the system": @"Same as the system", @"Game": @"Game", @"Trainer": @"Trainer", @"God mode": @"God mode", @"Auto-heal": @"Auto-heal", @"Mods": @"Mods", @"Manage Mods": @"Manage Mods",
    @"Game language": @"Game language", @"Interface language": @"Interface language",
    @"Graphics": @"Graphics", @"Resolution": @"Resolution",
    @"Anti-aliasing": @"Anti-aliasing", @"Frame limit": @"Frame limit",
    @"Off": @"Off", @"Unlimited": @"Unlimited", @"Play": @"Play"
  };
  NSDictionary* fr = @{
    @"Same as the system": @"Comme le système", @"Game": @"Jeu", @"Trainer": @"Entraîneur", @"God mode": @"Invincibilité", @"Auto-heal": @"Soins automatiques", @"Mods": @"Mods", @"Manage Mods": @"Manage Mods",
    @"Game language": @"Langue du jeu", @"Interface language": @"Langue de l’interface",
    @"Graphics": @"Graphismes", @"Resolution": @"Résolution",
    @"Anti-aliasing": @"Anticrénelage", @"Frame limit": @"Limite d’images/s",
    @"Off": @"Désactivé", @"Unlimited": @"Illimité", @"Play": @"Jouer"
  };
  NSDictionary* de = @{
    @"Same as the system": @"Wie das System", @"Game": @"Spiel", @"Trainer": @"Trainer", @"God mode": @"Unverwundbarkeit", @"Auto-heal": @"Automatische Heilung", @"Mods": @"Mods", @"Manage Mods": @"Manage Mods",
    @"Game language": @"Spielsprache", @"Interface language": @"Oberflächensprache",
    @"Graphics": @"Grafik", @"Resolution": @"Auflösung",
    @"Anti-aliasing": @"Kantenglättung", @"Frame limit": @"FPS-Limit",
    @"Off": @"Aus", @"Unlimited": @"Unbegrenzt", @"Play": @"Spielen"
  };
  NSDictionary* it = @{
    @"Same as the system": @"Come il sistema", @"Game": @"Gioco", @"Trainer": @"Trainer", @"God mode": @"Invincibilità", @"Auto-heal": @"Cura automatica", @"Mods": @"Mod", @"Manage Mods": @"Manage Mods",
    @"Game language": @"Lingua del gioco", @"Interface language": @"Lingua dell’interfaccia",
    @"Graphics": @"Grafica", @"Resolution": @"Risoluzione",
    @"Anti-aliasing": @"Antialiasing", @"Frame limit": @"Limite FPS",
    @"Off": @"Disattivato", @"Unlimited": @"Illimitato", @"Play": @"Gioca"
  };
  NSDictionary* es = @{
    @"Same as the system": @"Como el sistema", @"Game": @"Juego", @"Trainer": @"Entrenador", @"God mode": @"Invencibilidad", @"Auto-heal": @"Curación automática", @"Mods": @"Mods", @"Manage Mods": @"Manage Mods",
    @"Game language": @"Idioma del juego", @"Interface language": @"Idioma de la interfaz",
    @"Graphics": @"Gráficos", @"Resolution": @"Resolución",
    @"Anti-aliasing": @"Antialiasing", @"Frame limit": @"Límite de FPS",
    @"Off": @"Desactivado", @"Unlimited": @"Sin límite", @"Play": @"Jugar"
  };
  NSDictionary* ru = @{
    @"Settings": @"Настройки", @"Advanced": @"Дополнительно", @"Compile Shaders": @"Компиляция шейдеров",
    @"Gameplay & Extras": @"Игровой процесс", @"Compatibility & Fixes": @"Совместимость и исправления",
    @"Colour filter": @"Цветовой фильтр", @"Shadow resolution": @"Разрешение теней",
    @"Reflection resolution": @"Разрешение отражений", @"Extra field of view": @"Угол обзора",
    @"Same as the system": @"Как в системе", @"Game": @"Игра", @"Trainer": @"Трейнер", @"God mode": @"Бессмертие", @"Auto-heal": @"Авто-лечение", @"Mods": @"Моды", @"Manage Mods": @"Управление модами",
    @"Game language": @"Язык игры", @"Interface language": @"Язык интерфейса",
    @"Graphics": @"Графика", @"Resolution": @"Разрешение",
    @"Anti-aliasing": @"Сглаживание", @"Frame limit": @"Ограничение FPS",
    @"Off": @"Выкл.", @"Unlimited": @"Без ограничений", @"Play": @"Играть"
  };
  NSDictionary* tables = @{@"en":en, @"fr":fr, @"de":de, @"it":it, @"es":es, @"ru":ru};
  if(!key) return nil;
  NSString* code = InterfaceLanguageCode(defaults);
  return LibertyLabel(key,code) ?: tables[code][key] ?: en[key] ?: key;
}

bool g_play = false;

}  // namespace

#if !TARGET_OS_TV
@interface LpmShaderProgress : UIViewController
@property(strong) UILabel* status;
@property(strong) UIProgressView* progress;
@property(strong) UIButton* cancelButton;
@property(copy) void (^cancelHandler)(void);
@end
@implementation LpmShaderProgress
- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = UIColor.systemBackgroundColor;
  UILabel* title = [UILabel new]; title.text = UiText(@"Compile Shaders",NSUserDefaults.standardUserDefaults);
  title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle1];
  self.status = [UILabel new]; self.status.text = UiText(@"Reading shader cache…",NSUserDefaults.standardUserDefaults);
  self.status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
  self.status.numberOfLines = 0; self.status.textAlignment = NSTextAlignmentCenter;
  self.progress = [UIProgressView new]; self.progress.accessibilityLabel = UiText(@"Shader compilation progress",NSUserDefaults.standardUserDefaults);
  self.cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
  [self.cancelButton setTitle:UiText(@"Cancel",NSUserDefaults.standardUserDefaults) forState:UIControlStateNormal];
  [self.cancelButton addTarget:self action:@selector(cancel:) forControlEvents:UIControlEventTouchUpInside];
  UIStackView* stack = [[UIStackView alloc] initWithArrangedSubviews:@[title,self.status,self.progress,self.cancelButton]];
  stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 24; stack.alignment = UIStackViewAlignmentFill;
  title.textAlignment = NSTextAlignmentCenter; stack.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:stack];
  [NSLayoutConstraint activateConstraints:@[
    [stack.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
    [stack.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:32],
    [stack.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-32],
    [self.cancelButton.heightAnchor constraintGreaterThanOrEqualToConstant:44],
  ]];
}
- (void)cancel:(id)sender { if (self.cancelHandler) self.cancelHandler(); }
@end

@interface LpmAchievements : UIViewController <UITableViewDataSource, UITableViewDelegate>
@end

@interface LpmLauncher : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property(strong) UITableView* table;
@property(strong) LpmShaderPreparation* shaderPreparation;
@property(strong) LpmShaderProgress* shaderProgress;
@property(strong) UILabel* launcherTitle;
@property(strong) UIButton* playButton;
@property(strong) UIButton* settingsButton;
@property(nonatomic) BOOL showingSettings;
@property(nonatomic) BOOL advancedExpanded;
@end

@implementation LpmLauncher {
  NSUserDefaults* _d;
}

// (kShaders is not shown: FixShown.)
typedef NS_ENUM(NSInteger, LpmSection) { kGame, kGraphics, kAdvanced, kTrainerSection, kModsSection, kExtrasSection, kFixesSection, kSectionCount, kShaders };

- (instancetype)init {
  if ((self = [super init])) _d = NSUserDefaults.standardUserDefaults;
  return self;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  self.shaderPreparation = [LpmShaderPreparation new];
  __weak LpmLauncher* weak = self;
  self.shaderPreparation.changed = ^{ [weak updateShaderPreparation]; };
  [self.shaderPreparation refresh];
  self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  self.view.backgroundColor = UIColor.blackColor;

  // Optional cinematic background asset. The dark overlay keeps controls
  // legible; if the asset is not present the launcher remains fully usable.
  UIImage* background = [UIImage imageNamed:@"LauncherBackground"];
  UIImageView* backdrop = [[UIImageView alloc] initWithImage:background];
  backdrop.contentMode = UIViewContentModeScaleAspectFill;
  backdrop.clipsToBounds = YES;
  backdrop.translatesAutoresizingMaskIntoConstraints = NO;
  UIView* shade = [UIView new];
  shade.backgroundColor = [UIColor colorWithWhite:0 alpha:.48];
  shade.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:backdrop];
  [self.view addSubview:shade];
  [NSLayoutConstraint activateConstraints:@[
    [backdrop.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
    [backdrop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    [backdrop.topAnchor constraintEqualToAnchor:self.view.topAnchor],
    [backdrop.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    [shade.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
    [shade.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    [shade.topAnchor constraintEqualToAnchor:self.view.topAnchor],
    [shade.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
  ]];

  UILabel* title = [UILabel new];
  title.hidden = YES;
  self.launcherTitle = title;
  title.font = [UIFont systemFontOfSize:28 weight:UIFontWeightBold];
  title.textColor = [UIColor colorWithRed:.95 green:.78 blue:.46 alpha:1];
  title.translatesAutoresizingMaskIntoConstraints = NO;

  UIButton* play = [UIButton buttonWithType:UIButtonTypeSystem];
  UIButtonConfiguration* pc = [UIButtonConfiguration filledButtonConfiguration];
  pc.title = UiText(@"Play", _d);
  self.playButton = play;
  pc.baseBackgroundColor = [UIColor colorWithRed:.88 green:.65 blue:.27 alpha:1];
  pc.baseForegroundColor = UIColor.blackColor;
  pc.cornerStyle = UIButtonConfigurationCornerStyleLarge;
  pc.titleTextAttributesTransformer = ^NSDictionary*(NSDictionary* a) {
    NSMutableDictionary* m = a.mutableCopy;
    m[NSFontAttributeName] = [UIFont systemFontOfSize:24 weight:UIFontWeightSemibold];
    return m;
  };
  play.configuration = pc;
  play.translatesAutoresizingMaskIntoConstraints = NO;
  [play addTarget:self action:@selector(play:) forControlEvents:UIControlEventTouchUpInside];

  self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
  self.table.dataSource = self;
  self.table.delegate = self;
  self.table.backgroundColor = UIColor.clearColor;
  self.table.tintColor = [UIColor colorWithRed:.91 green:.72 blue:.39 alpha:1];
  self.table.separatorColor = [self.table.tintColor colorWithAlphaComponent:.18];
  self.table.rowHeight = UITableViewAutomaticDimension;
  self.table.estimatedRowHeight = 56;
  self.table.sectionHeaderTopPadding = 6;
  self.table.translatesAutoresizingMaskIntoConstraints = NO;
  self.table.hidden = YES;

  UIButton* settings = [UIButton buttonWithType:UIButtonTypeSystem];
  settings.translatesAutoresizingMaskIntoConstraints = NO;
  settings.tintColor = [UIColor colorWithRed:.91 green:.72 blue:.39 alpha:1];
  [settings setImage:[UIImage systemImageNamed:@"gearshape.fill"] forState:UIControlStateNormal];
  settings.accessibilityLabel = UiText(@"Settings", _d);
  [settings addTarget:self action:@selector(toggleSettings:) forControlEvents:UIControlEventTouchUpInside];
  self.settingsButton = settings;

  for (UIView* v in @[ title, self.table, play, settings ]) [self.view addSubview:v];
  UILayoutGuide* g = self.view.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [title.centerYAnchor constraintEqualToAnchor:settings.centerYAnchor],
    [title.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:32],
    [settings.topAnchor constraintEqualToAnchor:g.topAnchor constant:18],
    [settings.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-24],
    [settings.widthAnchor constraintEqualToConstant:52],
    [settings.heightAnchor constraintEqualToConstant:52],
    [play.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-28],
    [play.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-22],
    [play.widthAnchor constraintEqualToConstant:220],
    [play.heightAnchor constraintEqualToConstant:64],
    [self.table.topAnchor constraintEqualToAnchor:g.topAnchor constant:78],
    [self.table.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:12],
    [self.table.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-12],
    [self.table.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-8],
  ]];
}

- (void)toggleSettings:(id)sender {
  self.showingSettings = !self.showingSettings;
  self.table.hidden = !self.showingSettings;
  self.playButton.hidden = self.showingSettings;
  self.launcherTitle.hidden = !self.showingSettings;
  self.launcherTitle.text = UiText(@"Settings", _d);
  self.advancedExpanded = NO;
  [self.settingsButton setImage:[UIImage systemImageNamed:self.showingSettings ? @"xmark" : @"gearshape.fill"]
                       forState:UIControlStateNormal];
  if (self.showingSettings) {
    [self.table reloadData];
    [self.table setContentOffset:CGPointMake(0, -self.table.adjustedContentInset.top) animated:NO];
  }
}

- (void)play:(id)sender {
  if (self.shaderPreparation.running) return;
  [_d synchronize];
  g_play = true;
}

// ---- rows

- (NSInteger)numberOfSectionsInTableView:(UITableView*)t {
  // All supported iOS launcher sections; work-in-progress FusionFix
  // shader controls remain hidden until their runtime shader path is enabled.
  return self.advancedExpanded ? kSectionCount : kAdvanced + 1;
}

- (NSString*)tableView:(UITableView*)t titleForHeaderInSection:(NSInteger)s {
  if (s == kGame) return UiText(@"Game", _d);
  if (s == kGraphics) return UiText(@"Graphics", _d);
  if (s == kTrainerSection) return UiText(@"Trainer", _d);
  if (s == kModsSection) return UiText(@"Mods", _d);
  if (s == kExtrasSection) return UiText(@"Gameplay & Extras", _d);
  if (s == kFixesSection) return UiText(@"Compatibility & Fixes", _d);
  return nil;
}

- (void)tableView:(UITableView*)table willDisplayHeaderView:(UIView*)view forSection:(NSInteger)section {
  if (![view isKindOfClass:UITableViewHeaderFooterView.class]) return;
  UILabel* label = ((UITableViewHeaderFooterView*)view).textLabel;
  label.textColor = table.tintColor;
  label.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
}

- (void)tableView:(UITableView*)table willDisplayCell:(UITableViewCell*)cell forRowAtIndexPath:(NSIndexPath*)ip {
  cell.backgroundColor = ip.section == kAdvanced
      ? [UIColor colorWithRed:.19 green:.14 blue:.075 alpha:.97]
      : [UIColor colorWithRed:.065 green:.064 blue:.075 alpha:.95];
  cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
  if ([cell.accessoryView isKindOfClass:UISwitch.class])
    ((UISwitch*)cell.accessoryView).onTintColor = [UIColor colorWithRed:.79 green:.54 blue:.19 alpha:1];
}

- (NSString*)tableView:(UITableView*)t titleForFooterInSection:(NSInteger)s {
  return nil;
}

// Game: (title, key) rows; switches except for the language menu.
static NSArray* GameRows(NSUserDefaults* defaults) {
  return @[
    @[ UiText(@"Game language", defaults), kGameLanguageKey ],
    @[ UiText(@"Interface language", defaults), kInterfaceLanguageKey ]
  ];
}

// Graphics: segmented choices (title, key, items).
static NSArray* GraphicsRows(NSUserDefaults* defaults) {
  NSMutableArray* res = [NSMutableArray array];
  for (const Resolution& r : Resolutions()) [res addObject:r.title];
  return @[
    @[ UiText(@"Resolution", defaults), kIosResolutionKey, res ],
    @[ UiText(@"Anti-aliasing", defaults), kAntiAliasingKey,
       @[ UiText(@"Off", defaults), @"SMAA", @"MetalFX", @"TAA", @"SMAA + MetalFX" ] ],
    @[ UiText(@"Frame limit", defaults), kIosFrameLimitKey,
       UIScreen.mainScreen.maximumFramesPerSecond>=120
       ? @[ @"60", @"40", @"30", @"24", UiText(@"Unlimited", defaults), @"90", @"120" ]
       : @[ @"60", @"40", @"30", @"24", UiText(@"Unlimited", defaults) ] ],
    @[ @"Colour filter", kColourFilterKey, @[ @"Game default", @"Natural", @"Cool" ] ],
    @[ @"Shadow resolution", kShadowsKey, @[ @"Game", @"High" ] ],
    @[ @"Reflection resolution", kReflectionsKey, @[ @"Game", @"High" ] ],
    @[ @"Extra field of view", kFovKey, @[ @"Default", @"+5°", @"+10°", @"+15°", @"+20°" ] ],
    @[ @"Bloom", @"Bloom", @[] ],
    @[ @"Depth of field", @"DepthOfField", @[] ],
    @[ @"High detail reflections (GPU intensive)", @"HighDetailReflections", @[] ],
    @[ @"Stable night shadows", @"NightShadowStable", @[] ],
    @[ @"Metal HUD", kHudKey, @[] ],
  ];
}

- (NSInteger)tableView:(UITableView*)t numberOfRowsInSection:(NSInteger)s {
  if (s == kGame) return GameRows(_d).count + 1;
  if (s == kGraphics) return GraphicsRows(_d).count;
  if (s == kAdvanced) return 1;
  if (s == kTrainerSection) return 2;
  if (s == kModsSection) return 1;
  if (s == kExtrasSection) return ExtraCount() + 1;
  if (s == kFixesSection) return ShownFixCount();
  if (s == kShaders) return sizeof(kShaderChoices) / sizeof(kShaderChoices[0]);
  return 0;
}

// The anti-aliasing control's segment for the stored value (0 off, 1 SMAA,
// 3 TAA on the Mac's scale) and back.
static NSInteger AaSegment(NSInteger v) { return std::clamp<NSInteger>(v, 0, 4); }
static NSInteger AaValue(NSInteger seg) { return std::clamp<NSInteger>(seg, 0, 4); }

- (UITableViewCell*)tableView:(UITableView*)t cellForRowAtIndexPath:(NSIndexPath*)ip {
  if (ip.section == kGame && ip.row == NSInteger(GameRows(_d).count)) {
    UITableViewCell* cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text = UiText(@"Compile Shaders", _d);
    cell.detailTextLabel.text = UiText(self.shaderPreparation.note,_d);
    cell.detailTextLabel.numberOfLines = 0;
    cell.textLabel.textColor = self.shaderPreparation.canCompile ? UIColor.labelColor : UIColor.secondaryLabelColor;
    cell.selectionStyle = self.shaderPreparation.canCompile ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.accessibilityIdentifier = @"CompileShaders";
    cell.accessibilityTraits = UIAccessibilityTraitButton | (self.shaderPreparation.canCompile ? 0 : UIAccessibilityTraitNotEnabled);
    return cell;
  }
  UITableViewCell* cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
  cell.selectionStyle = UITableViewCellSelectionStyleNone;
  cell.backgroundColor = [UIColor colorWithWhite:0.055 alpha:.92];
  cell.textLabel.textColor = [UIColor colorWithWhite:.94 alpha:1];
  cell.textLabel.numberOfLines = 0;
  if (ip.section == kAdvanced) {
    cell.textLabel.text = UiText(@"Advanced", _d);
    cell.textLabel.textColor = t.tintColor;
    cell.imageView.image = [UIImage systemImageNamed:@"slider.horizontal.3"];
    cell.accessoryView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:
        self.advancedExpanded ? @"chevron.up" : @"chevron.down"]];
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.accessibilityTraits |= UIAccessibilityTraitButton;
    cell.accessibilityValue = self.advancedExpanded ? @"−" : @"+";
    return cell;
  }
  NSString* key;
  if (ip.section == kModsSection) { cell.textLabel.text = UiText(@"Manage Mods", _d); cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; cell.selectionStyle = UITableViewCellSelectionStyleDefault; return cell; }
  if (ip.section == kTrainerSection) {
    NSString* keys[] = { kTrainerGodModeKey, kTrainerAutoHealKey };
    NSString* titles[] = { @"God mode", @"Auto-heal" };
    key = keys[ip.row];
    cell.textLabel.text = UiText(titles[ip.row], _d);
    UISwitch* sw = [UISwitch new];
    sw.onTintColor = [UIColor colorWithRed:.82 green:.57 blue:.20 alpha:1];
    sw.on = [_d boolForKey:key];
    sw.accessibilityIdentifier = key;
    [sw addTarget:self action:@selector(switched:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
  }
  if (ip.section == kExtrasSection && ip.row == ExtraCount()) {
    cell.textLabel.text = UiText(@"Achievements", _d);
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
  }
  if (ip.section == kGame || ip.section == kExtrasSection || ip.section == kFixesSection) {
    if (ip.section == kGame) {
      NSArray* row = GameRows(_d)[ip.row];
      cell.textLabel.text = row[0];
      key = row[1];
      if ([key isEqualToString:kGameLanguageKey] || [key isEqualToString:kInterfaceLanguageKey]) {
        const BOOL isInterface = [key isEqualToString:kInterfaceLanguageKey];
        const NSInteger selected = isInterface ? InterfaceLanguageIndex(_d) : LauncherLanguageIndex(_d);
        NSArray<NSString*>* titles = InterfaceLanguageTitles(_d);
        UIButton* button = [UIButton buttonWithType:UIButtonTypeSystem];
        UIButtonConfiguration* configuration = [UIButtonConfiguration plainButtonConfiguration];
        configuration.title = titles[selected];
        configuration.image = [UIImage systemImageNamed:@"chevron.down"];
        configuration.imagePlacement = NSDirectionalRectEdgeTrailing;
        configuration.imagePadding = 6;
        button.configuration = configuration;
        button.accessibilityIdentifier = kGameLanguageKey;
        button.accessibilityLabel = cell.textLabel.text;
        button.accessibilityValue = titles[selected];
        NSMutableArray<UIAction*>* actions = [NSMutableArray array];
        __weak LpmLauncher* weakSelf = self;
        for (NSInteger i = 0; i < NSInteger(titles.count); ++i) {
          UIAction* action = [UIAction actionWithTitle:titles[i] image:nil identifier:nil handler:^(UIAction* action) {
            LpmLauncher* controller = weakSelf;
            if (!controller) return;
            [controller->_d setObject:LauncherLanguageCode(i) forKey:key];
            if (isInterface) {
              controller.launcherTitle.text = UiText(@"Settings", controller->_d);
              UIButtonConfiguration* updated = controller.playButton.configuration;
              updated.title = UiText(@"Play", controller->_d);
              controller.playButton.configuration = updated;
              [controller.table reloadData];
            } else {
              [controller.table reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
            }
          }];
          action.state = i == selected ? UIMenuElementStateOn : UIMenuElementStateOff;
          [actions addObject:action];
        }
        button.menu = [UIMenu menuWithTitle:cell.textLabel.text image:nil identifier:nil
                                  options:UIMenuOptionsSingleSelection children:actions];
        button.showsMenuAsPrimaryAction = YES;
        [button sizeToFit];
        cell.accessoryView = button;
        return cell;
      }
    } else {
      const Fix& f = ip.section == kExtrasSection ? ExtraAt(ip.row) : ShownFix(ip.row);
      // (On the iPad the saves go through iCloud Drive: save_cloud.mm.)
      cell.textLabel.text = LibertyLabel(f.key,InterfaceLanguageCode(_d)) ?:
          ([f.key isEqualToString:@"SaveSync"] ? @"Saves synced with your Mac through iCloud Drive" : f.title);
      key = f.key;
    }
    UISwitch* sw = [UISwitch new];
    sw.on = [_d boolForKey:key];
    sw.accessibilityIdentifier = key;
    [sw addTarget:self action:@selector(switched:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
  }
  NSArray* items;
  NSInteger value;
  if (ip.section == kGraphics) {
    NSArray* row = GraphicsRows(_d)[ip.row];
    cell.textLabel.text = UiText(row[0], _d);
    key = row[1];
    items = row[2];
    if(!items.count) {
      cell.textLabel.text=LibertyLabel(key,InterfaceLanguageCode(_d)) ?: cell.textLabel.text;
      UISwitch* sw=[UISwitch new];
      sw.on=[_d boolForKey:key];
      sw.accessibilityIdentifier=key;
      [sw addTarget:self action:@selector(switched:) forControlEvents:UIControlEventValueChanged];
      cell.accessoryView=sw;
      return cell;
    }
    value = [key isEqualToString:kAntiAliasingKey] ? AaSegment([_d integerForKey:key])
            : [key isEqualToString:kIosFrameLimitKey] ? FrameLimitSegment([_d integerForKey:key])
                                                      : [_d integerForKey:key];
  } else {
    const ShaderChoice& sc = kShaderChoices[ip.row];
    cell.textLabel.text = [sc.title stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@":"]];
    key = sc.key;
    items = sc.items;
    value = [_d integerForKey:key];
  }
  NSMutableArray* labels=[NSMutableArray array];
  for(NSString* item in items) [labels addObject:UiText(item,_d)];
  if([key isEqualToString:kIosFrameLimitKey] || [key isEqualToString:kIosResolutionKey] || [key isEqualToString:kAntiAliasingKey]) {
    UIButton* button=[UIButton buttonWithType:UIButtonTypeSystem];
    button.accessibilityIdentifier=key;
    button.tintColor=t.tintColor;
    [button setTitle:[labels[std::clamp<NSInteger>(value,0,NSInteger(labels.count)-1)] stringByAppendingString:@"  ▾"] forState:UIControlStateNormal];
    NSMutableArray* choices=[NSMutableArray array];
    __weak LpmLauncher* owner=self;
    for(NSInteger j=0;j<(NSInteger)labels.count;++j) {
      UIAction* a=[UIAction actionWithTitle:labels[j] image:nil identifier:nil handler:^(UIAction* action) {
        LpmLauncher* launcher=owner;
        if(!launcher) return;
        NSInteger saved=[key isEqualToString:kIosFrameLimitKey] ? FrameLimitStoredValue(j) : j;
        [launcher->_d setInteger:saved forKey:key];
        [launcher.table reloadData];
      }];
      a.state=j==value ? UIMenuElementStateOn : UIMenuElementStateOff;
      [choices addObject:a];
    }
    button.menu=[UIMenu menuWithTitle:cell.textLabel.text children:choices];
    button.showsMenuAsPrimaryAction=YES;
    [button sizeToFit];
    cell.accessoryView=button;
    return cell;
  }
  UISegmentedControl* seg = [[UISegmentedControl alloc] initWithItems:labels];
  seg.selectedSegmentTintColor = [UIColor colorWithRed:.82 green:.57 blue:.20 alpha:1];
  seg.backgroundColor = [UIColor colorWithWhite:.16 alpha:1];
  seg.tintColor = [UIColor colorWithRed:.95 green:.78 blue:.46 alpha:1];
  seg.selectedSegmentIndex = std::clamp<NSInteger>(value, 0, NSInteger(items.count) - 1);
  seg.accessibilityIdentifier = key;
  // Sharpening follows TAA only here (no MetalFX on the iPad): greyed with
  // the others.

  [seg addTarget:self action:@selector(segmented:) forControlEvents:UIControlEventValueChanged];
  [seg sizeToFit];
  cell.accessoryView = seg;
  return cell;
}

- (void)switched:(UISwitch*)sw {
  [_d setBool:sw.on forKey:sw.accessibilityIdentifier];
  for(UITableViewCell* cell in self.table.visibleCells) {
    UISwitch* other=(UISwitch*)cell.accessoryView;
    if([other isKindOfClass:UISwitch.class] && other!=sw && [other.accessibilityIdentifier isEqualToString:sw.accessibilityIdentifier])
      other.on=sw.on;
  }
}

- (void)segmented:(UISegmentedControl*)seg {
  NSString* key = seg.accessibilityIdentifier;
  if ([key isEqualToString:kAntiAliasingKey]) {
    [_d setInteger:AaValue(seg.selectedSegmentIndex) forKey:key];
    [self.table reloadSections:[NSIndexSet indexSetWithIndex:kGraphics] withRowAnimation:UITableViewRowAnimationNone];
  } else if ([key isEqualToString:kIosFrameLimitKey])
    [_d setInteger:FrameLimitStoredValue(seg.selectedSegmentIndex) forKey:key];
  else
    [_d setInteger:seg.selectedSegmentIndex forKey:key];
}

- (void)updateShaderPreparation {
  NSIndexPath* ip = [NSIndexPath indexPathForRow:GameRows(_d).count inSection:kGame];
  if (self.table && (!self.shaderProgress || !self.shaderPreparation.running) &&
      ip.row < [self.table numberOfRowsInSection:kGame])
    [self.table reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
  if (!self.shaderProgress) return;
  if (!self.shaderPreparation.running) {
    [self dismissViewControllerAnimated:YES completion:nil]; self.shaderProgress = nil;
    return;
  }
  const auto status = self.shaderPreparation.status;
  using Phase = recomp::gfx::PrewarmStatus::Phase;
  NSString* detail = status.phase == Phase::Shaders
      ? [NSString stringWithFormat:@"%@  %zu / %zu",UiText(@"Shaders",_d),status.functions_done,status.functions_total]
      : status.phase == Phase::Saving ? UiText(@"Saving compiled pipelines…",NSUserDefaults.standardUserDefaults) : UiText(@"Compiling remaining pipelines…",NSUserDefaults.standardUserDefaults);
  self.shaderProgress.status.text = self.shaderPreparation.cancelling ? UiText(self.shaderPreparation.note,_d)
      : [NSString stringWithFormat:@"%@  %zu / %zu\n%@",UiText(@"Pipelines",_d),status.pipelines_ready,status.pipelines_total,detail];
  self.shaderProgress.progress.progress = status.pipelines_total ? float(status.pipelines_ready) / status.pipelines_total : 0;
  self.shaderProgress.cancelButton.enabled = !self.shaderPreparation.cancelling;
}
- (void)tableView:(UITableView*)table didSelectRowAtIndexPath:(NSIndexPath*)ip {
  [table deselectRowAtIndexPath:ip animated:YES];
  if (ip.section == kAdvanced) {
    self.advancedExpanded = !self.advancedExpanded;
    [table reloadData];
    if (self.advancedExpanded)
      [table scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionTop animated:YES];
    return;
  }
  if (ip.section == kModsSection) { PresentIosModsManager(self); return; }
  if (ip.section == kExtrasSection && ip.row == ExtraCount()) {
    LpmAchievements* list = [LpmAchievements new];
    list.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:list animated:YES completion:nil];
    return;
  }
  if (ip.section != kGame || ip.row != NSInteger(GameRows(_d).count) || !self.shaderPreparation.canCompile) return;
  self.shaderProgress = [LpmShaderProgress new];
  self.shaderProgress.modalPresentationStyle = UIModalPresentationFullScreen;
  self.shaderProgress.modalInPresentation = YES;
  __weak LpmLauncher* weak = self;
  self.shaderProgress.cancelHandler = ^{ [weak.shaderPreparation cancel]; };
  [self presentViewController:self.shaderProgress animated:YES completion:^{ [weak.shaderPreparation start]; }];
}

@end

@implementation LpmAchievements {
  NSMutableArray<NSDictionary*>* _groups;
  UILabel* _summary;
  UITableView* _table;
  UISegmentedControl* _filter;
  UIButton* _style;
  UIButton* _place;
  NSUserDefaults* _d;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  _d = NSUserDefaults.standardUserDefaults;
  self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  self.view.backgroundColor = UIColor.blackColor;
  _summary = [UILabel new];
  _summary.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
  _summary.textColor = UIColor.whiteColor;
  _summary.numberOfLines = 0;
  _summary.translatesAutoresizingMaskIntoConstraints = NO;
  _style = [UIButton buttonWithType:UIButtonTypeSystem];
  _style.translatesAutoresizingMaskIntoConstraints = NO;
  [_style addTarget:self action:@selector(cycleStyle:) forControlEvents:UIControlEventTouchUpInside];
  _place = [UIButton buttonWithType:UIButtonTypeSystem];
  _place.translatesAutoresizingMaskIntoConstraints = NO;
  [_place addTarget:self action:@selector(cyclePlace:) forControlEvents:UIControlEventTouchUpInside];
  _filter = [[UISegmentedControl alloc] initWithItems:@[ UiText(@"All",NSUserDefaults.standardUserDefaults), UiText(@"Unlocked",NSUserDefaults.standardUserDefaults), UiText(@"Locked",NSUserDefaults.standardUserDefaults) ]];
  _filter.selectedSegmentIndex = 0;
  _filter.translatesAutoresizingMaskIntoConstraints = NO;
  [_filter addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
  _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
  _table.dataSource = self;
  _table.delegate = self;
  _table.backgroundColor = UIColor.blackColor;
  _table.translatesAutoresizingMaskIntoConstraints = NO;
  UIButton* close = [UIButton buttonWithType:UIButtonTypeSystem];
  [close setTitle:UiText(@"Done",NSUserDefaults.standardUserDefaults) forState:UIControlStateNormal];
  close.translatesAutoresizingMaskIntoConstraints = NO;
  [close addTarget:self action:@selector(close:) forControlEvents:UIControlEventTouchUpInside];
  UIButton* reset = [UIButton buttonWithType:UIButtonTypeSystem];
  [reset setTitle:UiText(@"Reset",NSUserDefaults.standardUserDefaults) forState:UIControlStateNormal];
  reset.translatesAutoresizingMaskIntoConstraints = NO;
  [reset addTarget:self action:@selector(reset:) forControlEvents:UIControlEventTouchUpInside];
  for (UIView* v in @[ close, _style, _place, _filter, _summary, _table, reset ]) [self.view addSubview:v];
  UILayoutGuide* g = self.view.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [close.topAnchor constraintEqualToAnchor:g.topAnchor constant:8],
    [close.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-20],
    [_style.topAnchor constraintEqualToAnchor:close.bottomAnchor constant:4],
    [_style.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24],
    [_place.topAnchor constraintEqualToAnchor:_style.bottomAnchor constant:4],
    [_place.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24],
    [_filter.topAnchor constraintEqualToAnchor:_place.bottomAnchor constant:8],
    [_filter.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24],
    [_filter.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-24],
    [_summary.topAnchor constraintEqualToAnchor:_filter.bottomAnchor constant:8],
    [_summary.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24],
    [_summary.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-24],
    [_table.topAnchor constraintEqualToAnchor:_summary.bottomAnchor constant:8],
    [_table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
    [_table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    [_table.bottomAnchor constraintEqualToAnchor:reset.topAnchor constant:-8],
    [reset.centerXAnchor constraintEqualToAnchor:g.centerXAnchor],
    [reset.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-12],
  ]];
  [self showStyle];
  [self showPlace];
  [self reload];
}

- (void)showStyle {
  const NSInteger i = AchievementStyleIndex([_d stringForKey:kAchievementStyleKey]);
  [_style setTitle:[NSString stringWithFormat:@"%@ · %@", UiText(@"Style",_d),UiText(AchievementStyleTitles()[i],_d)] forState:UIControlStateNormal];
}

- (void)cycleStyle:(id)sender {
  NSInteger i = AchievementStyleIndex([_d stringForKey:kAchievementStyleKey]);
  i = (i + 1) % NSInteger(AchievementStyleKeys().count);
  [_d setObject:AchievementStyleKeys()[i] forKey:kAchievementStyleKey];
  [self showStyle];
}

- (void)showPlace {
  const NSInteger i = AchievementPositionIndex([_d stringForKey:kAchievementPositionKey]);
  [_place setTitle:[NSString stringWithFormat:@"%@ · %@", UiText(@"Position",_d),UiText(AchievementPositionTitles()[i],_d)]
          forState:UIControlStateNormal];
}

- (void)cyclePlace:(id)sender {
  NSInteger i = AchievementPositionIndex([_d stringForKey:kAchievementPositionKey]);
  i = (i + 1) % NSInteger(AchievementPositionKeys().count);
  [_d setObject:AchievementPositionKeys()[i] forKey:kAchievementPositionKey];
  [self showPlace];
}

- (void)reload {
  const auto store = gtaiv::achievements::Store::Load(gtaiv::achievements::DefaultPath());
  const auto all = gtaiv::achievements::Rows(store);
  const NSInteger filter = _filter.selectedSegmentIndex;
  NSMutableString* summary = [NSMutableString string];
  _groups = [NSMutableArray new];
  const gtaiv::achievements::Game order[] = {gtaiv::achievements::Game::iv, gtaiv::achievements::Game::tlad,
                                             gtaiv::achievements::Game::tbogt, gtaiv::achievements::Game::unknown};
  for (auto game : order) {
    int total = 0, open = 0, points = 0, earned = 0;
    NSMutableArray* items = [NSMutableArray new];
    for (const auto& row : all) {
      if (row.game != game) continue;
      total++;
      if (row.points > 0) points += row.points;
      if (row.unlocked) {
        open++;
        if (row.points > 0) earned += row.points;
      }
      if (filter == 1 && !row.unlocked) continue;
      if (filter == 2 && row.unlocked) continue;
      NSString* when = @"";
      if (row.unlocked && row.unlocked_at > 0)
        when = [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:row.unlocked_at]
                                               dateStyle:NSDateFormatterMediumStyle
                                               timeStyle:NSDateFormatterShortStyle];
      NSString* side = row.points < 0 ? (row.unlocked ? UiText(@"Unlocked",NSUserDefaults.standardUserDefaults) : UiText(@"Locked",NSUserDefaults.standardUserDefaults))
                                      : [NSString stringWithFormat:@"%d G", row.points];
      if (row.unlocked && when.length) side = [side stringByAppendingFormat:@"\n%@", when];
      else if (!row.unlocked) side = [side stringByAppendingString:@"\nLocked"];
      [items addObject:@{@"name" : @(row.name.c_str()), @"detail" : @(row.description.c_str()), @"side" : side,
                         @"on" : @(row.unlocked)}];
    }
    if (total == 0) continue;
    NSString* title = game == gtaiv::achievements::Game::iv ? @"GTA IV"
                      : game == gtaiv::achievements::Game::tlad ? @"The Lost and Damned"
                      : game == gtaiv::achievements::Game::tbogt ? @"The Ballad of Gay Tony"
                                                                : UiText(@"Other",NSUserDefaults.standardUserDefaults);
    [summary appendFormat:@"%@: %d/%d, %d/%d G\n", title, open, total, earned, points];
    if (items.count == 0) continue;
    [_groups addObject:@{
      @"title" : [NSString stringWithFormat:@"%@  %d/%d, %d/%d G", title, open, total, earned, points],
      @"rows" : items,
    }];
  }
  _summary.text = summary.length ? summary : UiText(@"No achievements in the table.",NSUserDefaults.standardUserDefaults);
  [_table reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView*)t {
  return _groups.count;
}

- (NSString*)tableView:(UITableView*)t titleForHeaderInSection:(NSInteger)s {
  return _groups[s][@"title"];
}

- (NSInteger)tableView:(UITableView*)t numberOfRowsInSection:(NSInteger)s {
  return [_groups[s][@"rows"] count];
}

- (UITableViewCell*)tableView:(UITableView*)t cellForRowAtIndexPath:(NSIndexPath*)ip {
  UITableViewCell* cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
  NSDictionary* row = _groups[ip.section][@"rows"][ip.row];
  cell.backgroundColor = [UIColor colorWithWhite:0.11 alpha:1];
  cell.textLabel.text = row[@"name"];
  cell.textLabel.numberOfLines = 0;
  cell.detailTextLabel.text = row[@"detail"];
  cell.detailTextLabel.numberOfLines = 0;
  cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
  UILabel* side = [UILabel new];
  side.text = row[@"side"];
  side.numberOfLines = 0;
  side.textAlignment = NSTextAlignmentRight;
  side.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
  side.textColor = [row[@"on"] boolValue] ? [UIColor colorWithRed:0.93 green:0.84 blue:0.55 alpha:1] : UIColor.secondaryLabelColor;
  [side sizeToFit];
  cell.accessoryView = side;
  cell.selectionStyle = UITableViewCellSelectionStyleNone;
  return cell;
}

- (void)close:(id)sender {
  [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)reset:(id)sender {
  UIAlertController* alert = [UIAlertController alertControllerWithTitle:UiText(@"Reset local achievements?",NSUserDefaults.standardUserDefaults)
      message:UiText(@"This clears the list stored on this device. Save files are not changed. Achievements already earned in a save are not added back here until the game awards them again.",NSUserDefaults.standardUserDefaults)
      preferredStyle:UIAlertControllerStyleAlert];
  [alert addAction:[UIAlertAction actionWithTitle:UiText(@"Cancel",NSUserDefaults.standardUserDefaults) style:UIAlertActionStyleCancel handler:nil]];
  [alert addAction:[UIAlertAction actionWithTitle:UiText(@"Reset",NSUserDefaults.standardUserDefaults) style:UIAlertActionStyleDestructive handler:^(UIAlertAction*) {
    auto store = gtaiv::achievements::Store::Load(gtaiv::achievements::DefaultPath());
    store.Clear();
    if (!store.Save()) std::fprintf(stderr, "achievement: could not reset %s\n", store.path.c_str());
    [self reload];
  }]];
  [self presentViewController:alert animated:YES completion:nil];
}

@end

#endif  // !TARGET_OS_TV

// main.cpp: whether this is an iPhone, and then its resolutions as a
// display mode list ("WxH,WxH,...").
bool IosPhoneDisplay(std::string* modes) {
  if (!IsPhone()) return false;
  modes->clear();
  for (const Resolution& r : Resolutions()) {
    if (!modes->empty()) *modes += ',';
    *modes += std::to_string(r.w) + 'x' + std::to_string(r.h);
  }
  return true;
}

// main.cpp (iPad, iPhone, Apple TV): the launcher until Play, then the
// options into the environment; the game's resolution goes on its command
// line (launcher_args: after the defaults and the player's commandline.txt,
// so the resolution chosen here wins; game_args.h).
void RunIosLauncher(std::vector<std::string>* launcher_args) {
  @autoreleasepool {
    NSUserDefaults* d = NSUserDefaults.standardUserDefaults;
    RegisterDefaults(d);
#if TARGET_OS_TV
    // Apple TV: no settings screen yet; its own defaults (1920x1080, SMAA,
    // the episodes on: TvDefaults).
    [d registerDefaults:TvDefaults()];
    ApplyOptions(d);
    setenv("GTAIV_VSYNC", "1", 1);
    *launcher_args = {"-width", "1920", "-height", "1080"};
#else
    // The defaults here: the second resolution (the iPad's 1792x1344, two
    // thirds of an iPhone's screen) at 60, SMAA (TAA costs the GPU
    // time a 60 fps frame lacks here), the rest as on the Mac.
    [d registerDefaults:@{kIosResolutionKey : @1, kIosFrameLimitKey : @0}];
    if (![d objectForKey:@"IosDefaultsV1"]) {
      [d setInteger:1 forKey:kAntiAliasingKey];
      [d setBool:NO forKey:kHudKey];
      [d setBool:YES forKey:@"IosDefaultsV1"];
    }
    // The graphics menu's settings apply from the start (the game itself
    // works them out only when that menu opens: until then everything ran
    // at its lowest, and the player's choices seemed lost on every start).
    if (![d objectForKey:@"IosDefaultsV2"]) {
      [d setBool:YES forKey:@"FixDrawDistance"];
      [d setBool:YES forKey:@"IosDefaultsV2"];
    }
    // Disable soft-focus effects on existing installs once; players can
    // still turn either effect back on from the fixes list.
    if (![d objectForKey:@"IosDefaultsV3"]) {
      [d setBool:NO forKey:@"Bloom"];
      [d setBool:NO forKey:@"DepthOfField"];
      [d setBool:YES forKey:@"IosDefaultsV3"];
    }
    ApplyLauncherHud(d);

    // The app's window scene (SDL's UIKit startup may connect it a moment
    // after calling main); a window outside a scene is never shown.
    // GTAIV_SKIP_LAUNCHER=1 (test runs started over the cable): straight
    // to the game with the saved options.
    const char* skip = std::getenv("GTAIV_SKIP_LAUNCHER");
    if (skip && *skip == '1') g_play = true;
    UIWindowScene* scene = nil;
    for (int i = 0; i < 200 && !scene && !g_play; i++) {
      for (UIScene* s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class]) scene = (UIWindowScene*)s;
      if (!scene)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    UIWindow* window = scene ? [[UIWindow alloc] initWithWindowScene:scene]
                             : [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    window.rootViewController = [LpmLauncher new];
    window.windowLevel = UIWindowLevelNormal + 1;
    [window makeKeyAndVisible];
    while (!g_play) {
      @autoreleasepool {
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
      }
    }
    setenv("RECOMP_METAL_HUD", [d boolForKey:kHudKey] ? "1" : "0", 1);
    if([d boolForKey:kHudKey]) setenv("GTAIV_PERF", "1", 1);
    window.hidden = YES;
    window.rootViewController = nil;

    ApplyOptions(d);
    setenv("GTAIV_TRAINER_GODMODE", [d boolForKey:kTrainerGodModeKey] ? "1" : "0", 1);
    setenv("GTAIV_TRAINER_AUTO_HEAL", [d boolForKey:kTrainerAutoHealKey] ? "1" : "0", 1);
    ApplyLauncherLanguage(d);
    ApplyLauncherHud(d);
    // The Mac's vsync choice does not apply: here the flag only makes a
    // frame wait for the display's next refresh (there is no tearing to
    // turn on), also with the frame limit off.
    setenv("GTAIV_VSYNC", "1", 1);
    // Nor does its keeping running behind other windows (not shown here;
    // iOS suspends an app that is not in front), even if saved on before.
    setenv("GTAIV_RUN_IN_BACKGROUND", "0", 1);
    const int limit = FrameLimit([d integerForKey:kIosFrameLimitKey]);
    if (limit) setenv("GTAIV_FPS_LIMIT", std::to_string(limit).c_str(), 1);
    const auto& resolutions = Resolutions();
    const Resolution& r = resolutions[std::clamp<NSInteger>([d integerForKey:kIosResolutionKey], 0, NSInteger(resolutions.size()) - 1)];
    *launcher_args = {"-width", std::to_string(r.w), "-height", std::to_string(r.h)};
#endif
  }
}
