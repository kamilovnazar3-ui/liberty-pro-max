// Native PC keyboard/mouse touch controls for GTA IV on iOS.
// This is a separate build variant; the original SDL gamepad overlay remains intact.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

#include <SDL3/SDL.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <string>
#include <unordered_map>
#include <vector>

#include "runtime/hle/input_state.h"
#include "pause_pointer.h"
#include <mutex>

// Trainer overlay is implemented in touch_ios.mm and called by the PC-touch driver.
extern void GtaivTrainerOverlayStart();
extern void GtaivTrainerOverlayBringToFront();
extern "C" void GtaivTrainerOverlaySetPCEditing(bool);
extern "C" int GtaivTrainerOverlaySelectAt(CGFloat,CGFloat,CGFloat*,CGFloat*);
extern "C" void GtaivTrainerOverlayMoveSelected(int,CGFloat,CGFloat);
extern "C" void GtaivTrainerOverlaySaveSelected(int);
extern "C" bool GtaivTrainerOverlayResizeSelected(int,bool);
extern "C" bool GtaivTrainerOverlayChangeSelectedOpacity(int,bool);

namespace {
enum Context { kOnFoot, kInVehicle, kMenu };
std::atomic<int> g_context{kMenu};
std::mutex g_pointerLock;
liberty_touch::PausePointer g_pointer;
std::atomic<bool> g_paused{false};
liberty_touch::PausePointer::Point Finger(CGPoint p, CGSize size) {
  return {std::clamp<double>(p.x/std::max<CGFloat>(1,size.width),0,1),
          std::clamp<double>(p.y/std::max<CGFloat>(1,size.height),0,1)};
}
enum InputKind { kKey = 0, kMouseButton = 1, kWheel = 2 };
struct Def {
  std::string label;
  InputKind kind;
  int code;
  CGFloat x, y, size, alpha; // normalized position, point diameter, opacity
};

constexpr uint8_t VK_SHIFT = 0x10, VK_CONTROL = 0x11, VK_ESCAPE = 0x1B;
constexpr uint8_t VK_SPACE = 0x20, VK_LEFT = 0x25, VK_UP = 0x26;
constexpr uint8_t VK_RIGHT = 0x27, VK_DOWN = 0x28, VK_BACK = 0x08;
constexpr uint8_t VK_CAPS = 0x14, VK_F1 = 0x70, VK_F2 = 0x71, VK_NUM0 = 0x60;
constexpr uint8_t VK_NUM2 = 0x62, VK_NUM4 = 0x64, VK_NUM6 = 0x66, VK_NUM8 = 0x68;
constexpr int MOUSE_LEFT = 0, MOUSE_RIGHT = 1;
constexpr int WHEEL_UP = 1, WHEEL_DOWN = -1;

void SetKey(uint8_t vk, bool down) {
  const uint8_t previous = recomp::g_key_down[vk].exchange(down ? 1 : 0);
  if (bool(previous) == down) return;
  if (down) recomp::g_key_pressed_since[vk].store(1);
  bool ext = false;
  const uint8_t scan = recomp::ScanCodeForVk(vk, &ext);
  if (scan) recomp::EmitRawInput(recomp::RawInput::Key,
      uint8_t(scan | (ext ? 0x80 : 0)), down ? 1 : 0);
}
void SetMouseButton(int button, bool down) {
  recomp::EmitRawInput(recomp::RawInput::MouseButton, uint8_t(button), down ? 1 : 0);
}
void MoveMouse(CGFloat dx, CGFloat dy, CGFloat sensitivity) {
  const int x = int(std::lround(dx * sensitivity));
  const int y = int(std::lround(dy * sensitivity));
  if (x) recomp::EmitRawInput(recomp::RawInput::MouseX, 0, x);
  if (y) recomp::EmitRawInput(recomp::RawInput::MouseY, 0, y);
}
void MouseWheel(int direction) {
  recomp::EmitRawInput(recomp::RawInput::Wheel, 0, direction * 120);
}

std::vector<Def> DefaultLayout(int context) {
  if (context == kInVehicle) return {
    {"GAS",kKey,'W',.88,.78,66,.42}, {"BRAKE",kKey,'S',.88,.93,66,.42},
    {"SPACE",kKey,VK_SPACE,.73,.91,58,.42}, {"F",kKey,'F',.94,.60,58,.42},
    {"FIRE",kMouseButton,MOUSE_LEFT,.91,.40,68,.48},
    {"AIM",kMouseButton,MOUSE_RIGHT,.77,.40,68,.42},
    {"G",kKey,'G',.64,.82,52,.38}, {"H",kKey,'H',.64,.69,52,.38},
    {"C",kKey,'C',.53,.91,52,.38}, {"V",kKey,'V',.53,.77,52,.38},
    {"Q",kKey,'Q',.70,.57,52,.38}, {"Z",kKey,'Z',.60,.57,52,.38},
    {"WHEEL +",kWheel,WHEEL_UP,.89,.23,54,.38},
    {"WHEEL -",kWheel,WHEEL_DOWN,.77,.23,54,.38},
    {"X",kKey,'X',.63,.43,48,.34}, {"B",kKey,'B',.53,.43,48,.34}
  };
  if (context == kMenu) return {
    {"W",kKey,'W',.88,.78,60,.40}, {"A",kKey,'A',.78,.88,60,.40},
    {"S",kKey,'S',.88,.88,60,.40}, {"D",kKey,'D',.98,.88,60,.40},
    {"ENTER",kKey,0x0D,.91,.60,64,.42},
    {"ESC",kKey,VK_ESCAPE,.77,.60,58,.42},
    {"LMB",kMouseButton,MOUSE_LEFT,.91,.39,64,.42},
    {"RMB",kMouseButton,MOUSE_RIGHT,.77,.39,64,.42},
    {"WHEEL +",kWheel,WHEEL_UP,.91,.22,52,.36},
    {"WHEEL -",kWheel,WHEEL_DOWN,.77,.22,52,.36}
  };
  return {
    {"RUN",kKey,VK_SHIFT,.91,.79,62,.44},
    {"SPACE",kKey,VK_SPACE,.78,.92,62,.44},
    {"FIRE",kMouseButton,MOUSE_LEFT,.92,.43,72,.48},
    {"AIM",kMouseButton,MOUSE_RIGHT,.77,.43,72,.44},
    {"F",kKey,'F',.91,.61,58,.42},
    {"E",kKey,'E',.77,.61,58,.42},
    {"CTRL",kKey,VK_CONTROL,.63,.90,54,.38},
    {"Q",kKey,'Q',.63,.75,54,.38},
    {"R",kKey,'R',.63,.60,54,.38},
    {"C",kKey,'C',.51,.91,50,.36},
    {"V",kKey,'V',.51,.77,50,.36},
    {"PHONE",kKey,VK_UP,.51,.62,58,.38},
    {"T",kKey,'T',.51,.47,50,.36},
    {"WHEEL +",kWheel,WHEEL_UP,.91,.23,54,.38},
    {"WHEEL -",kWheel,WHEEL_DOWN,.77,.23,54,.38},
    {"1",kKey,'1',.63,.45,46,.34}, {"2",kKey,'2',.69,.45,46,.34},
    {"3",kKey,'3',.75,.45,46,.34}, {"4",kKey,'4',.81,.45,46,.34}
  };
}

const std::vector<Def>& Catalog() {
  static const std::vector<Def> items = {
    {"W",kKey,'W',0,0,58,.42},{"A",kKey,'A',0,0,58,.42},
    {"S",kKey,'S',0,0,58,.42},{"D",kKey,'D',0,0,58,.42},
    {"SHIFT",kKey,VK_SHIFT,0,0,58,.42},{"SPACE",kKey,VK_SPACE,0,0,58,.42},
    {"CTRL",kKey,VK_CONTROL,0,0,58,.42},{"E",kKey,'E',0,0,58,.42},
    {"F",kKey,'F',0,0,58,.42},{"Q",kKey,'Q',0,0,58,.42},
    {"R",kKey,'R',0,0,58,.42},{"G",kKey,'G',0,0,58,.42},
    {"H",kKey,'H',0,0,58,.42},{"C",kKey,'C',0,0,58,.42},
    {"V",kKey,'V',0,0,58,.42},{"X",kKey,'X',0,0,58,.42},
    {"Z",kKey,'Z',0,0,58,.42},{"B",kKey,'B',0,0,58,.42},
    {"N",kKey,'N',0,0,58,.42},{"T",kKey,'T',0,0,58,.42},
    {"U",kKey,'U',0,0,58,.42},{"Y",kKey,'Y',0,0,58,.42},
    {"P",kKey,'P',0,0,58,.42},{"CAPS",kKey,VK_CAPS,0,0,58,.42},
    {"F1",kKey,VK_F1,0,0,58,.42},{"F2",kKey,VK_F2,0,0,58,.42},
    {"F3",kKey,0x72,0,0,58,.42},{"F4",kKey,0x73,0,0,58,.42},
    {"F5",kKey,0x74,0,0,58,.42},{"F6",kKey,0x75,0,0,58,.42},
    {"F7",kKey,0x76,0,0,58,.42},{"F8",kKey,0x77,0,0,58,.42},
    {"F9",kKey,0x78,0,0,58,.42},{"F10",kKey,0x79,0,0,58,.42},
    {"F11",kKey,0x7A,0,0,58,.42},{"F12",kKey,0x7B,0,0,58,.42},
    {"NUM 0",kKey,VK_NUM0,0,0,58,.42},{"NUM 2",kKey,VK_NUM2,0,0,58,.42},
    {"NUM 4",kKey,VK_NUM4,0,0,58,.42},{"NUM 6",kKey,VK_NUM6,0,0,58,.42},
    {"NUM 8",kKey,VK_NUM8,0,0,58,.42},
    {"1",kKey,'1',0,0,52,.40},{"2",kKey,'2',0,0,52,.40},
    {"3",kKey,'3',0,0,52,.40},{"4",kKey,'4',0,0,52,.40},
    {"5",kKey,'5',0,0,52,.40},{"6",kKey,'6',0,0,52,.40},
    {"7",kKey,'7',0,0,52,.40},{"8",kKey,'8',0,0,52,.40},
    {"9",kKey,'9',0,0,52,.40},{"0",kKey,'0',0,0,52,.40},
    {"UP",kKey,VK_UP,0,0,54,.40},{"DOWN",kKey,VK_DOWN,0,0,54,.40},
    {"LEFT",kKey,VK_LEFT,0,0,54,.40},{"RIGHT",kKey,VK_RIGHT,0,0,54,.40},
    {"ENTER",kKey,0x0D,0,0,58,.40},{"ESC",kKey,VK_ESCAPE,0,0,58,.40},
    {"BACKSPACE",kKey,VK_BACK,0,0,58,.40},
    {"FIRE",kMouseButton,MOUSE_LEFT,0,0,62,.46},
    {"AIM",kMouseButton,MOUSE_RIGHT,0,0,62,.42},
    {"WHEEL +",kWheel,WHEEL_UP,0,0,54,.38},
    {"WHEEL -",kWheel,WHEEL_DOWN,0,0,54,.38}
  };
  return items;
}
NSString* LayoutKey(int context) {
  return [NSString stringWithFormat:@"GtaivPCTouchLayout.%d",context];
}
NSString* PresetKey(int context) {
  return [NSString stringWithFormat:@"GtaivPCTouchPresets.%d",context];
}
}

