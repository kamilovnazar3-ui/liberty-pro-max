// Touch controls on the iPad: an overlay on the game's view that drives a
// virtual gamepad, which the game reads like any other (xinput.cpp). One
// layout on foot, one in a vehicle, one in the menus (bench.cpp says which).
// Floating analog sticks, a four-way D-pad and context-sensitive buttons
// drive an SDL virtual gamepad. The on-screen editor saves each layout's
// button positions, sizes and opacity in device preferences. A real controller
// hides the overlay; GTAIV_TOUCH=0 turns touch controls off.

#import <UIKit/UIKit.h>

#include <SDL3/SDL.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <unordered_map>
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
              DOWN = SDL_GAMEPAD_BUTTON_DPAD_DOWN, LEFT = SDL_GAMEPAD_BUTTON_DPAD_LEFT,
              RIGHT = SDL_GAMEPAD_BUTTON_DPAD_RIGHT, START = SDL_GAMEPAD_BUTTON_START,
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
     {"D-pad ↑", 250, 1500, 58, UP, false},
     {"D-pad ↓", 250, 1740, 58, DOWN, false},
     {"D-pad ←", 130, 1620, 58, LEFT, false},
     {"D-pad →", 370, 1620, 58, RIGHT, false},
     {"Phone", 2600, 1720, 70, UP, false},
     {"Menu", 2600, 1920, 60, START, false},
     {"Map", 130, 1920, 60, START, false}},
    {{"Gas", 2430, 400, 150, kRightTrigger, true},
     {"Brake", 2110, 280, 130, kLeftTrigger, true},
     {"Hand\nbrake", 2110, 610, 105, RB, false},
     {"Exit", 2470, 760, 95, Y, false},
     {"Horn", 1830, 400, 80, LS, false},
     {"Radio", 1620, 160, 75, RIGHT, false},
     {"D-pad ↑", 250, 1900, 58, UP, false},
     {"D-pad ↓", 250, 1740, 58, DOWN, false},
     {"D-pad ←", 130, 1620, 58, LEFT, false},
     {"D-pad →", 370, 1620, 58, RIGHT, false},
     {"Look\nback", 1830, 160, 75, RS, false},
     {"Camera", 2600, 1500, 70, BACK, false},
     {"Phone", 2600, 1720, 70, UP, false},
     {"Menu", 2600, 1920, 60, START, false},
     {"Map", 130, 1920, 60, START, false}},
    {{"Accept", 2430, 400, 135, A, true},
     {"Back", 2110, 280, 115, B, false},
     {"Prev", 1830, 160, 75, LB, false},
     {"D-pad ↑", 250, 1900, 58, UP, false},
     {"D-pad ↓", 250, 1740, 58, DOWN, false},
     {"D-pad ←", 130, 1620, 58, LEFT, false},
     {"D-pad →", 370, 1620, 58, RIGHT, false},
     {"Next", 2110, 560, 75, RB, false},
     {"Menu", 2600, 1920, 60, START, false}},
};

constexpr CGFloat kStickRadius = 125;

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
@end

