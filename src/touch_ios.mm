// Touch controls on the iPad: an overlay on the game's view that drives a
// virtual gamepad, which the game reads like any other (xinput.cpp). One
// layout on foot, one in a vehicle, one in the menus (bench.cpp says which).
// The left half of the screen is a stick that appears under the finger, the
// right half moves the camera, the rest are buttons. A real controller hides
// it all and takes the virtual one's place; GTAIV_TOUCH=0 turns it off.

#import <UIKit/UIKit.h>

#include <SDL3/SDL.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <unordered_map>
#include <utility>
#include <vector>

namespace {

enum Context { kOnFoot, kInVehicle, kMenu };
std::atomic<int> g_context{kMenu};

// What a button presses: an SDL gamepad button, or a trigger.
constexpr int kLeftTrigger = -1, kRightTrigger = -2;

// x and y on the layouts' 2732 x 2048 screen, y up from the bottom edge; r on
// its 2x scale.
struct Def {
  const char* label;
  float x, y, r;
  int press;
  bool main;
};
constexpr int A = SDL_GAMEPAD_BUTTON_SOUTH, B = SDL_GAMEPAD_BUTTON_EAST, X = SDL_GAMEPAD_BUTTON_WEST,
              Y = SDL_GAMEPAD_BUTTON_NORTH, LS = SDL_GAMEPAD_BUTTON_LEFT_STICK,
              RS = SDL_GAMEPAD_BUTTON_RIGHT_STICK, LB = SDL_GAMEPAD_BUTTON_LEFT_SHOULDER,
              RB = SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER, UP = SDL_GAMEPAD_BUTTON_DPAD_UP,
              RIGHT = SDL_GAMEPAD_BUTTON_DPAD_RIGHT, LEFT = SDL_GAMEPAD_BUTTON_DPAD_LEFT, DOWN = SDL_GAMEPAD_BUTTON_DPAD_DOWN, START = SDL_GAMEPAD_BUTTON_START,
              BACK = SDL_GAMEPAD_BUTTON_BACK;
const std::vector<Def> kLayouts[3] = {
    {{"Fire", 2430, 520, 135, kRightTrigger, true},
     {"Aim", 2150, 330, 115, kLeftTrigger, true},
     {"Run", 2470, 240, 115, A, false},
     {"Jump", 2130, 640, 95, X, false},
     {"Enter", 2360, 800, 95, Y, false},
     {"Cover", 2600, 790, 85, RB, false},
     {"Reload", 1890, 470, 85, B, false},
     {"Crouch", 1880, 240, 75, LS, false},
     {"Weapon", 1640, 150, 70, RIGHT, false},
     {"Phone", 2600, 1720, 70, UP, false},
     {"Menu", 2600, 1920, 60, START, false},
     {"Map", 130, 1920, 60, START, false},
     {"SELECT", 130, 1720, 58, BACK, false},
     {"D-Up", 390, 650, 66, UP, false}, {"D-Down", 390, 390, 66, DOWN, false},
     {"D-Left", 260, 520, 66, LEFT, false}, {"D-Right", 520, 520, 66, RIGHT, false},
     {"L1", 360, 1850, 58, LB, false}, {"L2", 600, 1850, 58, kLeftTrigger, false},
     {"L3", 840, 1850, 58, LS, false}, {"R1", 1840, 1850, 58, RB, false},
     {"R2", 2080, 1850, 58, kRightTrigger, false}, {"R3", 2320, 1850, 58, RS, false}},
    {{"Gas", 2430, 400, 150, kRightTrigger, true},
     {"Brake", 2110, 280, 130, kLeftTrigger, true},
     {"Hand\nbrake", 2110, 610, 105, RB, false},
     {"Exit", 2470, 760, 95, Y, false},
     {"A", 2600, 1040, 58, A, false},
     {"B", 2360, 1040, 58, B, false},
     {"X", 2120, 1040, 58, X, false},
     {"Horn", 1830, 400, 80, LS, false},
     {"Radio", 1620, 160, 75, RIGHT, false},
     {"Look\nback", 1830, 160, 75, RS, false},
     {"Camera", 2600, 1500, 70, BACK, false},
     {"SELECT", 130, 1720, 58, BACK, false},
     {"Phone", 2600, 1720, 70, UP, false},
     {"Menu", 2600, 1920, 60, START, false},
     {"Map", 130, 1920, 60, START, false},
     {"D-Up", 390, 650, 66, UP, false}, {"D-Down", 390, 390, 66, DOWN, false},
     {"D-Left", 260, 520, 66, LEFT, false}, {"D-Right", 520, 520, 66, RIGHT, false},
     {"L1", 360, 1850, 58, LB, false}, {"L2", 600, 1850, 58, kLeftTrigger, false},
     {"L3", 840, 1850, 58, LS, false}, {"R1", 1840, 1850, 58, RB, false},
     {"R2", 2080, 1850, 58, kRightTrigger, false}, {"R3", 2320, 1850, 58, RS, false}},
    {{"Accept", 2430, 400, 135, A, true},
     {"Back", 2110, 280, 115, B, false},
     {"X", 1830, 800, 58, X, false},
     {"Y", 2110, 800, 58, Y, false},
     {"SELECT", 130, 1720, 58, BACK, false},
     {"Prev", 1830, 160, 75, LB, false},
     {"Next", 2110, 560, 75, RB, false},
     {"Menu", 2600, 1920, 60, START, false},
     {"D-Up", 390, 650, 66, UP, false}, {"D-Down", 390, 390, 66, DOWN, false},
     {"D-Left", 260, 520, 66, LEFT, false}, {"D-Right", 520, 520, 66, RIGHT, false},
     {"L1", 360, 1850, 58, LB, false}, {"L2", 600, 1850, 58, kLeftTrigger, false},
     {"L3", 840, 1850, 58, LS, false}, {"R1", 1840, 1850, 58, RB, false},
     {"R2", 2080, 1850, 58, kRightTrigger, false}, {"R3", 2320, 1850, 58, RS, false}},
};

constexpr CGFloat kDefaultStickRadius = 42;
constexpr CGFloat kLookFullSpeed = 840;  // points a second for the right stick at full

Sint16 Axis(CGFloat v) { return Sint16(std::clamp(v, -1.0, 1.0) * 32767); }

SDL_Joystick* g_pad = nullptr;

void AttachPad() {
  if (g_pad) return;
  SDL_VirtualJoystickDesc d;
  SDL_INIT_INTERFACE(&d);
  d.type = SDL_JOYSTICK_TYPE_GAMEPAD;
  d.naxes = SDL_GAMEPAD_AXIS_COUNT;
  d.nbuttons = SDL_GAMEPAD_BUTTON_COUNT;
  d.name = "Touch Controls";
  const SDL_JoystickID id = SDL_AttachVirtualJoystick(&d);
  g_pad = id ? SDL_OpenJoystick(id) : nullptr;
  if (!g_pad) SDL_Log("touch controls: %s", SDL_GetError());
}

void DetachPad() {
  if (!g_pad) return;
  const SDL_JoystickID id = SDL_GetJoystickID(g_pad);
  SDL_CloseJoystick(g_pad);
  SDL_DetachVirtualJoystick(id);
  g_pad = nullptr;
}

bool RealPad() {
  int n = 0;
  SDL_JoystickID* ids = SDL_GetGamepads(&n);
  bool real = false;
  for (int i = 0; ids && i < n; i++) real = real || !SDL_IsJoystickVirtual(ids[i]);
  SDL_free(ids);
  return real;
}

}  // namespace