@interface GtaivPCControlPicker : UITableViewController <UISearchResultsUpdating>
@property(nonatomic,copy) NSArray<NSString*>* itemTitles;
@property(nonatomic,strong) NSArray<NSNumber*>* visibleItems;
@property(nonatomic,strong) UISearchController* searchController;
@property(nonatomic,copy) void (^selectionHandler)(NSInteger);
- (instancetype)initWithTitles:(NSArray<NSString*>*)titles;
@end

@implementation GtaivPCControlPicker
- (instancetype)initWithTitles:(NSArray<NSString*>*)titles {
  if ((self=[super initWithStyle:UITableViewStylePlain])) {
    _itemTitles=[titles copy];
    NSMutableArray* indices=[NSMutableArray arrayWithCapacity:titles.count];
    for(NSUInteger i=0;i<titles.count;i++)[indices addObject:@(i)];
    _visibleItems=indices;
  }
  return self;
}
- (void)viewDidLoad {
  [super viewDidLoad];
  self.title=@"Add control";
  self.tableView.rowHeight=50;
  self.tableView.backgroundColor=UIColor.systemBackgroundColor;
  self.tableView.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;
  self.searchController=[[UISearchController alloc]initWithSearchResultsController:nil];
  self.searchController.searchResultsUpdater=self;
  self.searchController.obscuresBackgroundDuringPresentation=NO;
  self.navigationItem.searchController=self.searchController;
  self.navigationItem.hidesSearchBarWhenScrolling=NO;
  self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc]initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
  self.definesPresentationContext=YES;
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)updateSearchResultsForSearchController:(UISearchController*)searchController {
  NSString* query=searchController.searchBar.text ?: @"";
  NSMutableArray* matches=[NSMutableArray array];
  for(NSUInteger i=0;i<_itemTitles.count;i++)
    if(!query.length || [_itemTitles[i] rangeOfString:query options:NSCaseInsensitiveSearch].location!=NSNotFound)
      [matches addObject:@(i)];
  _visibleItems=matches;
  [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView*)tableView numberOfRowsInSection:(NSInteger)section {
  return (NSInteger)_visibleItems.count;
}
- (UITableViewCell*)tableView:(UITableView*)tableView cellForRowAtIndexPath:(NSIndexPath*)indexPath {
  static NSString* reuse=@"GtaivTrainerControlCell";
  UITableViewCell* cell=[tableView dequeueReusableCellWithIdentifier:reuse];
  if(!cell)cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuse];
  const NSUInteger index=[_visibleItems[(NSUInteger)indexPath.row] unsignedIntegerValue];
  cell.textLabel.text=_itemTitles[index];
  cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
  return cell;
}
- (void)tableView:(UITableView*)tableView didSelectRowAtIndexPath:(NSIndexPath*)indexPath {
  [tableView deselectRowAtIndexPath:indexPath animated:YES];
  const NSInteger index=[_visibleItems[(NSUInteger)indexPath.row] integerValue];
  if(_selectionHandler)_selectionHandler(index);
  [self dismissViewControllerAnimated:YES completion:nil];
}
@end