@implementation GtaivTouchView {
  struct Track {
    int button = -1;  // index in the active touch layout; otherwise a virtual stick
    bool left = false;
    bool right = false;
    CGPoint start{}, at{}, last{};
  };
  std::unordered_map<void*, Track> _tracks;
  NSMutableArray<UIView*>* _buttons;
  int _layout;
  UIView* _ring;
  UIView* _knob;
  UIView* _rightRing;
  UIView* _rightKnob;
  CGSize _laidOutFor;
  UIButton* _editToggle; UIView* _editPanel; UISlider* _sizeSlider; UISlider* _alphaSlider;
  NSInteger _selectedButton; BOOL _editing; NSMutableArray<NSMutableDictionary*>* _customButtons;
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
    _ring.hidden = _knob.hidden = _rightRing.hidden = _rightKnob.hidden = YES;
    [self addSubview:_ring];
    [self addSubview:_knob];
    _rightRing = [self circle:NO];
    _rightKnob = [self circle:NO];
    _rightRing.hidden = _rightKnob.hidden = YES;
    [self addSubview:_rightRing];
    [self addSubview:_rightKnob];
    _selectedButton=-1; _customButtons=[NSMutableArray array];
    _editToggle=[UIButton buttonWithType:UIButtonTypeSystem]; [_editToggle setTitle:@"⚙" forState:UIControlStateNormal];
    _editToggle.titleLabel.font=[UIFont systemFontOfSize:25 weight:UIFontWeightBold];
    [_editToggle setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _editToggle.backgroundColor=[UIColor colorWithWhite:0 alpha:.62]; _editToggle.layer.cornerRadius=24;
    [_editToggle addTarget:self action:@selector(toggleEditor) forControlEvents:UIControlEventTouchUpInside];
    _editToggle.accessibilityLabel=@"Edit touch controls"; [self addSubview:_editToggle];
    _editPanel=[UIView new]; _editPanel.backgroundColor=[UIColor colorWithWhite:.05 alpha:.9]; _editPanel.layer.cornerRadius=12; _editPanel.hidden=YES;
    UILabel* sl=[UILabel new]; sl.frame=CGRectMake(10,4,80,24); sl.text=@"Size"; sl.textColor=UIColor.whiteColor;
    UILabel* al=[UILabel new]; al.frame=CGRectMake(10,43,80,24); al.text=@"Opacity"; al.textColor=UIColor.whiteColor;
    _sizeSlider=[[UISlider alloc] initWithFrame:CGRectMake(92,3,150,28)]; _sizeSlider.minimumValue=.65; _sizeSlider.maximumValue=1.65;
    [_sizeSlider addTarget:self action:@selector(editorValueChanged:) forControlEvents:UIControlEventValueChanged];
    _alphaSlider=[[UISlider alloc] initWithFrame:CGRectMake(92,42,150,28)]; _alphaSlider.minimumValue=.15; _alphaSlider.maximumValue=1;
    [_alphaSlider addTarget:self action:@selector(editorValueChanged:) forControlEvents:UIControlEventValueChanged];
    [_editPanel addSubview:sl]; [_editPanel addSubview:al]; [_editPanel addSubview:_sizeSlider]; [_editPanel addSubview:_alphaSlider]; [self addSubview:_editPanel];
  }
  return self;
}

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