@interface GtaivTouchView : UIView
- (void)suspendForRealController;
@end

@implementation GtaivTouchView {
  struct Track {
    int button = -1;  // index in the layout; else the stick (left) or the camera (right)
    bool left = false;
    bool right = false;
    CGPoint start{}, at{}, last{};
    CGPoint buttonOffset{};
  };
  std::unordered_map<void*, Track> _tracks;
  NSMutableArray<UIView*>* _buttons;
  std::vector<Def> _defs;
  NSMutableArray<NSString*>* _restoredLabels;
  int _layout;
  UIView* _ring;
  UIView* _knob;
  UIView* _lookRing;
  UIView* _lookKnob;
  CGSize _laidOutFor;
  CGFloat _lookX, _lookY;
  CFTimeInterval _lastTick;
  BOOL _editing;
  CGFloat _stickRadius;
  CGFloat _lookSensitivity;
  UIButton* _sensDown;
  UIButton* _sensUp;
  UILabel* _sensLabel;
  NSInteger _selectedButton;
  UIButton* _editToggle;
  UIButton* _smaller;
  UIButton* _larger;
  UIButton* _addButton; UIButton* _deleteButton; UIButton* _opacityDown; UIButton* _opacityUp; UIButton* _resetLayout;
  NSUInteger _catalogIndex;
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.backgroundColor = UIColor.clearColor;
    self.multipleTouchEnabled = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _buttons = [NSMutableArray array];
    _layout = -1;
    _ring = [self circle:NO];
    _knob = [self circle:NO];
    _stickRadius = [[NSUserDefaults standardUserDefaults] doubleForKey:@"GtaivTouchStickRadius"];
    if (_stickRadius < 24 || _stickRadius > 140) _stickRadius = kDefaultStickRadius;
    _lookSensitivity = [[NSUserDefaults standardUserDefaults] doubleForKey:@"GtaivTouchLookSensitivity"];
    if (_lookSensitivity < 1 || _lookSensitivity > 30) _lookSensitivity = 1;
    _ring.hidden = _knob.hidden = YES;
    [self addSubview:_ring];
    [self addSubview:_knob];
    _lookRing = [self circle:NO];
    _lookKnob = [self circle:NO];
    _lookRing.alpha = 0.28;
    _lookKnob.alpha = 0.62;
    _lookRing.hidden = _lookKnob.hidden = YES;
    [self addSubview:_lookRing];
    [self addSubview:_lookKnob];
    _selectedButton = -1;
    _editToggle = [UIButton buttonWithType:UIButtonTypeSystem];
    [_editToggle setTitle:@"Edit controls" forState:UIControlStateNormal];
    _editToggle.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
    [_editToggle setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _editToggle.layer.cornerRadius = 9;
    _editToggle.frame = CGRectMake(12, 12, 116, 38);
    [_editToggle addTarget:self action:@selector(toggleEditing) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_editToggle];
    _smaller = [UIButton buttonWithType:UIButtonTypeSystem];
    [_smaller setTitle:@"−" forState:UIControlStateNormal];
    _smaller.titleLabel.font = [UIFont boldSystemFontOfSize:24];
    _larger = [UIButton buttonWithType:UIButtonTypeSystem];
    [_larger setTitle:@"+" forState:UIControlStateNormal];
    _larger.titleLabel.font = [UIFont boldSystemFontOfSize:24];
    for (UIButton* b in @[_smaller, _larger]) {
      b.backgroundColor = [UIColor colorWithWhite:0 alpha:0.7];
      [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
      b.layer.cornerRadius = 9;
      b.hidden = YES;
      [self addSubview:b];
    }
    _smaller.frame = CGRectMake(136, 12, 42, 38);
    _larger.frame = CGRectMake(184, 12, 42, 38);
    [_smaller addTarget:self action:@selector(resizeSelected:) forControlEvents:UIControlEventTouchUpInside];
    [_larger addTarget:self action:@selector(resizeSelected:) forControlEvents:UIControlEventTouchUpInside];
    NSArray<NSString*>* titles = @[@"Add", @"Delete", @"Opacity −", @"Opacity +", @"Presets"];
    NSMutableArray<UIButton*>* tools = [NSMutableArray array];
    for (NSString* title in titles) { UIButton* b=[UIButton buttonWithType:UIButtonTypeSystem]; [b setTitle:title forState:UIControlStateNormal]; b.titleLabel.font=[UIFont boldSystemFontOfSize:11]; b.backgroundColor=[UIColor colorWithWhite:0 alpha:0.72]; [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; b.layer.cornerRadius=7; b.hidden=YES; [self addSubview:b]; [tools addObject:b]; }
    _addButton=tools[0]; _deleteButton=tools[1]; _opacityDown=tools[2]; _opacityUp=tools[3]; _resetLayout=tools[4];
    [_addButton addTarget:self action:@selector(addControl) forControlEvents:UIControlEventTouchUpInside];
    [_deleteButton addTarget:self action:@selector(deleteSelectedControl) forControlEvents:UIControlEventTouchUpInside];
    [_opacityDown addTarget:self action:@selector(changeSelectedOpacity:) forControlEvents:UIControlEventTouchUpInside];
    [_opacityUp addTarget:self action:@selector(changeSelectedOpacity:) forControlEvents:UIControlEventTouchUpInside];
    [_resetLayout addTarget:self action:@selector(showPresetMenu) forControlEvents:UIControlEventTouchUpInside];

    _sensDown = [UIButton buttonWithType:UIButtonTypeSystem];
    _sensUp = [UIButton buttonWithType:UIButtonTypeSystem];
    _sensLabel = [UILabel new];
    [_sensDown setTitle:@"−" forState:UIControlStateNormal];
    [_sensUp setTitle:@"+" forState:UIControlStateNormal];
    for (UIButton* b in @[_sensDown, _sensUp]) {
      b.backgroundColor = [UIColor colorWithWhite:0 alpha:0.7];
      [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
      b.titleLabel.font = [UIFont boldSystemFontOfSize:24];
      b.layer.cornerRadius = 9;
      [self addSubview:b];
    }
    _sensLabel.textColor = UIColor.whiteColor;
    _sensLabel.backgroundColor = [UIColor colorWithWhite:0 alpha:0.7];
    _sensLabel.textAlignment = NSTextAlignmentCenter;
    _sensLabel.font = [UIFont boldSystemFontOfSize:13];
    _sensLabel.layer.cornerRadius = 8;
    _sensLabel.clipsToBounds = YES;
    [self addSubview:_sensLabel];
    [_sensDown addTarget:self action:@selector(changeLookSensitivity:) forControlEvents:UIControlEventTouchUpInside];
    [_sensUp addTarget:self action:@selector(changeLookSensitivity:) forControlEvents:UIControlEventTouchUpInside];
    [self updateSensitivityLabel];
  }
  return self;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGFloat right = CGRectGetWidth(self.bounds) - 12;
  _sensUp.frame = CGRectMake(right - 42, 12, 42, 38);
  CGFloat tw=std::max<CGFloat>(48,(CGRectGetWidth(self.bounds)-48)/5); NSArray<UIButton*>* tools=@[_addButton,_deleteButton,_opacityDown,_opacityUp,_resetLayout];
  for(NSUInteger i=0;i<tools.count;i++) tools[i].frame=CGRectMake(12+i*(tw+6),56,tw,32);
  _sensLabel.frame = CGRectMake(right - 42 - 6 - 54, 12, 54, 38);
  _sensDown.frame = CGRectMake(right - 42 - 6 - 54 - 6 - 42, 12, 42, 38);
}

- (void)updateSensitivityLabel {
  _sensLabel.text = [NSString stringWithFormat:@"%.0fx", _lookSensitivity];
}

- (void)changeLookSensitivity:(UIButton*)sender {
  _lookSensitivity = std::clamp<CGFloat>(_lookSensitivity + (sender == _sensUp ? 1 : -1), 1, 30);
  [[NSUserDefaults standardUserDefaults] setDouble:_lookSensitivity forKey:@"GtaivTouchLookSensitivity"];
  [self updateSensitivityLabel];
}

- (void)toggleEditing {
  _editing = !_editing;
  // Do not leave a virtual stick, trigger, or camera axis held when switching
  // between gameplay and layout editing.
  [self releaseAll];
  _tracks.clear();
  _ring.hidden = _knob.hidden = YES;
  _lookRing.hidden = _lookKnob.hidden = YES;
  _lookX = _lookY = 0;
  [_editToggle setTitle:(_editing ? @"Done" : @"Edit controls") forState:UIControlStateNormal];
  _smaller.hidden = _larger.hidden = !_editing;
  for(UIButton* b in @[_addButton,_deleteButton,_opacityDown,_opacityUp,_resetLayout]) b.hidden=!_editing;
  for (UIView* v in _buttons) v.layer.borderColor = (_editing ? UIColor.systemYellowColor : UIColor.whiteColor).CGColor;
}

- (NSString*)layoutDataKey { return [NSString stringWithFormat:@"GtaivTouchLayoutData.%d",_layout]; }
- (void)saveCurrentLayout {
  if(_layout<0 || _layout>2 || self.bounds.size.width<=0) return; NSMutableArray* a=[NSMutableArray array];
  for(NSUInteger i=0;i<_buttons.count && i<_defs.size();i++){ UIView* v=_buttons[i]; const Def& d=_defs[i]; [a addObject:@{@"label":@(d.label),@"press":@(d.press),@"main":@(d.main),@"x":@(v.center.x/self.bounds.size.width),@"y":@(v.center.y/self.bounds.size.height),@"r":@(v.bounds.size.width/self.bounds.size.width),@"alpha":@(v.alpha)}]; }
  [[NSUserDefaults standardUserDefaults] setObject:a forKey:[self layoutDataKey]];
}
- (NSString*)preferenceKey:(NSInteger)index {
  return [NSString stringWithFormat:@"GtaivTouchLayout.%d.%ld", _layout, (long)index];
}

- (void)saveButton:(NSInteger)index {
  if (index < 0 || index >= (NSInteger)_buttons.count || self.bounds.size.width <= 0) return;
  UIView* v = _buttons[index];
  NSDictionary* value = @{@"x": @(v.center.x / self.bounds.size.width),
                          @"y": @(v.center.y / self.bounds.size.height),
                          @"r": @(v.bounds.size.width / self.bounds.size.width)};
  [[NSUserDefaults standardUserDefaults] setObject:value forKey:[self preferenceKey:index]];
  [self saveCurrentLayout];
}

- (void)resizeSelected:(UIButton*)sender {
  CGFloat delta = (sender == _larger ? 8 : -8);
  if (_selectedButton == -2) {
    _stickRadius = std::clamp(_stickRadius + delta, 24.0, 140.0);
    [[NSUserDefaults standardUserDefaults] setDouble:_stickRadius forKey:@"GtaivTouchStickRadius"];
    const CGFloat knobSide = _stickRadius * 0.7;
    _ring.bounds = CGRectMake(0, 0, _stickRadius * 2, _stickRadius * 2);
    _ring.layer.cornerRadius = _stickRadius;
    _knob.bounds = CGRectMake(0, 0, knobSide, knobSide);
    _knob.layer.cornerRadius = knobSide / 2;
    return;
  }
  if (_selectedButton < 0 || _selectedButton >= (NSInteger)_buttons.count) return;
  UIView* v = _buttons[_selectedButton];
  CGFloat side = std::clamp(v.bounds.size.width + delta, 34.0, 180.0);
  v.bounds = CGRectMake(0, 0, side, side);
  v.layer.cornerRadius = side / 2;
  for (UIView* sub in v.subviews) sub.frame = v.bounds;
  [self saveButton:_selectedButton];
}

- (void)addControl {
  if (!_editing || _layout < 0) return;
  static const Def catalog[] = {
    {"A",0,0,58,A,false}, {"B",0,0,58,B,false}, {"X",0,0,58,X,false}, {"Y",0,0,58,Y,false},
    {"L1",0,0,58,LB,false}, {"L2",0,0,58,kLeftTrigger,false}, {"L3",0,0,58,LS,false},
    {"R1",0,0,58,RB,false}, {"R2",0,0,58,kRightTrigger,false}, {"R3",0,0,58,RS,false},
    {"D-Up",0,0,58,UP,false}, {"D-Down",0,0,58,DOWN,false},
    {"D-Left",0,0,58,LEFT,false}, {"D-Right",0,0,58,RIGHT,false},
    {"START",0,0,58,START,false}, {"SELECT",0,0,58,BACK,false}
  };
  UIAlertController* picker = [UIAlertController alertControllerWithTitle:@"Add control"
      message:@"Choose the exact gamepad button to add." preferredStyle:UIAlertControllerStyleActionSheet];
  for (NSUInteger i = 0; i < sizeof(catalog)/sizeof(catalog[0]); ++i) {
    NSString* title = [NSString stringWithUTF8String:catalog[i].label];
    [picker addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
      handler:^(UIAlertAction* action) { [self addControlFromCatalog:(NSInteger)i]; }]];
  }
  [picker addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
  UIViewController* presenter = self.window.rootViewController;
  while (presenter.presentedViewController) presenter = presenter.presentedViewController;
  if (presenter) {
    UIPopoverPresentationController* pop = picker.popoverPresentationController;
    pop.sourceView = _addButton;
    pop.sourceRect = _addButton.bounds;
    [presenter presentViewController:picker animated:YES completion:nil];
  }
}

- (void)addControlFromCatalog:(NSInteger)index {
  if (!_editing || _layout < 0) return;
  static const Def catalog[] = {
    {"A",0,0,58,A,false}, {"B",0,0,58,B,false}, {"X",0,0,58,X,false}, {"Y",0,0,58,Y,false},
    {"L1",0,0,58,LB,false}, {"L2",0,0,58,kLeftTrigger,false}, {"L3",0,0,58,LS,false},
    {"R1",0,0,58,RB,false}, {"R2",0,0,58,kRightTrigger,false}, {"R3",0,0,58,RS,false},
    {"D-Up",0,0,58,UP,false}, {"D-Down",0,0,58,DOWN,false},
    {"D-Left",0,0,58,LEFT,false}, {"D-Right",0,0,58,RIGHT,false},
    {"START",0,0,58,START,false}, {"SELECT",0,0,58,BACK,false}
  };
  if (index < 0 || index >= (NSInteger)(sizeof(catalog)/sizeof(catalog[0]))) return;
  const Def& d = catalog[index];
  _defs.push_back(d);
  UIView* v = [self circle:NO];
  v.bounds = CGRectMake(0,0,58,58);
  v.center = CGPointMake(self.bounds.size.width*.5,self.bounds.size.height*.5);
  v.layer.cornerRadius = 29;
  UILabel* l = [[UILabel alloc] initWithFrame:v.bounds];
  l.text = @(d.label);
  l.textAlignment = NSTextAlignmentCenter;
  l.textColor = UIColor.whiteColor;
  l.font = [UIFont boldSystemFontOfSize:14];
  [v addSubview:l];
  [self insertSubview:v belowSubview:_ring];
  [_buttons addObject:v];
  _selectedButton = (NSInteger)_buttons.count - 1;
  [self saveCurrentLayout];
}
- (void)deleteSelectedControl { if(!_editing||_selectedButton<0||_selectedButton>=(NSInteger)_buttons.count)return; [_buttons[_selectedButton] removeFromSuperview]; [_buttons removeObjectAtIndex:_selectedButton]; _defs.erase(_defs.begin()+_selectedButton); _selectedButton=-1; [self saveCurrentLayout]; }
- (void)changeSelectedOpacity:(UIButton*)sender { if(!_editing||_selectedButton<0||_selectedButton>=(NSInteger)_buttons.count)return; UIView* v=_buttons[_selectedButton]; v.alpha=std::clamp<CGFloat>(v.alpha+(sender==_opacityUp?0.1:-0.1),0.08,1.0); [self saveCurrentLayout]; }
- (NSString*)presetDataKey { return [NSString stringWithFormat:@"GtaivTouchPresets.%d", _layout]; }

- (void)showPresetMenu {
  if (!_editing || _layout < 0) return;
  UIAlertController* menu = [UIAlertController alertControllerWithTitle:@"Layout presets"
      message:@"Save this layout, load a saved preset, or restore the original controls."
      preferredStyle:UIAlertControllerStyleActionSheet];
  [menu addAction:[UIAlertAction actionWithTitle:@"Save current layout as preset"
      style:UIAlertActionStyleDefault handler:^(UIAlertAction* action) {
        UIAlertController* prompt = [UIAlertController alertControllerWithTitle:@"Save preset"
            message:@"Enter a name for this layout." preferredStyle:UIAlertControllerStyleAlert];
        [prompt addTextFieldWithConfigurationHandler:^(UITextField* field) {
          field.placeholder = @"Preset name";
          field.text = [NSString stringWithFormat:@"Preset %lu",
              (unsigned long)[[[NSUserDefaults standardUserDefaults] arrayForKey:[self presetDataKey]] count] + 1];
        }];
        [prompt addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [prompt addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault
            handler:^(UIAlertAction* saveAction) {
              NSString* name = [prompt.textFields.firstObject.text stringByTrimmingCharactersInSet:
                  [NSCharacterSet whitespaceAndNewlineCharacterSet]];
              if (name.length == 0) name = @"Untitled";
              [self saveCurrentLayout];
              NSMutableArray* presets = [[[NSUserDefaults standardUserDefaults] arrayForKey:[self presetDataKey]] mutableCopy];
              if (!presets) presets = [NSMutableArray array];
              [presets addObject:@{@"name":name, @"controls":[[[NSUserDefaults standardUserDefaults] arrayForKey:[self layoutDataKey]] copy] ?: @[]}];
              [[NSUserDefaults standardUserDefaults] setObject:presets forKey:[self presetDataKey]];
            }]];
        UIViewController* presenter = self.window.rootViewController;
        while (presenter.presentedViewController) presenter = presenter.presentedViewController;
        [presenter presentViewController:prompt animated:YES completion:nil];
      }]];
  [menu addAction:[UIAlertAction actionWithTitle:@"Load saved preset"
      style:UIAlertActionStyleDefault handler:^(UIAlertAction* action) {
        NSArray* presets = [[NSUserDefaults standardUserDefaults] arrayForKey:[self presetDataKey]];
        if (presets.count == 0) {
          UIAlertController* empty = [UIAlertController alertControllerWithTitle:@"No saved presets"
              message:@"Save the current layout first." preferredStyle:UIAlertControllerStyleAlert];
          [empty addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
          UIViewController* presenter = self.window.rootViewController;
          while (presenter.presentedViewController) presenter = presenter.presentedViewController;
          [presenter presentViewController:empty animated:YES completion:nil];
          return;
        }
        UIAlertController* choices = [UIAlertController alertControllerWithTitle:@"Load preset"
            message:@"Choose a saved layout." preferredStyle:UIAlertControllerStyleActionSheet];
        for (NSDictionary* preset in presets) {
          NSString* name = [preset[@"name"] isKindOfClass:NSString.class] ? preset[@"name"] : @"Preset";
          NSArray* controls = [preset[@"controls"] isKindOfClass:NSArray.class] ? preset[@"controls"] : @[];
          [choices addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault
              handler:^(UIAlertAction* chooseAction) {
                [[NSUserDefaults standardUserDefaults] setObject:controls forKey:[self layoutDataKey]];
                [self showLayout:_layout];
              }]];
        }
        [choices addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        choices.popoverPresentationController.sourceView = _resetLayout;
        choices.popoverPresentationController.sourceRect = _resetLayout.bounds;
        UIViewController* presenter = self.window.rootViewController;
        while (presenter.presentedViewController) presenter = presenter.presentedViewController;
        [presenter presentViewController:choices animated:YES completion:nil];
      }]];
  [menu addAction:[UIAlertAction actionWithTitle:@"Restore original layout"
      style:UIAlertActionStyleDestructive handler:^(UIAlertAction* action) { [self resetCurrentLayout]; }]];
  [menu addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
  menu.popoverPresentationController.sourceView = _resetLayout;
  menu.popoverPresentationController.sourceRect = _resetLayout.bounds;
  UIViewController* presenter = self.window.rootViewController;
  while (presenter.presentedViewController) presenter = presenter.presentedViewController;
  [presenter presentViewController:menu animated:YES completion:nil];
}

- (void)resetCurrentLayout { if(!_editing||_layout<0)return; [[NSUserDefaults standardUserDefaults] removeObjectForKey:[self layoutDataKey]]; for(NSUInteger i=0;i<kLayouts[_layout].size();i++) [[NSUserDefaults standardUserDefaults] removeObjectForKey:[self preferenceKey:i]]; [self showLayout:_layout]; }- (void)resetCurrentLayout { if(!_editing||_layout<0)return; [[NSUserDefaults standardUserDefaults] removeObjectForKey:[self layoutDataKey]]; for(NSUInteger i=0;i<kLayouts[_layout].size();i++) [[NSUserDefaults standardUserDefaults] removeObjectForKey:[self preferenceKey:i]]; [self showLayout:_layout]; }

- (UIView*)circle:(BOOL)main {
  UIView* v = [UIView new];
  v.userInteractionEnabled = NO;
  v.backgroundColor = (main ? UIColor.systemOrangeColor : UIColor.blackColor);
  v.layer.borderColor = UIColor.whiteColor.CGColor;
  v.layer.borderWidth = 2;
  v.alpha = 0.4;
  return v;
}

- (CGPoint)place:(const Def&)d {
  const CGSize s = self.bounds.size;
  return CGPointMake(d.x / 2732 * s.width, (1 - d.y / 2048) * s.height);
}

- (CGFloat)radius:(const Def&)d {
  const CGSize s = self.bounds.size;
  return d.r / 2 * std::min(s.width / 1366, s.height / 1024);
}

- (void)releaseAll {
  if (!g_pad) return;
  for (int i = 0; i < SDL_GAMEPAD_BUTTON_COUNT; i++) SDL_SetJoystickVirtualButton(g_pad, i, false);
  for (int i = 0; i < SDL_GAMEPAD_AXIS_COUNT; i++) SDL_SetJoystickVirtualAxis(g_pad, i, 0);
}

- (void)suspendForRealController {
  [self releaseAll];
  _tracks.clear();
  _ring.hidden = _knob.hidden = YES;
  _lookRing.hidden = _lookKnob.hidden = YES;
  _lookX = _lookY = 0;
}

- (void)showLayout:(int)layout {
  [self releaseAll];
  _tracks.clear();
  _ring.hidden = _knob.hidden = YES;
  _lookRing.hidden = _lookKnob.hidden = YES;
  for (UIView* v in _buttons) [v removeFromSuperview];
  [_buttons removeAllObjects];
  _layout = layout;
  _selectedButton = -1;
  _laidOutFor = self.bounds.size;
  _defs=kLayouts[layout]; NSArray* savedLayout=[[NSUserDefaults standardUserDefaults] arrayForKey:[self layoutDataKey]];
  if(savedLayout){ _restoredLabels=[NSMutableArray array]; std::vector<Def> restored; for(NSDictionary* item in savedLayout){ NSString* label=item[@"label"]; if(![label isKindOfClass:NSString.class]) continue; [_restoredLabels addObject:label]; NSString* kept=_restoredLabels.lastObject; restored.push_back({kept.UTF8String,0,0,0,[item[@"press"] intValue],[item[@"main"] boolValue]}); } _defs=std::move(restored); }
  for(NSUInteger defIndex=0;defIndex<_defs.size();defIndex++){ const Def& d=_defs[defIndex];
    UIView* v = [self circle:d.main];
    const CGFloat r = [self radius:d];
    const CGPoint c = [self place:d];
    v.frame = CGRectMake(c.x - r, c.y - r, 2 * r, 2 * r);
    NSDictionary* saved=savedLayout.count>defIndex?savedLayout[defIndex]:nil; if(!saved) saved=[[NSUserDefaults standardUserDefaults] dictionaryForKey:[self preferenceKey:_buttons.count]];
    if (saved) {
      CGFloat sx = [saved[@"x"] doubleValue] * self.bounds.size.width;
      CGFloat sy = [saved[@"y"] doubleValue] * self.bounds.size.height;
      CGFloat sr = [saved[@"r"] doubleValue] * self.bounds.size.width;
      if (sr >= 28 && sr <= 220) v.frame = CGRectMake(0, 0, sr, sr), v.center = CGPointMake(sx, sy);
    }
    v.layer.cornerRadius=v.bounds.size.width/2; if(saved[@"alpha"]) v.alpha=std::clamp<CGFloat>([saved[@"alpha"] doubleValue],0.08,1.0);
    UILabel* l = [[UILabel alloc] initWithFrame:v.bounds];
    l.text = @(d.label);
    l.numberOfLines = 2;
    l.textAlignment = NSTextAlignmentCenter;
    l.textColor = UIColor.whiteColor;
    l.font = [UIFont systemFontOfSize:r > 50 ? 22 : 16 weight:UIFontWeightSemibold];
    l.adjustsFontSizeToFitWidth = YES;
    [v addSubview:l];
    [self insertSubview:v belowSubview:_ring];
    [_buttons addObject:v];
  }
}

- (void)set:(int)press down:(bool)down {
  if (!g_pad) return;
  if (press == kLeftTrigger) SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, down ? 32767 : 0);
  else if (press == kRightTrigger) SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, down ? 32767 : 0);
  else SDL_SetJoystickVirtualButton(g_pad, press, down);
}

- (void)press:(int)button down:(bool)down {
  const std::vector<Def>& layout = _defs;
  // (Two buttons can press the same thing: held while either is.)
  bool held = down;
  for (const auto& [t, track] : _tracks)
    if (track.button >= 0 && layout[track.button].press == layout[button].press) held = true;
  [self set:layout[button].press down:held];
  if (down) _buttons[button].alpha = 0.75;
  else {
    NSArray* saved = [[NSUserDefaults standardUserDefaults] arrayForKey:[self layoutDataKey]];
    CGFloat baseAlpha = (button < (int)saved.count && saved[button][@"alpha"]) ? [saved[button][@"alpha"] doubleValue] : 0.4;
    _buttons[button].alpha = std::clamp<CGFloat>(baseAlpha, 0.08, 1.0);
  }
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_layout < 0) return;
  const std::vector<Def>& layout = _defs;
  for (UITouch* touch in touches) {
    const CGPoint p = [touch locationInView:self];
    Track t;
    t.start = t.at = t.last = p;
    if (_editing) {
      CGFloat best = CGFLOAT_MAX;
      for (NSUInteger i = 0; i < _buttons.count; i++) {
        UIView* v = _buttons[i];
        CGFloat d = hypot(p.x - v.center.x, p.y - v.center.y);
        if (d < v.bounds.size.width * 0.65 && d < best) { best = d; t.button = (int)i; }
      }
      if (t.button >= 0) {
        _selectedButton = t.button;
        t.buttonOffset = CGPointMake(_buttons[t.button].center.x - p.x,
                                     _buttons[t.button].center.y - p.y);
      } else if (p.x < self.bounds.size.width / 2) {
        t.button = -2;  // select the left stick for size adjustment
        _selectedButton = -2;
        const CGPoint center = CGPointMake(self.bounds.size.width * 0.25, self.bounds.size.height * 0.70);
        _ring.bounds = CGRectMake(0, 0, _stickRadius * 2, _stickRadius * 2);
        _ring.center = center;
        _ring.layer.cornerRadius = _stickRadius;
        const CGFloat knobSide = _stickRadius * 0.7;
        _knob.bounds = CGRectMake(0, 0, knobSide, knobSide);
        _knob.center = center;
        _knob.layer.cornerRadius = knobSide / 2;
        _ring.hidden = _knob.hidden = NO;
      }
      _tracks[(__bridge void*)touch] = t;
      continue;
    }
    // Hit-test the actual rendered button frames, not the default layout
    // coordinates. This keeps moved and resized controls interactive after
    // the user's layout has been restored from preferences.
    CGFloat bestDistance = CGFLOAT_MAX;
    for (NSUInteger i = 0; i < _buttons.count; i++) {
      UIView* v = _buttons[i];
      CGFloat distance = std::hypot(p.x - v.center.x, p.y - v.center.y);
      if (distance <= v.bounds.size.width * 0.55 && distance < bestDistance) {
        bestDistance = distance;
        t.button = (int)i;
      }
    }
    t.left = t.button < 0 && p.x < self.bounds.size.width / 2;
    t.right = t.button < 0 && !t.left;
    _tracks[(__bridge void*)touch] = t;
    if (t.button >= 0) {
      [self press:t.button down:true];
    } else if (t.left) {
      _ring.frame = CGRectMake(p.x - _stickRadius, p.y - _stickRadius, 2 * _stickRadius, 2 * _stickRadius);
      _ring.layer.cornerRadius = _stickRadius;
      const CGFloat knobSide = _stickRadius * 0.7;
      _knob.bounds = CGRectMake(0, 0, knobSide, knobSide);
      _knob.layer.cornerRadius = knobSide / 2;
      _knob.center = p;
      _ring.hidden = _knob.hidden = NO;
    } else if (t.right) {
      _lookRing.bounds = CGRectMake(0, 0, _stickRadius * 2, _stickRadius * 2);
      _lookRing.center = p;
      _lookRing.layer.cornerRadius = _stickRadius;
      const CGFloat knobSide = _stickRadius * 0.7;
      _lookKnob.bounds = CGRectMake(0, 0, knobSide, knobSide);
      _lookKnob.center = p;
      _lookKnob.layer.cornerRadius = knobSide / 2;
      _lookRing.hidden = _lookKnob.hidden = NO;
    }
  }
}

- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  for (UITouch* touch in touches) {
    auto it = _tracks.find((__bridge void*)touch);
    if (it == _tracks.end()) continue;
    Track& t = it->second;
    t.at = [touch locationInView:self];
    if (_editing) {
      if (t.button >= 0) {
        UIView* v = _buttons[t.button];
        const CGFloat halfW = v.bounds.size.width / 2;
        const CGFloat halfH = v.bounds.size.height / 2;
        v.center = CGPointMake(
            std::clamp(t.at.x + t.buttonOffset.x, halfW, std::max(halfW, self.bounds.size.width - halfW)),
            std::clamp(t.at.y + t.buttonOffset.y, halfH, std::max(halfH, self.bounds.size.height - halfH)));
        [self saveButton:t.button];
      }
      continue;  // never forward edit-mode touches to the game controls
    }
    if (t.right) {
      CGFloat dx = t.at.x - t.start.x, dy = t.at.y - t.start.y;
      const CGFloat len = std::hypot(dx, dy);
      if (len > _stickRadius) { dx *= _stickRadius / len; dy *= _stickRadius / len; }
      _lookKnob.center = CGPointMake(t.start.x + dx, t.start.y + dy);
    }
    if (t.left && g_pad) {
      CGFloat dx = t.at.x - t.start.x, dy = t.at.y - t.start.y;
      const CGFloat len = std::hypot(dx, dy);
      if (len > _stickRadius) {
        dx *= _stickRadius / len;
        dy *= _stickRadius / len;
      }
      _knob.center = CGPointMake(t.start.x + dx, t.start.y + dy);
      SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_LEFTX, Axis(dx / _stickRadius));
      SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_LEFTY, Axis(dy / _stickRadius));
    }
  }
}