@interface GtaivPCTouchView : UIView
- (void)tick;
@end

@implementation GtaivPCTouchView {
  struct Track {
    NSInteger control = -1;
    bool leftStick = false;
    bool camera = false;
    bool menuClick = false;
    bool pausePointer = false;
    bool ignored = false;
    CGPoint start{}, last{}, at{}, offset{};
  };
  std::unordered_map<void*,Track> _tracks;
  std::vector<Def> _defs;
  NSMutableArray<UIView*>* _views;
  UIView* _stickRing;
  UIView* _stickKnob;
  UIButton* _edit;
  UIButton* _add;
  UIButton* _remove;
  UIButton* _smaller;
  UIButton* _larger;
  UIButton* _opacityDown;
  UIButton* _opacityUp;
  UIButton* _sensitivityDown;
  UIButton* _sensitivityUp;
  UIButton* _presets;
  UILabel* _sensitivityLabel;
  NSInteger _selected;
  int _layout;
  BOOL _editing;
  bool _paused;
  CGFloat _stickX, _stickY, _stickRadius, _sensitivity;
  CGPoint _menuCursor;
  BOOL _menuCursorValid;
  bool _moveW,_moveA,_moveS,_moveD;
  std::array<int,256> _keyRefs;
  std::array<int,5> _mouseRefs;
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self=[super initWithFrame:frame])) {
    self.backgroundColor=UIColor.clearColor;
    self.multipleTouchEnabled=YES;
    self.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    _views=[NSMutableArray array];
    _selected=-1; _layout=-1; _editing=NO;
    _moveW=_moveA=_moveS=_moveD=false;
    _menuCursorValid=NO;
    _tracks.reserve(12);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interruptInput:)
        name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interruptInput:)
        name:@"LibertyTrainerOpened" object:nil];
    _keyRefs.fill(0); _mouseRefs.fill(0);
    NSUserDefaults* d=NSUserDefaults.standardUserDefaults;
    _stickX=[d objectForKey:@"GtaivPCTouchStickX"]?[d doubleForKey:@"GtaivPCTouchStickX"]:.24;
    _stickY=[d objectForKey:@"GtaivPCTouchStickY"]?[d doubleForKey:@"GtaivPCTouchStickY"]:.76;
    _stickRadius=[d objectForKey:@"GtaivPCTouchStickRadius"]?[d doubleForKey:@"GtaivPCTouchStickRadius"]:52;
    _stickRadius=std::clamp<CGFloat>(_stickRadius,28,110);
    _sensitivity=[d objectForKey:@"GtaivPCTouchSensitivity"]?[d doubleForKey:@"GtaivPCTouchSensitivity"]:1.0;
    _sensitivity=std::clamp<CGFloat>(_sensitivity,1,30);
    _stickRing=[self circle:UIColor.clearColor];
    _stickKnob=[self circle:[UIColor colorWithWhite:1 alpha:.42]];
    _stickRing.layer.borderColor=[UIColor colorWithWhite:1 alpha:.45].CGColor;
    _stickRing.layer.borderWidth=2;
    _stickRing.hidden=_stickKnob.hidden=YES;
    [self addSubview:_stickRing]; [self addSubview:_stickKnob];
    _edit=[self tool:@"⚙" action:@selector(toggleEdit)];
    _edit.frame=CGRectMake(10,10,38,38);
    NSArray* titles=@[@"Add",@"Delete",@"Size −",@"Size +",@"Opacity −",@"Opacity +",@"Sens −",@"Sens +",@"Presets"];
    SEL actions[]={@selector(addControl),@selector(deleteControl),@selector(resizeControl:),@selector(resizeControl:),@selector(changeOpacity:),@selector(changeOpacity:),@selector(changeSensitivity:),@selector(changeSensitivity:),@selector(openPresets)};
    NSMutableArray* buttons=[NSMutableArray array];
    for(NSUInteger i=0;i<titles.count;i++){
      UIButton* b=[self tool:titles[i] action:actions[i]];
      b.tag=(NSInteger)i; b.hidden=YES; [buttons addObject:b];
    }
    _add=buttons[0]; _remove=buttons[1]; _smaller=buttons[2]; _larger=buttons[3];
    _opacityDown=buttons[4]; _opacityUp=buttons[5];
    _sensitivityDown=buttons[6]; _sensitivityUp=buttons[7]; _presets=buttons[8];
    _sensitivityLabel=[UILabel new];
    _sensitivityLabel.textColor=UIColor.whiteColor;
    _sensitivityLabel.font=[UIFont boldSystemFontOfSize:12];
    _sensitivityLabel.textAlignment=NSTextAlignmentCenter;
    _sensitivityLabel.backgroundColor=[UIColor colorWithWhite:0 alpha:.62];
    _sensitivityLabel.layer.cornerRadius=6; _sensitivityLabel.clipsToBounds=YES;
    _sensitivityLabel.hidden=YES; [self addSubview:_sensitivityLabel];
  }
  return self;
}
- (UIButton*)tool:(NSString*)title action:(SEL)action {
  UIButton* b=[UIButton buttonWithType:UIButtonTypeSystem];
  [b setTitle:title forState:UIControlStateNormal];
  b.titleLabel.font=[UIFont boldSystemFontOfSize:12];
  [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
  b.backgroundColor=[UIColor colorWithWhite:0 alpha:.62];
  b.layer.cornerRadius=7;
  [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  [self addSubview:b]; return b;
}
- (UIView*)circle:(UIColor*)color {
  UIView* v=[UIView new]; v.userInteractionEnabled=NO;
  v.backgroundColor=color; v.layer.cornerRadius=30; return v;
}
- (void)layoutTools {
  CGFloat x=56, y=10;
  NSArray* controls=@[_add,_remove,_smaller,_larger,_opacityDown,_opacityUp,_sensitivityDown,_sensitivityUp,_presets];
  for(NSUInteger i=0;i<controls.count;i++){
    UIButton* b=controls[i]; b.frame=CGRectMake(x,y,54,34); x+=58;
    if(x+54>self.bounds.size.width){x=56;y+=40;}
  }
  _sensitivityLabel.frame=CGRectMake(x,y,54,34);
  _sensitivityLabel.text=[NSString stringWithFormat:@"%.0f×",_sensitivity];
}
- (void)saveLayout {
  NSMutableArray* arr=[NSMutableArray arrayWithCapacity:_defs.size()];
  for(NSUInteger i=0;i<_defs.size();i++){
    Def& d=_defs[i]; UIView* v=_views[i];
    d.x=v.center.x/self.bounds.size.width; d.y=v.center.y/self.bounds.size.height;
    d.size=v.bounds.size.width; d.alpha=v.alpha;
    [arr addObject:@{@"label":[NSString stringWithUTF8String:d.label.c_str()],
      @"kind":@(d.kind),@"code":@(d.code),@"x":@(d.x),@"y":@(d.y),
      @"size":@(d.size),@"alpha":@(d.alpha)}];
  }
  [NSUserDefaults.standardUserDefaults setObject:arr forKey:LayoutKey(_layout)];
}
- (void)saveControl:(NSUInteger)i {
  if(i>=_defs.size()) return;
  UIView* v=_views[i]; Def& d=_defs[i];
  d.x=v.center.x/self.bounds.size.width; d.y=v.center.y/self.bounds.size.height;
  d.size=v.bounds.size.width; d.alpha=v.alpha;
  [self saveLayout];
}
- (void)setKeyInput:(int)vk down:(bool)down {
  if(vk<=0||vk>=256)return;
  int& refs=_keyRefs[(NSUInteger)vk];
  if(down){if(refs++==0)SetKey(uint8_t(vk),true);}
  else if(refs>0){if(--refs==0)SetKey(uint8_t(vk),false);}
}
- (void)setMouseInput:(int)button down:(bool)down {
  if(button<0||button>=(int)_mouseRefs.size())return;
  int& refs=_mouseRefs[(NSUInteger)button];
  if(down){if(refs++==0)SetMouseButton(button,true);}
  else if(refs>0){if(--refs==0)SetMouseButton(button,false);}
}
- (void)interruptInput:(NSNotification*)notification {
  [self releaseAll];
  _tracks.clear();
  _stickRing.hidden=_stickKnob.hidden=YES;
  for (NSUInteger i=0;i<_views.count && i<_defs.size();++i) _views[i].alpha=_defs[i].alpha;
}
- (void)releaseAll {
  { std::lock_guard<std::mutex> lock(g_pointerLock); g_pointer.reset(SetMouseButton); }
  for(int k=1;k<256;k++)if(_keyRefs[(NSUInteger)k]>0){_keyRefs[(NSUInteger)k]=0;SetKey(uint8_t(k),false);}
  for(int b=0;b<(int)_mouseRefs.size();b++)if(_mouseRefs[(NSUInteger)b]>0){_mouseRefs[(NSUInteger)b]=0;SetMouseButton(b,false);}
  _moveW=_moveA=_moveS=_moveD=false;
}
- (void)applyKey:(int)vk down:(bool)down {
  [self setKeyInput:vk down:down];
}
// Resolve the binding in the active context, including user presets.
- (void)decorateControl:(UIView*)view index:(NSUInteger)index {
  const Def& d = _defs[index];
  NSString* key = [NSString stringWithUTF8String:d.label.c_str()];
  NSString* symbol = nil;
  NSString* caption = key;
  BOOL vehicle = _layout == kInVehicle;
  if (d.kind == kMouseButton) {
    BOOL left = d.code == MOUSE_LEFT;
    if (_layout == kMenu) {
      symbol = left ? @"hand.tap.fill" : @"cursorarrow.click.2";
      caption = left ? @"LMB" : @"RMB";
    } else {
      symbol = left ? @"burst.fill" : @"scope";
      caption = left ? @"FIRE" : @"AIM";
    }
  } else if (d.kind == kWheel) {
    symbol = d.code == WHEEL_UP ? @"chevron.up.2" : @"chevron.down.2";
    if (vehicle) {
      symbol = d.code == WHEEL_UP ? @"forward.end.circle.fill" : @"backward.end.circle.fill";
      caption = d.code == WHEEL_UP ? @"FM +" : @"FM −";
    }
  } else {
    switch (d.code) {
      case VK_ESCAPE: symbol = @"arrow.uturn.backward"; break;
      case VK_BACK: symbol = @"delete.left"; break;
      case 0x0D: symbol = @"return"; break;
      case VK_UP: symbol = [key isEqualToString:@"PHONE"] ? @"phone.fill" : @"arrow.up"; break;
      case VK_DOWN: symbol = @"arrow.down"; break;
      case VK_LEFT: symbol = @"arrow.left"; break;
      case VK_RIGHT: symbol = @"arrow.right"; break;
      case 'W': symbol = vehicle ? @"speedometer" : @"arrow.up"; break;
      case 'S': symbol = vehicle ? @"stop.circle.fill" : @"arrow.down"; break;
      case 'A': symbol = @"arrow.left"; break;
      case 'D': symbol = @"arrow.right"; break;
    }
    if (_layout != kMenu) {
      switch (d.code) {
        case 'F': symbol = vehicle ? @"rectangle.portrait.and.arrow.right" : @"car.fill"; break;
        case 'C': symbol = @"arrow.uturn.down"; break;
        case 'V': symbol = @"camera.rotate.fill"; break;
        case 'T': symbol = @"plus.magnifyingglass"; break;
        case VK_SPACE: symbol = vehicle ? @"parkingsign.circle.fill" : @"arrow.up.to.line"; break;
      }
      if (vehicle) {
        if (d.code == 'X') symbol = @"speaker.slash.fill";
        if (d.code == 'B') symbol = @"backward.fill";
        if (d.code == 'N') symbol = @"forward.fill";
        if (d.code == VK_CAPS) symbol = @"film.fill";
        if (d.code == VK_SHIFT) symbol = @"arrow.up.forward";
        if (d.code == VK_CONTROL) symbol = @"arrow.down.backward";
        if (d.code == 'H') symbol = @"lightbulb.fill";
        if (d.code == 'G') symbol = @"speaker.wave.3.fill";
        if (d.code == 'Q' || d.code == 'Z')
          symbol = d.code == 'Q' ? @"forward.end.fill" : @"backward.end.fill";
      } else {
        switch (d.code) {
          case VK_SHIFT: symbol = @"figure.run"; break;
          case VK_CONTROL: symbol = @"arrow.down.to.line"; break;
          case 'E': symbol = @"hand.raised.fill"; break;
          case 'Q': symbol = @"shield.lefthalf.filled"; break;
          case 'R': symbol = @"arrow.clockwise"; break;
        }
      }
    }
    if (!symbol && d.code >= '0' && d.code <= '9')
      symbol = [NSString stringWithFormat:@"%c.circle.fill", d.code];
  }
  for (UIView* old in view.subviews) [old removeFromSuperview];
  CGFloat size = view.bounds.size.width;
  UIImage* icon = symbol ? [UIImage systemImageNamed:symbol] : nil;
  if (!icon && d.kind == kMouseButton)
    icon = [UIImage systemImageNamed:_layout == kMenu ? @"hand.tap" : @"target"];
  if (!icon && d.code == VK_SHIFT && _layout == kOnFoot)
    icon = [UIImage systemImageNamed:@"figure.walk"];
  BOOL showKey = !icon || _editing || (vehicle && d.kind == kWheel) || (d.kind == kKey && d.code >= 'A' && d.code <= 'Z')
      || _layout == kMenu;
  if (icon) {
    UIImageView* glyph = [[UIImageView alloc] initWithImage:icon];
    CGFloat edge = size * (showKey ? .46 : .58);
    glyph.frame = CGRectMake((size-edge)/2, size*(showKey ? .14 : .21), edge, edge);
    glyph.contentMode = UIViewContentModeScaleAspectFit;
    glyph.tintColor = UIColor.whiteColor;
    [view addSubview:glyph];
  }
  if (showKey) {
    UILabel* label = [[UILabel alloc] initWithFrame:icon ?
        CGRectMake(size*.12,size*.62,size*.76,size*.24) : CGRectInset(view.bounds,size*.1,0)];
    label.text = _editing ? key : caption;
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont boldSystemFontOfSize:size*(icon ? .18 : .31)];
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .45;
    [view addSubview:label];
  }
  view.accessibilityLabel = caption;
}

- (void)press:(NSInteger)i down:(bool)down {
  if(i<0||i>=(NSInteger)_defs.size()) return;
  const Def& d=_defs[i];
  if(d.kind==kKey) [self applyKey:d.code down:down];
  else if(d.kind==kMouseButton) [self setMouseInput:d.code down:down];
  else if(d.kind==kWheel && down) MouseWheel(d.code);
  bool held=down || (d.kind==kKey && unsigned(d.code)<_keyRefs.size() && _keyRefs[d.code]) ||
      (d.kind==kMouseButton && unsigned(d.code)<_mouseRefs.size() && _mouseRefs[d.code]);
  _views[i].alpha=held?std::min<CGFloat>(1,d.alpha+.32):d.alpha;
}
- (void)updateMovement:(CGPoint)p start:(CGPoint)start {
  CGFloat dx=p.x-start.x,dy=p.y-start.y;
  CGFloat len=std::hypot(dx,dy);
  if(len>_stickRadius){dx*=_stickRadius/len;dy*=_stickRadius/len;}
  _stickKnob.center=CGPointMake(start.x+dx,start.y+dy);
  const CGFloat nx=dx/_stickRadius,ny=dy/_stickRadius;
  const bool inVehicle = _layout == kInVehicle;
  // In a vehicle the left stick is steering only. W/S remain separate,
  // explicit accelerator/brake controls and are never generated by the stick.
  bool w=!inVehicle && ny<-.28,a=nx<-.28,s=!inVehicle && ny>.28,d=nx>.28;
  if(w!=_moveW){[self setKeyInput:'W' down:w];_moveW=w;}
  if(a!=_moveA){[self setKeyInput:'A' down:a];_moveA=a;}
  if(s!=_moveS){[self setKeyInput:'S' down:s];_moveS=s;}
  if(d!=_moveD){[self setKeyInput:'D' down:d];_moveD=d;}
}
- (void)rebuild {
  [self releaseAll]; _tracks.clear();
  _stickRing.hidden=_stickKnob.hidden=YES;
  for(UIView* v in _views)[v removeFromSuperview];
  [_views removeAllObjects];
  _selected=-1;
  _layout=g_context.load();
  _paused=g_paused.load();
  if (_layout == kMenu) {
    _menuCursor = CGPointMake(self.bounds.size.width * 0.5,
                              self.bounds.size.height * 0.5);
    _menuCursorValid = YES;
  } else {
    _menuCursorValid = NO;
  }
  _defs=DefaultLayout(_layout);
  NSArray* saved=[NSUserDefaults.standardUserDefaults arrayForKey:LayoutKey(_layout)];
  if(saved){
    std::vector<Def> restored;
    for(id item in saved){
      if(![item isKindOfClass:NSDictionary.class])continue;
      NSString* label=item[@"label"];
      if(![label isKindOfClass:NSString.class]||!label.length)continue;
      const int kind=[item[@"kind"] intValue];
      if(kind<kKey||kind>kWheel)continue;
      restored.push_back({label.UTF8String ? label.UTF8String : "Control",InputKind(kind),[item[@"code"] intValue],
        [item[@"x"] doubleValue],[item[@"y"] doubleValue],
        std::clamp<CGFloat>([item[@"size"] doubleValue],30,180),
        std::clamp<CGFloat>([item[@"alpha"] doubleValue],.08,1)});
    }
    if(!restored.empty())_defs=std::move(restored);
  }
  for(const Def& d:_defs){
    UIView* v=[self circle:[UIColor colorWithWhite:0 alpha:.72]];
    v.bounds=CGRectMake(0,0,d.size,d.size);
    v.center=CGPointMake(d.x*self.bounds.size.width,d.y*self.bounds.size.height);
    v.layer.cornerRadius=d.size*.5; v.layer.borderColor=[UIColor colorWithWhite:1 alpha:.65].CGColor;
    v.layer.borderWidth=1; v.alpha=d.alpha;
    [self decorateControl:v index:_views.count];
    [self insertSubview:v belowSubview:_stickRing]; [_views addObject:v];
  }
  _stickRing.center=CGPointMake(_stickX*self.bounds.size.width,_stickY*self.bounds.size.height);
  [self layoutTools];
}
- (void)toggleEdit {
  _editing=!_editing;
  GtaivTrainerOverlaySetPCEditing(_editing);
  for(UIButton* b in @[_add,_remove,_smaller,_larger,_opacityDown,_opacityUp,_sensitivityDown,_sensitivityUp,_presets])b.hidden=!_editing;
  _sensitivityLabel.hidden=!_editing;
  [self releaseAll];
  _tracks.clear();
  _stickRing.hidden=_stickKnob.hidden=YES;
  if(!_editing){[self saveLayout];_selected=-1;}
  else [self layoutTools];
  for (NSUInteger i=0; i<_views.count; ++i) [self decorateControl:_views[i] index:i];
}
- (void)addControl {
  NSMutableArray<NSString*>* titles=[NSMutableArray arrayWithCapacity:Catalog().size()];
  for(const Def& item:Catalog())
    [titles addObject:[NSString stringWithUTF8String:item.label.c_str()] ?: @"Control"];
  GtaivPCControlPicker* picker=[[GtaivPCControlPicker alloc]initWithTitles:titles];
  picker.selectionHandler=^(NSInteger index){
    if(index<0 || index>=(NSInteger)Catalog().size())return;
    Def copy=Catalog()[(NSUInteger)index]; copy.x=.78; copy.y=.72;
    _defs.push_back(copy);
    UIView* v=[self circle:[UIColor colorWithWhite:0 alpha:.72]];
    v.bounds=CGRectMake(0,0,copy.size,copy.size);
    v.center=CGPointMake(copy.x*self.bounds.size.width,copy.y*self.bounds.size.height);
    v.layer.cornerRadius=copy.size*.5;v.alpha=copy.alpha;
    [self decorateControl:v index:_views.count];
    [self insertSubview:v belowSubview:_stickRing];[_views addObject:v];
    _selected=(NSInteger)_views.count-1;[self saveLayout];
  };
  UINavigationController* navigation=[[UINavigationController alloc]initWithRootViewController:picker];
  navigation.modalPresentationStyle=UIModalPresentationPageSheet;
  UIViewController* presenter=self.window.rootViewController;
  while(presenter.presentedViewController)presenter=presenter.presentedViewController;
  if(presenter)[presenter presentViewController:navigation animated:YES completion:nil];
}
- (void)deleteControl {
  if(_selected<0||_selected>=(NSInteger)_views.count)return;
  [_views[_selected] removeFromSuperview];[_views removeObjectAtIndex:(NSUInteger)_selected];
  _tracks.clear();
  _defs.erase(_defs.begin()+_selected);_selected=-1;[self saveLayout];
}
- (void)resizeControl:(UIButton*)sender {
  if (_selected == -3 || _selected == -4) {
    GtaivTrainerOverlayResizeSelected((int)_selected, sender == _larger); return;
  }
  if(_selected == -1 || _selected < -2 || (_selected >= 0 && _selected >= (NSInteger)_views.count))return;
  CGFloat delta=sender==_larger?8:-8;
  if(_selected==-2){_stickRadius=std::clamp<CGFloat>(_stickRadius+delta,28,110);_stickRing.bounds=CGRectMake(0,0,_stickRadius*2,_stickRadius*2);[NSUserDefaults.standardUserDefaults setDouble:_stickRadius forKey:@"GtaivPCTouchStickRadius"];return;}
  UIView* v=_views[_selected];
  CGFloat size=std::clamp<CGFloat>(v.bounds.size.width+delta,30,180);
  v.bounds=CGRectMake(0,0,size,size);v.layer.cornerRadius=size*.5;
  [self decorateControl:v index:(NSUInteger)_selected];[self saveControl:_selected];
}
- (void)changeOpacity:(UIButton*)sender {
  if (_selected == -3 || _selected == -4) {
    GtaivTrainerOverlayChangeSelectedOpacity((int)_selected, sender == _opacityUp); return;
  }
  if(_selected<0||_selected>=(NSInteger)_views.count)return;
  UIView* v=_views[_selected];v.alpha=std::clamp<CGFloat>(v.alpha+(sender==_opacityUp?.08:-.08),.08,1);
  [self saveControl:_selected];
}
- (void)changeSensitivity:(UIButton*)sender {
  _sensitivity=std::clamp<CGFloat>(_sensitivity+(sender==_sensitivityUp?1:-1),1,30);
  [NSUserDefaults.standardUserDefaults setDouble:_sensitivity forKey:@"GtaivPCTouchSensitivity"];
  [self layoutTools];
}
- (void)savePreset {
  [self saveLayout];
  UIAlertController* a=[UIAlertController alertControllerWithTitle:@"Save layout preset" message:@"Name this preset" preferredStyle:UIAlertControllerStyleAlert];
  [a addTextFieldWithConfigurationHandler:^(UITextField* f){f.placeholder=@"Preset name";}];
  [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action){
    NSString* name=a.textFields.firstObject.text.length?a.textFields.firstObject.text:@"Preset";
    NSMutableArray* presets=[NSUserDefaults.standardUserDefaults arrayForKey:PresetKey(_layout)].mutableCopy?:[NSMutableArray array];
    [presets addObject:@{@"name":name,@"controls":[NSUserDefaults.standardUserDefaults arrayForKey:LayoutKey(_layout)]?:@[]}];
    [NSUserDefaults.standardUserDefaults setObject:presets forKey:PresetKey(_layout)];
  }]];
  [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
  UIViewController* p=self.window.rootViewController;while(p.presentedViewController)p=p.presentedViewController;
  [p presentViewController:a animated:YES completion:nil];
}
- (void)openPresets {
  UIAlertController* a=[UIAlertController alertControllerWithTitle:@"PC touch layouts" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
  [a addAction:[UIAlertAction actionWithTitle:@"Save preset" style:UIAlertActionStyleDefault handler:^(UIAlertAction* x){[self savePreset];}]];
  NSArray* presets=[NSUserDefaults.standardUserDefaults arrayForKey:PresetKey(_layout)]?:@[];
  for(NSDictionary* preset in presets){
    NSString* name=preset[@"name"]?:@"Preset";
    [a addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction* x){
      [NSUserDefaults.standardUserDefaults setObject:preset[@"controls"]?:@[] forKey:LayoutKey(_layout)];[self rebuild];
    }]];
  }
  [a addAction:[UIAlertAction actionWithTitle:@"Restore defaults" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* x){
    [NSUserDefaults.standardUserDefaults removeObjectForKey:LayoutKey(_layout)];[self rebuild];
  }]];
  [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
  a.popoverPresentationController.sourceView=_edit;a.popoverPresentationController.sourceRect=_edit.bounds;
  UIViewController* p=self.window.rootViewController;while(p.presentedViewController)p=p.presentedViewController;
  [p presentViewController:a animated:YES completion:nil];
}
// Raw mouse events are integral. Retain the position actually emitted so
// slow, sub-point drags accumulate instead of losing distance at every event.
- (void)moveMenuPointer:(CGPoint)p {
  if (!_menuCursorValid) {
    _menuCursor = CGPointMake(self.bounds.size.width*.5, self.bounds.size.height*.5);
    _menuCursorValid = YES;
  }
  CGFloat dx = std::round(p.x-_menuCursor.x), dy = std::round(p.y-_menuCursor.y);
  MoveMouse(dx,dy,1.0);
  _menuCursor.x += dx;
  _menuCursor.y += dy;
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  // A context change can precede the display-link tick. Discard a transition
  // touch instead of translating it into a click or a shot in another layout.
  if (_layout != g_context.load() || _paused != g_paused.load()) { [self rebuild]; return; }
  for(UITouch* touch in touches){
    CGPoint p=[touch locationInView:self];Track t;t.start=t.last=t.at=p;
    if(_editing){
      CGFloat cx=0,cy=0;
      int trainer=GtaivTrainerOverlaySelectAt(p.x,p.y,&cx,&cy);
      if(trainer==-3||trainer==-4){
        t.control=trainer;_selected=trainer;t.offset=CGPointMake(cx-p.x,cy-p.y);
        _tracks[(__bridge void*)touch]=t;continue;
      }
      CGFloat best=CGFLOAT_MAX;
      for(NSUInteger i=0;i<_views.count;i++){
        UIView* v=_views[i];CGFloat d=std::hypot(p.x-v.center.x,p.y-v.center.y);
        if(d<v.bounds.size.width*.65&&d<best){best=d;t.control=(NSInteger)i;}
      }
      if(t.control>=0){_selected=t.control;t.offset=CGPointMake(_views[t.control].center.x-p.x,_views[t.control].center.y-p.y);}
      else if(p.x<self.bounds.size.width*.5){
        t.leftStick=true;t.offset=CGPointMake(self.bounds.size.width*_stickX-p.x,self.bounds.size.height*_stickY-p.y);_selected=-2;
        _stickRing.bounds=CGRectMake(0,0,_stickRadius*2,_stickRadius*2);
        _stickRing.layer.cornerRadius=_stickRadius;
        _stickRing.center=CGPointMake(_stickX*self.bounds.size.width,_stickY*self.bounds.size.height);
        _stickRing.hidden=NO;
      }
      _tracks[(__bridge void*)touch]=t;continue;
    }
    CGFloat best=CGFLOAT_MAX;
    for(NSUInteger i=0;i<_views.count;i++){
      UIView* v=_views[i];CGFloat d=std::hypot(p.x-v.center.x,p.y-v.center.y);
      if(d<v.bounds.size.width*.55&&d<best){best=d;t.control=(NSInteger)i;}
    }
    if (_layout == kMenu && (t.control < 0 || _defs[(NSUInteger)t.control].kind == kMouseButton)) {
      // Only the owning finger may drag or release this pointer.
      if (_mouseRefs[MOUSE_LEFT] || _mouseRefs[MOUSE_RIGHT]) continue;
      if (_paused) {
        if (std::any_of(_tracks.begin(),_tracks.end(),
            [](const auto& entry){ return entry.second.pausePointer; })) continue;
        std::lock_guard<std::mutex> lock(g_pointerLock);
        int button=t.control<0 ? MOUSE_LEFT : _defs[(NSUInteger)t.control].code;
        if ((button!=MOUSE_LEFT && button!=MOUSE_RIGHT) ||
            !g_pointer.begin(Finger(p,self.bounds.size),button)) continue;
        t.pausePointer=true;
        _tracks[(__bridge void*)touch]=t;
        continue;
      }
      [self moveMenuPointer:p];
    }
    if(t.control>=0){
      [self press:t.control down:true];
    }else if(_layout==kMenu){
      [self setMouseInput:MOUSE_LEFT down:true];
      t.menuClick=true;
    }else if(p.x<self.bounds.size.width*.5){
      bool occupied=false;for(auto& e:_tracks)occupied=occupied||e.second.leftStick;
      if(occupied)t.ignored=true;
      else{
        t.leftStick=true;t.start=CGPointMake(_stickX*self.bounds.size.width,_stickY*self.bounds.size.height);
        _stickRing.bounds=CGRectMake(0,0,_stickRadius*2,_stickRadius*2);_stickRing.center=t.start;
        _stickKnob.bounds=CGRectMake(0,0,_stickRadius*.7,_stickRadius*.7);_stickKnob.center=t.start;
        _stickRing.hidden=_stickKnob.hidden=NO;[self updateMovement:p start:t.start];
      }
    }else t.camera=true;
    _tracks[(__bridge void*)touch]=t;
  }
}
- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_layout != g_context.load() || _paused != g_paused.load()) { [self rebuild]; return; }
  for(UITouch* touch in touches){
    auto it=_tracks.find((__bridge void*)touch);if(it==_tracks.end())continue;
    Track& t=it->second;t.at=[touch locationInView:self];
    if(_editing){
      if(t.control==-3||t.control==-4){
        GtaivTrainerOverlayMoveSelected((int)t.control,t.at.x+t.offset.x,t.at.y+t.offset.y);
      }else if(t.control>=0){
        UIView* v=_views[t.control];CGFloat half=v.bounds.size.width*.5;
        v.center=CGPointMake(std::clamp(t.at.x+t.offset.x,half,self.bounds.size.width-half),
          std::clamp(t.at.y+t.offset.y,half,self.bounds.size.height-half));
      }else if(t.leftStick){
        _stickX=std::clamp<CGFloat>((t.at.x+t.offset.x)/self.bounds.size.width,.05,.49);
        _stickY=std::clamp<CGFloat>((t.at.y+t.offset.y)/self.bounds.size.height,.05,.95);
        _stickRing.center=CGPointMake(_stickX*self.bounds.size.width,_stickY*self.bounds.size.height);
      }
      continue;
    }
    if (t.pausePointer) {
      std::lock_guard<std::mutex> lock(g_pointerLock);
      if (g_pointer.tracking) g_pointer.latest=Finger(t.at,self.bounds.size);
      continue;
    }
    if(t.control>=0){
      // Mouse controls can also drag the pointer. In menus, keep pointer motion
      // at a 1:1 touch scale and synchronize the absolute touch position so the
      // next menu tap does not start from a stale cursor estimate.
      if(_defs[(NSUInteger)t.control].kind==kMouseButton) {
        if (_layout == kMenu) [self moveMenuPointer:t.at];
        else MoveMouse(t.at.x-t.last.x,t.at.y-t.last.y,_sensitivity);
      }
      t.last=t.at;
      continue;
    }
    if (t.menuClick) {
      [self moveMenuPointer:t.at];
      t.last = t.at;
      continue;
    }
    if(t.leftStick&&!t.ignored)[self updateMovement:t.at start:t.start];
    else if(t.camera)MoveMouse(t.at.x-t.last.x,t.at.y-t.last.y,_sensitivity);
    t.last=t.at;
  }
}
- (void)endTouches:(NSSet<UITouch*>*)touches {
  if (_layout != g_context.load() || _paused != g_paused.load()) { [self rebuild]; return; }
  for(UITouch* touch in touches){
    auto it=_tracks.find((__bridge void*)touch);if(it==_tracks.end())continue;
    Track t=it->second;_tracks.erase(it);
    if(_editing){
      if(t.control==-3||t.control==-4)GtaivTrainerOverlaySaveSelected((int)t.control);
      else if(t.control>=0)[self saveControl:(NSUInteger)t.control];
      else if(t.leftStick){
        [NSUserDefaults.standardUserDefaults setDouble:_stickX forKey:@"GtaivPCTouchStickX"];
        [NSUserDefaults.standardUserDefaults setDouble:_stickY forKey:@"GtaivPCTouchStickY"];
      }
      continue;
    }
    if (t.pausePointer) {
      std::lock_guard<std::mutex> lock(g_pointerLock);
      if (touch.phase!=UITouchPhaseEnded) g_pointer.reset(SetMouseButton);
      else if (g_pointer.tracking) {
        g_pointer.latest=Finger([touch locationInView:self],self.bounds.size);
        g_pointer.ended=true;
      }
      continue;
    }
    if (_layout == kMenu && touch.phase == UITouchPhaseEnded &&
        (t.menuClick || (t.control>=0 && _defs[(NSUInteger)t.control].kind==kMouseButton)))
      [self moveMenuPointer:[touch locationInView:self]];
    if(t.control>=0)[self press:t.control down:false];
    if(t.menuClick)[self setMouseInput:MOUSE_LEFT down:false];
    if(t.leftStick&&!t.ignored){
      if(_moveW)[self setKeyInput:'W' down:false];if(_moveA)[self setKeyInput:'A' down:false];
      if(_moveS)[self setKeyInput:'S' down:false];if(_moveD)[self setKeyInput:'D' down:false];
      _moveW=_moveA=_moveS=_moveD=false;_stickRing.hidden=_stickKnob.hidden=YES;
    }
  }
}
- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {[self endTouches:touches];}
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {[self endTouches:touches];}
- (void)tick {
  int wanted=g_context.load();
  if(wanted!=_layout || _paused!=g_paused.load() || _views.count==0)[self rebuild];
  if(_editing)return;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  if(_layout>=0&&_views.count==0)[self rebuild];
  [self layoutTools];
}
@end