- (void)layoutSubviews { [super layoutSubviews]; _editToggle.frame=CGRectMake((self.bounds.size.width-46)/2,12,46,46); _editPanel.frame=CGRectMake((self.bounds.size.width-260)/2,64,260,76); }
- (NSString*)customizationKey { return [NSString stringWithFormat:@"GTAIVTouchLayoutV1.%d",_layout]; }
- (void)loadCustomButtons {
  [_customButtons removeAllObjects]; NSArray* saved=[NSUserDefaults.standardUserDefaults arrayForKey:[self customizationKey]];
  const auto& defs=kLayouts[_layout];
  for(NSUInteger i=0;i<defs.size();++i){NSDictionary* d=i<saved.count&&[saved[i] isKindOfClass:NSDictionary.class]?saved[i]:nil;CGPoint p=[self place:defs[i]];
    [_customButtons addObject:[@{@"x":d[@"x"]?:@(p.x/MAX(1,self.bounds.size.width)),@"y":d[@"y"]?:@(p.y/MAX(1,self.bounds.size.height)),@"scale":d[@"scale"]?:@1.0,@"alpha":d[@"alpha"]?:@.4} mutableCopy]];}
}
- (void)saveCustomButtons { [NSUserDefaults.standardUserDefaults setObject:_customButtons forKey:[self customizationKey]]; }
- (void)applyButton:(NSUInteger)i {
  if(i>=_buttons.count||i>=_customButtons.count)return; NSDictionary* d=_customButtons[i];
  CGFloat r=[self radius:kLayouts[_layout][i]]*[d[@"scale"] doubleValue]; UIView* v=_buttons[i];
  v.bounds=CGRectMake(0,0,2*r,2*r); v.layer.cornerRadius=r;
  v.center=CGPointMake([d[@"x"] doubleValue]*self.bounds.size.width,[d[@"y"] doubleValue]*self.bounds.size.height);
  v.alpha=[d[@"alpha"] doubleValue]; UILabel* l=(UILabel*)v.subviews.firstObject; l.frame=v.bounds;
  l.font=[UIFont systemFontOfSize:r>50?22:16 weight:UIFontWeightSemibold];
}
- (void)toggleEditor { _editing=!_editing; _editPanel.hidden=!_editing; [_editToggle setTitle:_editing?@"✓":@"⚙" forState:UIControlStateNormal]; if(!_editing){_selectedButton=-1;[self saveCustomButtons];} }
- (void)selectEditorButton:(NSInteger)i { _selectedButton=i; if(i>=0&&i<(NSInteger)_customButtons.count){_sizeSlider.value=[_customButtons[i][@"scale"] floatValue];_alphaSlider.value=[_customButtons[i][@"alpha"] floatValue];} }
- (void)editorValueChanged:(UISlider*)slider { if(_selectedButton<0||_selectedButton>=(NSInteger)_customButtons.count)return; NSMutableDictionary* d=_customButtons[(NSUInteger)_selectedButton]; d[slider==_sizeSlider?@"scale":@"alpha"]=@(slider.value); [self applyButton:(NSUInteger)_selectedButton]; [self saveCustomButtons]; }
- (void)releaseAll {
  if (!g_pad) return;
  for (int i = 0; i < SDL_GAMEPAD_BUTTON_COUNT; i++) SDL_SetJoystickVirtualButton(g_pad, i, false);
  for (int i = 0; i < SDL_GAMEPAD_AXIS_COUNT; i++) SDL_SetJoystickVirtualAxis(g_pad, i, 0);
}

- (void)showLayout:(int)layout {
  [self releaseAll];
  _tracks.clear();
  _ring.hidden = _knob.hidden = YES;
  for (UIView* v in _buttons) [v removeFromSuperview];
  [_buttons removeAllObjects];
  _layout = layout;
  _laidOutFor = self.bounds.size;
  _selectedButton = -1;
  [self loadCustomButtons];
  for (const Def& d : kLayouts[layout]) {
    UIView* v = [self circle:d.main];
    const CGFloat r = [self radius:d];
    const CGPoint c = [self place:d];
    v.frame = CGRectMake(c.x - r, c.y - r, 2 * r, 2 * r);
    v.layer.cornerRadius = r;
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
  for(NSUInteger i=0;i<_buttons.count;++i)[self applyButton:i];
}

- (void)set:(int)press down:(bool)down {
  if (!g_pad) return;
  if (press == kLeftTrigger) SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, down ? 32767 : 0);
  else if (press == kRightTrigger) SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, down ? 32767 : 0);
  else SDL_SetJoystickVirtualButton(g_pad, press, down);
}