- (void)end:(NSSet<UITouch*>*)touches {
  for (UITouch* touch in touches) {
    auto it = _tracks.find((__bridge void*)touch);
    if (it == _tracks.end()) continue;
    const Track t = it->second;
    _tracks.erase(it);
    if (_editing) {
      if (t.button >= 0) {
        [self saveButton:t.button];
      }
      continue;  // an empty edit-mode touch must not move the camera or press a control
    } else if (t.button >= 0) {
      [self press:t.button down:false];
    } else if (t.left) {
      _ring.hidden = _knob.hidden = YES;
      if (g_pad) {
        SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_LEFTX, 0);
        SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_LEFTY, 0);
      }
    } else if (t.right) {
      bool anotherRightTouch = false;
      for (const auto& entry : _tracks) anotherRightTouch = anotherRightTouch || entry.second.right;
      if (!anotherRightTouch) _lookRing.hidden = _lookKnob.hidden = YES;
    }
  }
}

- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self end:touches]; }
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self end:touches]; }

// Each frame: the right layout for the moment, and the camera from how fast the
// finger went since the last one, eased so that a stopped finger stops it. Both
// by the time since the last tick, so the camera feels the same at any frame rate.
- (void)tick {
  const int want = g_context.load();
  if (want != _layout || !CGSizeEqualToSize(_laidOutFor, self.bounds.size)) [self showLayout:want];
  if (_editing) {
    // Editing touches are positional only; never let the camera consume them.
    _lookX = _lookY = 0;
    if (g_pad) {
      SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_RIGHTX, 0);
      SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_RIGHTY, 0);
    }
    return;
  }
  const CFTimeInterval now = CACurrentMediaTime();
  const CGFloat dt = _lastTick > 0 ? std::max<CGFloat>(now - _lastTick, 1.0 / 240) : 1.0 / 60;
  _lastTick = now;
  CGFloat dx = 0, dy = 0;
  for (auto& [key, t] : _tracks) {
    if (t.button >= 0 || t.left || !t.right) continue;
    dx += t.at.x - t.last.x;
    dy += t.at.y - t.last.y;
    t.last = t.at;
  }
  const CGFloat ease = 1 - std::pow(0.5, dt * 60);  // a half each 60th of a second
  const CGFloat sensitivity = _lookSensitivity;  // 1x–30x multiplies the actual camera input
  _lookX += ((dx * sensitivity) / (kLookFullSpeed * dt) - _lookX) * ease;
  _lookY += ((dy * sensitivity) / (kLookFullSpeed * dt) - _lookY) * ease;
  if (g_pad) {
    SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_RIGHTX, Axis(_lookX));
    SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_RIGHTY, Axis(_lookY));
  }
}