@interface GtaivPCTouchDriver : NSObject
@property(strong) GtaivPCTouchView* view;
- (void)frame:(CADisplayLink*)link;
@end
@implementation GtaivPCTouchDriver
- (void)frame:(CADisplayLink*)link {
  if(!(SDL_WasInit(SDL_INIT_VIDEO)&SDL_INIT_VIDEO))return;
  if(!self.view){
    UIWindow* window=nil;
    for(UIScene* scene in UIApplication.sharedApplication.connectedScenes)
      if([scene isKindOfClass:UIWindowScene.class])
        for(UIWindow* w in ((UIWindowScene*)scene).windows)
          if(w.isKeyWindow&&w.rootViewController.view)window=w;
    if(!window)return;
    UIView* top=window.rootViewController.view;
    self.view=[[GtaivPCTouchView alloc]initWithFrame:top.bounds];
    [top addSubview:self.view];
  }
  [self.view tick];
  GtaivTrainerOverlayBringToFront();
}
@end

void GtaivTouchStart() {
  GtaivTrainerOverlayStart();
  static GtaivPCTouchDriver* driver=[GtaivPCTouchDriver new];
  CADisplayLink* link=[CADisplayLink displayLinkWithTarget:driver selector:@selector(frame:)];
  link.preferredFrameRateRange=CAFrameRateRangeMake(30,60,60);
  [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
void GtaivTouchContext(bool in_game,bool in_vehicle,bool menu) {
  g_context.store(!in_game||menu?kMenu:in_vehicle?kInVehicle:kOnFoot);
}

bool GtaivPauseSync(bool paused) {
  if (!paused && !g_paused.load()) return false;
  std::lock_guard<std::mutex> lock(g_pointerLock);
  if (paused!=g_pointer.active) {
    g_pointer.reset(SetMouseButton);
    g_pointer={};
    g_pointer.active=paused;
    g_paused.store(paused);
  }
  return paused && g_pointer.tracking;
}

void GtaivPauseSample(float x,float y,int w,int h) {
  std::lock_guard<std::mutex> lock(g_pointerLock);
  g_pointer.frame(x,y,w,h,[](int dx,int dy){ MoveMouse(dx,dy,1.0); },SetMouseButton);
}