- (void)press:(int)button down:(bool)down {
  const std::vector<Def>& layout = kLayouts[_layout];
  // (Two buttons can press the same thing: held while either is.)
  bool held = down;
  for (const auto& [t, track] : _tracks)
    if (track.button >= 0 && layout[track.button].press == layout[button].press) held = true;
  [self set:layout[button].press down:held];
  const CGFloat baseAlpha = _customButtons && button < (int)_customButtons.count
      ? [_customButtons[(NSUInteger)button][@"alpha"] doubleValue] : 0.4;
  _buttons[button].alpha = down ? std::min<CGFloat>(1.0, baseAlpha + 0.25) : baseAlpha;
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_layout < 0) return;
  const std::vector<Def>& layout = kLayouts[_layout];
  for (UITouch* touch in touches) {
    const CGPoint p = [touch locationInView:self];
    Track t;
    t.start = t.at = t.last = p;
    for (size_t i = 0; i < _buttons.count; i++) {
      if (CGRectContainsPoint(CGRectInset(_buttons[i].frame, -8, -8), p)) t.button = int(i);
    }
    if(_editing){NSInteger hit=-1;for(NSUInteger i=0;i<_buttons.count;++i)if(CGRectContainsPoint(CGRectInset(_buttons[i].frame,-18,-18),p))hit=(NSInteger)i;t.button=(int)hit;if(hit>=0)[self selectEditorButton:hit];_tracks[(__bridge void*)touch]=t;continue;}
    t.left=t.button<0&&p.x<self.bounds.size.width/2;t.right=t.button<0&&!t.left;
    _tracks[(__bridge void*)touch] = t;
    if (t.button >= 0) {
      [self press:t.button down:true];
    } else if(t.left||t.right){CGFloat r=kStickRadius*std::min(self.bounds.size.width/1366,self.bounds.size.height/1024);UIView* ring=t.left?_ring:_rightRing;UIView* knob=t.left?_knob:_rightKnob;ring.frame=CGRectMake(p.x-r,p.y-r,2*r,2*r);ring.layer.cornerRadius=r;knob.bounds=CGRectMake(0,0,.72*r,.72*r);knob.layer.cornerRadius=.36*r;knob.center=p;ring.hidden=knob.hidden=NO;}
  }
}

- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  for (UITouch* touch in touches) {
    auto it = _tracks.find((__bridge void*)touch);
    if (it == _tracks.end()) continue;
    Track& t = it->second;
    t.at = [touch locationInView:self];
    if(_editing&&t.button>=0){NSMutableDictionary* d=_customButtons[(NSUInteger)t.button];d[@"x"]=@(std::clamp(t.at.x/MAX(1,self.bounds.size.width),.02,.98));d[@"y"]=@(std::clamp(t.at.y/MAX(1,self.bounds.size.height),.02,.98));[self applyButton:(NSUInteger)t.button];[self saveCustomButtons];}
    else if((t.left||t.right)&&g_pad){CGFloat dx=t.at.x-t.start.x,dy=t.at.y-t.start.y;const CGFloat radius=kStickRadius*std::min(self.bounds.size.width/1366,self.bounds.size.height/1024);const CGFloat len=std::hypot(dx,dy);if(len>radius){dx*=radius/len;dy*=radius/len;}
      UIView* knob = t.left ? _knob : _rightKnob;
      knob.center=CGPointMake(t.start.x+dx,t.start.y+dy);SDL_SetJoystickVirtualAxis(g_pad,t.left?SDL_GAMEPAD_AXIS_LEFTX:SDL_GAMEPAD_AXIS_RIGHTX,Axis(dx/radius));SDL_SetJoystickVirtualAxis(g_pad,t.left?SDL_GAMEPAD_AXIS_LEFTY:SDL_GAMEPAD_AXIS_RIGHTY,Axis(dy/radius));
    }
  }
}

- (void)end:(NSSet<UITouch*>*)touches {
  for (UITouch* touch in touches) {
    auto it = _tracks.find((__bridge void*)touch);
    if (it == _tracks.end()) continue;
    const Track t = it->second;
    _tracks.erase(it);
    if (t.button >= 0) {
      if(!_editing)[self press:t.button down:false];
    } else if (t.left || t.right) {
      UIView* ring = t.left ? _ring : _rightRing;
      UIView* knob = t.left ? _knob : _rightKnob;
      ring.hidden = knob.hidden = YES;
      if (g_pad) {
        SDL_SetJoystickVirtualAxis(g_pad, t.left ? SDL_GAMEPAD_AXIS_LEFTX : SDL_GAMEPAD_AXIS_RIGHTX, 0);
        SDL_SetJoystickVirtualAxis(g_pad, t.left ? SDL_GAMEPAD_AXIS_LEFTY : SDL_GAMEPAD_AXIS_RIGHTY, 0);
      }
    }
  }
}

- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self end:touches]; }
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self end:touches]; }

- (void)tick { const int want=g_context.load(); if(want!=_layout||!CGSizeEqualToSize(_laidOutFor,self.bounds.size))[self showLayout:want]; }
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
  if (real) DetachPad();
  else AttachPad();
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