@end

@interface GtaivTouchDriver : NSObject
@property(strong) GtaivTouchView* view;
- (void)frame:(CADisplayLink*)link;
@end

@implementation GtaivTouchDriver

- (void)frame:(CADisplayLink*)link {
  if (!(SDL_WasInit(SDL_INIT_VIDEO) & SDL_INIT_VIDEO)) return;
  if (!(SDL_WasInit(SDL_INIT_GAMEPAD) & SDL_INIT_GAMEPAD)) return;  // (the game's first look at pads)
  const bool real = RealPad();
  if (real) {
    if (self.view) [self.view suspendForRealController];
    DetachPad();
  } else {
    AttachPad();
  }
  if (!self.view) {
    UIWindow* window = nil;
    for (UIScene* scene in UIApplication.sharedApplication.connectedScenes)
      if ([scene isKindOfClass:UIWindowScene.class])
        for (UIWindow* w in ((UIWindowScene*)scene).windows)
          if (w.isKeyWindow && w.rootViewController.view) window = w;
    if (!window) return;
    UIView* top = window.rootViewController.view;
    self.view = [[GtaivTouchView alloc] initWithFrame:top.bounds];
    [top addSubview:self.view];
  }
  self.view.hidden = real;
  if (!real) [self.view tick];
}

@end

// main.cpp: once the launcher is gone.
void GtaivTouchStart() {
  if (const char* e = std::getenv("GTAIV_TOUCH"); e && *e == '0') return;
  static GtaivTouchDriver* driver = [GtaivTouchDriver new];
  CADisplayLink* link = [CADisplayLink displayLinkWithTarget:driver selector:@selector(frame:)];
  link.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
  [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSDefaultRunLoopMode];
}

// bench.cpp, from the game's main loop.
void GtaivTouchContext(bool in_game, bool in_vehicle, bool menu) {
  g_context.store(!in_game || menu ? kMenu : in_vehicle ? kInVehicle : kOnFoot);
}
