// Touch controls on the iPad: an overlay on the game's view that drives a
// virtual gamepad, which the game reads like any other (xinput.cpp). One
// layout on foot, one in a vehicle, one in the menus (bench.cpp says which).
// The left half of the screen is a stick that appears under the finger, the
// right half moves the camera, the rest are buttons. A real controller hides
// it all and takes the virtual one's place; GTAIV_TOUCH=0 turns it off.

#import <UIKit/UIKit.h>

#include <SDL3/SDL.h>

#include <algorithm>
#include <cstring>
#include <cstdlib>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <cstdio>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

#include "trainer_vehicles.h"
#include "trainer_vehicle_extra_labels.h"
#include "trainer_glass_metal.h"
#include "trainer_neon_profiles.h"
#include "trainer_neon_denylist.h"
#include "trainer_neon_vehicle_catalog.h"
#include "trainer_neon_storage.h"

extern "C" int GtaivTrainerCurrentVehicleExtraMask();
extern "C" int GtaivTrainerCurrentVehicleExtraActiveMask();
extern "C" int GtaivTrainerCurrentVehicleEngineLevel();
extern "C" int GtaivTrainerCurrentVehicleBrakeLevel();
extern "C" int GtaivTrainerCurrentVehicleSuspensionLevel();
extern "C" int GtaivTrainerCurrentVehicleTractionLevel();
extern "C" uint32_t GtaivTrainerCurrentVehicleModelHash();
extern "C" bool GtaivTrainerCurrentVehicleNeonBounds(uint32_t modelHash,
                                                        float bounds[6]);

static UIVisualEffect* TrainerLiquidGlassEffect(UIColor* tint, BOOL interactive) {
  if (@available(iOS 26.0, *)) {
    UIGlassEffect* glass = [UIGlassEffect effectWithStyle:UIGlassEffectStyleClear];
    glass.tintColor = tint;
    glass.interactive = interactive;
    return glass;
  }
  return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
}

namespace {

// PC-touch builds use this overlay only for the trainer. The keyboard/mouse
// overlay remains the sole gameplay-control surface.
bool g_trainer_only = false;

enum Context { kOnFoot, kInVehicle, kMenu };
std::atomic<int> g_context{kMenu};

// What a button presses: an SDL gamepad button, or a trigger.
constexpr int kLeftTrigger = -1, kRightTrigger = -2;

// x and y on the layouts' 2732 x 2048 screen, y up from the bottom edge; r on
// its 2x scale.
enum ControlKind { kButtonControl = 0, kRightStickControl = 1 };

struct Def {
  std::string label;
  float x, y, r;
  int press;
  bool main;
  ControlKind kind = kButtonControl;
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

const std::vector<Def>& ControlCatalog() {
  static const std::vector<Def> catalog = {
      {"A",0,0,58,A,false}, {"B",0,0,58,B,false},
      {"X",0,0,58,X,false}, {"Y",0,0,58,Y,false},
      {"L1",0,0,58,LB,false}, {"L2",0,0,58,kLeftTrigger,false},
      {"LT",0,0,58,kLeftTrigger,false}, {"L3",0,0,58,LS,false},
      {"R1",0,0,58,RB,false}, {"R2",0,0,58,kRightTrigger,false},
      {"RT",0,0,58,kRightTrigger,false}, {"R3",0,0,58,RS,false},
      {"D-Up",0,0,58,UP,false}, {"D-Down",0,0,58,DOWN,false},
      {"D-Left",0,0,58,LEFT,false}, {"D-Right",0,0,58,RIGHT,false},
      {"START",0,0,58,START,false}, {"SELECT",0,0,58,BACK,false},
      {"Right Stick",0,0,112,0,false,kRightStickControl}
  };
  return catalog;
}

constexpr CGFloat kDefaultStickRadius = 32;
constexpr NSInteger kRightStickKnobTag = 9401;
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

namespace {
// UIKit is the single producer and GTA IV's frame loop is the single consumer.
// A bounded SPSC ring preserves rapid taps instead of overwriting pending commands.
constexpr unsigned kTrainerQueueCapacity = 32;
static_assert((kTrainerQueueCapacity & (kTrainerQueueCapacity - 1)) == 0,
              "trainer queue capacity must be a power of two");
std::array<int, kTrainerQueueCapacity> g_trainer_commands{};
std::atomic<unsigned> g_trainer_head{0};
std::atomic<unsigned> g_trainer_tail{0};
// Vehicle requests have a separate SPSC queue: TrainerFrame owns ordinary
// trainer commands, while ApplyTrainer consumes vehicle requests on the
// script VM thread. Neither consumer can steal the other's commands.
std::array<int, kTrainerQueueCapacity> g_trainer_vehicle_commands{};
std::atomic<unsigned> g_trainer_vehicle_head{0};
std::atomic<unsigned> g_trainer_vehicle_tail{0};
}

extern "C" bool GtaivTrainerQueueCommand(int command) {
  if (command <= 0) return false;
  const bool vehicle_command = command >= 1000;
  auto& commands = vehicle_command ? g_trainer_vehicle_commands : g_trainer_commands;
  auto& head_ref = vehicle_command ? g_trainer_vehicle_head : g_trainer_head;
  auto& tail_ref = vehicle_command ? g_trainer_vehicle_tail : g_trainer_tail;
  const unsigned head = head_ref.load(std::memory_order_relaxed);
  const unsigned next = (head + 1) & (kTrainerQueueCapacity - 1);
  if (next == tail_ref.load(std::memory_order_acquire)) {
    // Queue full: reject the newest tap rather than corrupting older commands.
    if (vehicle_command)
      std::fprintf(stderr, "gtaiv: trainer: vehicle UI queue command=%d accepted=0 (full)\\n", command);
    return false;
  }
  commands[head] = command;
  head_ref.store(next, std::memory_order_release);
  if (vehicle_command)
    std::fprintf(stderr, "gtaiv: trainer: vehicle UI queue command=%d accepted=1\\n", command);
  return true;
}

extern "C" int GtaivTrainerLoadSetting(int key, int fallback) {
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSString* name = [NSString stringWithFormat:@"GtaivTrainerSetting_%d", key];
  return [defaults objectForKey:name] ? (int)[defaults integerForKey:name] : fallback;
}

extern "C" void GtaivTrainerSaveSetting(int key, int value) {
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSString* name = [NSString stringWithFormat:@"GtaivTrainerSetting_%d", key];
  [defaults setInteger:value forKey:name];
}


#include "trainer_neon_storage.h"

// Profiles are stored by GTA model hash, with each zone kept as an independent
// array of XYZ triples. The game thread only copies bounded POD data across
// this bridge; Foundation objects never escape this Objective-C++ file.
extern "C" bool GtaivTrainerNeonProfileCounts(uint32_t modelHash,
                                               size_t counts[4]) {
  if (!modelHash || !counts) return false;
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSDictionary* root = [defaults dictionaryForKey:@"GtaivTrainerNeonProfilesV1"];
  NSString* modelKey = [NSString stringWithFormat:@"%08X", modelHash];
  NSDictionary* model = [root[modelKey] isKindOfClass:NSDictionary.class] ? root[modelKey] : nil;
  if (!model) return false;
  static NSString* const zoneKeys[] = {@"front", @"left", @"right", @"rear"};
  size_t total = 0;
  for (size_t z = 0; z < 4; ++z) {
    id raw = model[zoneKeys[z]];
    if (![raw isKindOfClass:NSArray.class]) return false;
    NSArray* points = (NSArray*)raw;
    if (points.count > recomp::gen::trainer::neon::kMaxProfilePointsPerZone)
      return false;
    counts[z] = points.count;
    total += counts[z];
  }
  return total != 0;
}

extern "C" bool GtaivTrainerLoadNeonProfile(uint32_t modelHash, float* xyz,
                                              size_t capacity,
                                              const size_t counts[4]) {
  if (!modelHash || !xyz || !counts) return false;
  size_t total = 0;
  for (size_t z = 0; z < 4; ++z) {
    if (counts[z] > recomp::gen::trainer::neon::kMaxProfilePointsPerZone)
      return false;
    total += counts[z];
  }
  if (!total || total > capacity) return false;
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSDictionary* root = [defaults dictionaryForKey:@"GtaivTrainerNeonProfilesV1"];
  NSString* modelKey = [NSString stringWithFormat:@"%08X", modelHash];
  NSDictionary* model = [root[modelKey] isKindOfClass:NSDictionary.class] ? root[modelKey] : nil;
  if (!model) return false;
  static NSString* const zoneKeys[] = {@"front", @"left", @"right", @"rear"};
  size_t cursor = 0;
  for (size_t z = 0; z < 4; ++z) {
    id raw = model[zoneKeys[z]];
    if (![raw isKindOfClass:NSArray.class] || [(NSArray*)raw count] != counts[z])
      return false;
    for (id value in (NSArray*)raw) {
      if (![value isKindOfClass:NSArray.class] || [(NSArray*)value count] != 3)
        return false;
      for (NSUInteger axis = 0; axis < 3; ++axis) {
        id component = value[axis];
        if (![component isKindOfClass:NSNumber.class]) return false;
        const float v = [component floatValue];
        if (!std::isfinite(v)) return false;
        xyz[cursor++] = v;
      }
    }
  }
  return true;
}

extern "C" bool GtaivTrainerSaveNeonProfile(uint32_t modelHash,
                                              const float* xyz,
                                              const size_t counts[4]) {
  if (!modelHash || !xyz || !counts) return false;
  size_t total = 0;
  for (size_t z = 0; z < 4; ++z) {
    if (counts[z] > recomp::gen::trainer::neon::kMaxProfilePointsPerZone)
      return false;
    total += counts[z];
  }
  if (!total) return false;
  NSMutableDictionary* model = [NSMutableDictionary dictionary];
  static NSString* const zoneKeys[] = {@"front", @"left", @"right", @"rear"};
  size_t cursor = 0;
  for (size_t z = 0; z < 4; ++z) {
    NSMutableArray* points = [NSMutableArray arrayWithCapacity:counts[z]];
    for (size_t i = 0; i < counts[z]; ++i) {
      const float x = xyz[cursor++], y = xyz[cursor++], zc = xyz[cursor++];
      if (!std::isfinite(x) || !std::isfinite(y) || !std::isfinite(zc))
        return false;
      [points addObject:@[@(x), @(y), @(zc)]];
    }
    model[zoneKeys[z]] = points;
  }
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary* root = [[defaults dictionaryForKey:@"GtaivTrainerNeonProfilesV1"] mutableCopy];
  if (!root) root = [NSMutableDictionary dictionary];
  root[[NSString stringWithFormat:@"%08X", modelHash]] = model;
  [defaults setObject:root forKey:@"GtaivTrainerNeonProfilesV1"];
  return true;
}

extern "C" bool GtaivTrainerDeleteNeonProfile(uint32_t modelHash) {
  if (!modelHash) return false;
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary* root = [[defaults dictionaryForKey:@"GtaivTrainerNeonProfilesV1"] mutableCopy];
  NSString* key = [NSString stringWithFormat:@"%08X", modelHash];
  if (!root || !root[key]) return false;
  [root removeObjectForKey:key];
  [defaults setObject:root forKey:@"GtaivTrainerNeonProfilesV1"];
  return true;
}

extern "C" float GtaivTrainerLoadNeonHeightOffset(uint32_t modelHash) {
  if (!modelHash) return 0.0f;
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSDictionary* root = [defaults dictionaryForKey:@"GtaivTrainerNeonHeightOffsetsV1"];
  id raw = root[[NSString stringWithFormat:@"%08X", modelHash]];
  if (![raw isKindOfClass:NSNumber.class]) return 0.0f;
  const float value = [(NSNumber*)raw floatValue];
  if (!std::isfinite(value)) return 0.0f;
  return std::clamp(value, -0.5f, 0.5f);
}

extern "C" bool GtaivTrainerSaveNeonHeightOffset(uint32_t modelHash,
                                                   float offset) {
  if (!modelHash || !std::isfinite(offset)) return false;
  const float value = std::clamp(offset, -0.5f, 0.5f);
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary* root =
      [[defaults dictionaryForKey:@"GtaivTrainerNeonHeightOffsetsV1"] mutableCopy];
  if (!root) root = [NSMutableDictionary dictionary];
  root[[NSString stringWithFormat:@"%08X", modelHash]] = @(value);
  [defaults setObject:root forKey:@"GtaivTrainerNeonHeightOffsetsV1"];
  return true;
}

extern "C" bool GtaivTrainerLoadNeonModelSettings(uint32_t modelHash,
    int* enabled, float* intensity, int* red, int* green, int* blue) {
  if (!modelHash) return false;
  if (enabled) *enabled = 1;
  if (intensity) *intensity = 40.0f;
  if (red) *red = 0;
  if (green) *green = 100;
  if (blue) *blue = 255;
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSDictionary* root = [defaults dictionaryForKey:@"GtaivTrainerNeonModelSettingsV1"];
  id raw = root[[NSString stringWithFormat:@"%08X", modelHash]];
  if (![raw isKindOfClass:NSDictionary.class]) return false;
  NSDictionary* value = (NSDictionary*)raw;
  NSNumber* e = value[@"enabled"];
  NSNumber* i = value[@"intensity"];
  NSNumber* r = value[@"red"];
  NSNumber* g = value[@"green"];
  NSNumber* b = value[@"blue"];
  if (![e isKindOfClass:NSNumber.class] ||
      ![i isKindOfClass:NSNumber.class] ||
      ![r isKindOfClass:NSNumber.class] ||
      ![g isKindOfClass:NSNumber.class] ||
      ![b isKindOfClass:NSNumber.class]) return false;
  const float iv = i.floatValue;
  if (!std::isfinite(iv) || iv < 0.0f || iv > 255.0f) return false;
  if (enabled) *enabled = e.boolValue ? 1 : 0;
  if (intensity) *intensity = iv;
  if (red) *red = std::clamp(r.intValue, 0, 255);
  if (green) *green = std::clamp(g.intValue, 0, 255);
  if (blue) *blue = std::clamp(b.intValue, 0, 255);
  return true;
}

extern "C" bool GtaivTrainerSaveNeonModelSettings(uint32_t modelHash,
    int enabled, float intensity, int red, int green, int blue) {
  if (!modelHash || !std::isfinite(intensity) ||
      intensity < 0.0f || intensity > 255.0f) return false;
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary* root =
      [[defaults dictionaryForKey:@"GtaivTrainerNeonModelSettingsV1"] mutableCopy];
  if (!root) root = [NSMutableDictionary dictionary];
  root[[NSString stringWithFormat:@"%08X", modelHash]] = @{
    @"enabled": @(enabled != 0),
    @"intensity": @(intensity),
    @"red": @(std::clamp(red, 0, 255)),
    @"green": @(std::clamp(green, 0, 255)),
    @"blue": @(std::clamp(blue, 0, 255))
  };
  [defaults setObject:root forKey:@"GtaivTrainerNeonModelSettingsV1"];
  return true;
}

extern "C" int GtaivTrainerTakeCommand() {
  const unsigned tail = g_trainer_tail.load(std::memory_order_relaxed);
  if (tail == g_trainer_head.load(std::memory_order_acquire)) return 0;
  const int command = g_trainer_commands[tail];
  g_trainer_tail.store((tail + 1) & (kTrainerQueueCapacity - 1),
                       std::memory_order_release);
  return command;
}

extern "C" int GtaivTrainerTakeVehicleCommand() {
  const unsigned tail = g_trainer_vehicle_tail.load(std::memory_order_relaxed);
  if (tail == g_trainer_vehicle_head.load(std::memory_order_acquire)) return 0;
  const int command = g_trainer_vehicle_commands[tail];
  g_trainer_vehicle_tail.store((tail + 1) & (kTrainerQueueCapacity - 1),
                               std::memory_order_release);
  return command;
}

@interface GtaivPadControlPicker : UITableViewController <UISearchResultsUpdating>
@property(nonatomic,copy) NSArray<NSString*>* itemTitles;
@property(nonatomic,strong) NSArray<NSNumber*>* visibleItems;
@property(nonatomic,strong) UISearchController* searchController;
@property(nonatomic,copy) void (^selectionHandler)(NSInteger);
- (instancetype)initWithTitles:(NSArray<NSString*>*)titles;
@end

@implementation GtaivPadControlPicker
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
// Cache a small set of decoded cards. Prefer actual photos from enabled
// replacement packs, in the same folder order as the game loader.
static UIImage* VehicleCardImage(NSString* key, NSString* path, NSString** pack) {
  static NSDictionary* models;
  static NSDictionary* enabled;
  static NSCache<NSString*,UIImage*>* images;
  static NSMutableSet* stockCards;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    stockCards=[NSMutableSet new];
    images=[NSCache new]; images.countLimit=12;
    NSMutableDictionary* source=[NSMutableDictionary dictionary];
    NSString* file=[NSBundle.mainBundle pathForResource:@"manifest" ofType:@"json" inDirectory:@"VehicleImages"];
    NSData* bytes=file ? [NSData dataWithContentsOfFile:file] : nil;
    if(bytes) for(NSDictionary* row in [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil])
      source[row[@"model_hash"]]=[[row[@"source_model"] stringByDeletingPathExtension] lowercaseString];
    models=source;
    NSMutableDictionary* packs=[NSMutableDictionary dictionary];
    NSString* root=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/gtaiv/drive_c/mods"];
    NSArray* dirs=[NSFileManager.defaultManager contentsOfDirectoryAtPath:root error:nil];
    if([NSUserDefaults.standardUserDefaults boolForKey:@"Mods"])
    for(NSString* dir in [dirs sortedArrayUsingComparator:^NSComparisonResult(id lhs, id rhs) {
      int order=std::strcmp([lhs UTF8String],[rhs UTF8String]);
      return order<0 ? NSOrderedAscending : order>0 ? NSOrderedDescending : NSOrderedSame;
    }]) {
      if([dir hasPrefix:@"."]) continue;
      NSString* folder=[root stringByAppendingPathComponent:dir];
      NSString* names=[NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@".vehicles"] encoding:NSUTF8StringEncoding error:nil];
      for(NSString* idName in [names componentsSeparatedByString:@"\n"])
        if(idName.length) packs[idName]=folder;
    }
    enabled=packs;
  });
  NSString* model=models[key];
  NSString* folder=model ? enabled[model] : nil;
  *pack=folder.lastPathComponent;
  if(folder && ![NSFileManager.defaultManager fileExistsAtPath:[[folder stringByAppendingPathComponent:@".photos"] stringByAppendingPathComponent:model]])
    *pack=[*pack stringByAppendingString:@" · стандартное превью"];
  UIImage* cached=[images objectForKey:key];
  if(cached) {
    if(folder && [stockCards containsObject:key]) *pack=[*pack stringByAppendingString:@" · стандартное превью"];
    return cached;
  }
  UIImage* result=nil;
  if(folder) {
    NSString* photo=[[folder stringByAppendingPathComponent:@".photos"] stringByAppendingPathComponent:model];
    UIImage* raw=[UIImage imageWithContentsOfFile:photo];
    if(raw) result=[raw imageByPreparingThumbnailOfSize:CGSizeMake(720,440)];
  }
  if(!result && path) {
    [stockCards addObject:key];
    UIImage* base=[UIImage imageWithContentsOfFile:path];
    if(!base) return nil;
    // Keep windows, tyres, lights and alpha. Colour only neutral body highlights.
    size_t w=CGImageGetWidth(base.CGImage),h=CGImageGetHeight(base.CGImage);
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(nullptr,w,h,8,w*4,space,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if(!ctx) return base;
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),base.CGImage);
    auto* pixels=static_cast<uint8_t*>(CGBitmapContextGetData(ctx));
    static constexpr int paints[][3]={{250,96,23},{181,34,32},{47,128,201},{208,156,62},{42,141,111},{137,109,184}};
    const auto& paint=paints[std::strtoul(key.UTF8String,nullptr,16)%6];
    for(size_t i=0;i<w*h;++i) {
      auto* rgb=pixels+i*4;
      int lo=std::min({rgb[0],rgb[1],rgb[2]}), hi=std::max({rgb[0],rgb[1],rgb[2]});
      if(hi-lo>16 || lo<75 || rgb[3]<240) continue;
      int weight=std::min({180,(lo-75)*4,(255-hi)*4});
      for(int j=0;j<3;++j) rgb[j]=uint8_t(rgb[j]*(65536-weight*(255-paint[j]))/65536);
    }
    CGImageRef frame=CGBitmapContextCreateImage(ctx);
    if(frame) { result=[UIImage imageWithCGImage:frame]; CGImageRelease(frame); }
    CGContextRelease(ctx);
    if(!result) result=base;

  }
  if(result) [images setObject:result forKey:key];
  return result;
}

@interface LibertyTrainerScroll : UIScrollView
@end
@implementation LibertyTrainerScroll
- (BOOL)touchesShouldCancelInContentView:(UIView*)view {
  return [view isKindOfClass:UIControl.class] || [super touchesShouldCancelInContentView:view];
}
@end

@interface GtaivGlassSwitch : UIControl
@property(nonatomic, getter=isOn) BOOL on;
- (void)setOn:(BOOL)on animated:(BOOL)animated;
@end

@implementation GtaivGlassSwitch {
  UIView* _track;
  UIView* _thumb;
  UIVisualEffectView* _thumbGlass;
  UILabel* _state;
}
- (instancetype)initWithFrame:(CGRect)frame {
  if ((self=[super initWithFrame:frame])) {
    self.backgroundColor=UIColor.clearColor;
    self.accessibilityTraits=UIAccessibilityTraitButton;
    _track=[UIView new];
    _track.userInteractionEnabled=NO;
    _track.layer.cornerRadius=15;
    _track.layer.borderWidth=1;
    [self addSubview:_track];
    _thumb=[UIView new];
    _thumb.userInteractionEnabled=NO;
    _thumb.layer.cornerRadius=11;
    _thumb.layer.shadowColor=UIColor.blackColor.CGColor;
    _thumb.layer.shadowOpacity=0.28;
    _thumb.layer.shadowRadius=4;
    _thumb.layer.shadowOffset=CGSizeMake(0,2);
    _thumbGlass = [[UIVisualEffectView alloc] initWithEffect:
        TrainerLiquidGlassEffect([UIColor colorWithWhite:0.96 alpha:0.90], YES)];
    _thumbGlass.userInteractionEnabled = NO;
    _thumbGlass.layer.cornerRadius = 11;
    _thumbGlass.clipsToBounds = YES;
    [_thumb addSubview:_thumbGlass];
    [self addSubview:_thumb];
    _state=[UILabel new];
    _state.font=[UIFont systemFontOfSize:8 weight:UIFontWeightHeavy];
    _state.textAlignment=NSTextAlignmentCenter;
    _state.userInteractionEnabled=NO;
    [self addSubview:_state];
    [self addTarget:self action:@selector(toggleValue) forControlEvents:UIControlEventTouchUpInside];
    [self setOn:NO animated:NO];
  }
  return self;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  const CGFloat h=30, w=54, x=(CGRectGetWidth(self.bounds)-w)*0.5, y=(CGRectGetHeight(self.bounds)-h)*0.5;
  _track.frame=CGRectMake(x,y,w,h);
  _thumb.bounds=CGRectMake(0,0,22,22);
  _thumbGlass.frame=_thumb.bounds;
  _thumb.center=CGPointMake(self.isOn ? x+w-15 : x+15,y+h*0.5);
  _state.frame=CGRectMake(x+3,y+1,w-6,h-2);
  _state.text=self.isOn ? @"ON" : @"OFF";
  _state.textColor=self.isOn ? [UIColor colorWithWhite:1 alpha:0.92] : [UIColor colorWithWhite:0.86 alpha:0.72];
  _state.textAlignment=self.isOn ? NSTextAlignmentLeft : NSTextAlignmentRight;
  _state.alpha=0.9;
  _thumb.backgroundColor=UIColor.clearColor;
  _thumb.layer.borderWidth=0.7;
  _thumb.layer.borderColor=[UIColor colorWithWhite:1 alpha:0.76].CGColor;
  _thumbGlass.effect=TrainerLiquidGlassEffect(
      self.isOn ? [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.88]
                : [UIColor colorWithWhite:0.80 alpha:0.56], YES);
}
- (void)setOn:(BOOL)on { [self setOn:on animated:NO]; }
- (void)setOn:(BOOL)on animated:(BOOL)animated {
  _on=on;
  _track.backgroundColor=on ? [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.72] : [UIColor colorWithWhite:1 alpha:0.10];
  _track.layer.borderColor=on ? [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.95].CGColor : [UIColor colorWithWhite:1 alpha:0.34].CGColor;
  _track.layer.shadowColor=[UIColor colorWithRed:1 green:.31 blue:.055 alpha:1].CGColor;
  _track.layer.shadowOpacity=on ? 0.75 : 0.0;
  _track.layer.shadowRadius=on ? 9 : 0;
  _track.layer.shadowOffset=CGSizeZero;
  [self setNeedsLayout];
  if (animated) [UIView animateWithDuration:0.18 animations:^{ [self layoutIfNeeded]; }];
  else [self layoutIfNeeded];
  self.accessibilityLabel=on ? @"Включено" : @"Выключено";
}
- (void)toggleValue { [self setOn:!self.isOn animated:YES]; [self sendActionsForControlEvents:UIControlEventValueChanged]; }
@end

@interface GtaivTouchView : UIView <UIColorPickerViewControllerDelegate>
- (void)suspendForRealController;
- (void)fadeTrainerButton;
- (void)revealTrainerButton;
- (void)setTrainerButtonGlassTintAlpha:(CGFloat)alpha;
- (void)updateVehicleCard;
- (void)previousVehicleCard;
- (void)nextVehicleCard;
- (void)showNeonProfileEditor;
- (void)showNeonHeightOffsetEditorForModel:(uint32_t)modelHash;
- (void)showNeonModelSettingsEditorForModel:(uint32_t)modelHash;
- (void)showNeonProfileZone:(NSUInteger)zone modelHash:(uint32_t)modelHash zones:(NSMutableArray*)zones;
- (void)showNeonPointEditor:(NSUInteger)index zone:(NSUInteger)zone
                  modelHash:(uint32_t)modelHash zones:(NSMutableArray*)zones;
- (BOOL)saveNeonProfileModel:(uint32_t)modelHash zones:(NSArray*)zones;
- (UIViewController*)trainerPresenter;
- (void)setPCTrainerEditing:(BOOL)editing;
- (int)selectPCTrainerElementAt:(CGPoint)point center:(CGPoint*)center;
- (void)movePCTrainerElement:(int)selection center:(CGPoint)center;
- (void)savePCTrainerElement:(int)selection;
- (BOOL)resizePCTrainerElement:(int)selection increase:(BOOL)increase;
- (BOOL)changePCTrainerElementOpacity:(int)selection increase:(BOOL)increase;
@end

@implementation GtaivTouchView {
  struct Track {
    int button = -1;  // index in the layout; else the stick (left) or the camera (right)
    bool left = false;
    bool right = false;       // invisible raw camera swipe
    bool rightStick = false;  // added, visible right analog stick
    bool ignored = false;     // a second finger cannot steal an occupied stick
    bool leftStickHandle = false;
    CGPoint start{}, at{}, last{};
    CGPoint buttonOffset{};
  };
  std::unordered_map<void*, Track> _tracks;
  NSMutableArray<UIView*>* _buttons;
  std::vector<Def> _defs;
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
  CGFloat _leftStickX;
  CGFloat _leftStickY;
  CGFloat _lookSensitivity;
  UIButton* _sensDown;
  UIButton* _sensUp;
  UILabel* _sensLabel;
  NSInteger _selectedButton;
  UIButton* _editToggle;
  UIButton* _smaller;
  UIButton* _larger;
  UIButton* _addButton; UIButton* _deleteButton; UIButton* _opacityDown; UIButton* _opacityUp; UIButton* _resetLayout;
  UIButton* _trainerButton;
  GtaivTrainerGlassMetalView* _trainerGlassMetalView;
  UIView* _trainerButtonGlow;
  UIVisualEffectView* _trainerButtonGlass;
  CGPoint _trainerDragOffset;
  BOOL _trainerDragging;
  BOOL _trainerMoved;
  UIView* _trainerPanel;
  UIVisualEffectView* _trainerGlass;
  CGFloat _trainerButtonBaseAlpha, _trainerPanelBaseAlpha, _trainerPanelScale, _trainerButtonSide;
  BOOL _trainerPanelWasHidden, _pcTrainerEditing;
  UIView* _wardrobe;
  UIScrollView* _wardrobeList;
  UIGlassContainerEffect* _trainerGlassContainer;
  UIVisualEffectView* _trainerMiddleGlass;
  NSUInteger _trainerButtonPulseGeneration;
  UIView* _trainerDetailPanel;
  UIImageView* _trainerDetailIcon;
  UILabel* _trainerDetailTitle;
  UILabel* _trainerDetailText;
  UILabel* _trainerDetailHint;
  UILabel* _trainerTitleLabel;
  UILabel* _trainerStatusLabel;
  UIVisualEffectView* _trainerHeaderGlass;
  UIVisualEffectView* _trainerSidebarGlass;
  UIVisualEffectView* _trainerDetailGlass;
  UIButton* _godModeButton;
  UIButton* _healButton;
  UIButton* _armorButton;
  UIButton* _clearWantedButton;
  UIButton* _weaponPackButton;
  UIButton* _repairVehicleButton;
  UIButton* _vehiclesButton;
  UIButton* _spawnSelectedVehicleButton;
  BOOL _hasVehicleSelection;
  NSUInteger _selectedVehicleIndex;
  UIButton* _nextWeatherButton;
  UIButton* _cycleTimeButton;
  UIButton* _cycleWeaponButton;
  UIButton* _refillAmmoButton;
  UIButton* _setMoneyButton;
  UIButton* _teleportMarkerButton;
  UIButton* _advancedTrainerButton;
  UIScrollView* _trainerCategoryScroll;
  UIVisualEffectView* _trainerSelectionGlass;
  NSInteger _selectedTrainerCategory;
  NSMutableDictionary<NSString*, UIScrollView*>* _trainerCategoryPages;
  NSMutableArray<UIButton*>* _trainerCategoryButtons;
  UILabel* _trainerTuningPartsHeading;
  UILabel* _trainerTuningPartsStatus;
  UIView* _trainerHeader;
  UIButton* _vehiclePrevButton;
  UIButton* _vehicleNextButton;
  UIButton* _vehicleSpawnCardButton;
  UILabel* _vehicleIndexLabel;
  NSInteger _lastVehicleExtraMask;
  NSInteger _lastVehicleExtraActiveMask;
  NSInteger _lastVehicleEngineLevel;
  NSInteger _lastVehicleBrakeLevel;
  NSInteger _lastVehicleSuspensionLevel;
  NSInteger _lastVehicleTractionLevel;
  uint32_t _lastVehicleExtraModelHash;
  // Vehicle selection is stored until the user confirms spawning.
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    _lastVehicleExtraMask = -1;
    _lastVehicleExtraActiveMask = -1;
    _lastVehicleEngineLevel = -1;
    _lastVehicleBrakeLevel = -1;
    _lastVehicleSuspensionLevel = -1;
    _lastVehicleTractionLevel = -1;
    _lastVehicleExtraModelHash = 0;
    self.backgroundColor = UIColor.clearColor;
    _trainerGlassMetalView = [[GtaivTrainerGlassMetalView alloc] initWithFrame:self.bounds];
    _trainerGlassMetalView.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self insertSubview:_trainerGlassMetalView atIndex:0];
    self.multipleTouchEnabled = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _buttons = [NSMutableArray array];
    _layout = -1;
    _ring = [self circle:NO];
    _knob = [self circle:NO];
    _stickRadius = [[NSUserDefaults standardUserDefaults] doubleForKey:@"GtaivTouchStickRadius"];
    // 42pt was the old oversized default; migrate it to the more compact size.
    if (_stickRadius < 24 || _stickRadius > 140 || std::abs(_stickRadius - 42.0) < 0.01) {
      _stickRadius = kDefaultStickRadius;
      [[NSUserDefaults standardUserDefaults] setDouble:_stickRadius forKey:@"GtaivTouchStickRadius"];
    }
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    _leftStickX = [defaults objectForKey:@"GtaivTouchLeftStickX"] ? [defaults doubleForKey:@"GtaivTouchLeftStickX"] : 0.25;
    _leftStickY = [defaults objectForKey:@"GtaivTouchLeftStickY"] ? [defaults doubleForKey:@"GtaivTouchLeftStickY"] : 0.70;
    _leftStickX = std::clamp<CGFloat>(_leftStickX, 0.05, 0.49);
    _leftStickY = std::clamp<CGFloat>(_leftStickY, 0.05, 0.95);
    _lookSensitivity = [[NSUserDefaults standardUserDefaults] doubleForKey:@"GtaivTouchLookSensitivity"];
    if (_lookSensitivity < 1 || _lookSensitivity > 30) _lookSensitivity = 1;
    _ring.hidden = _knob.hidden = YES;
    [self addSubview:_ring];
    [self addSubview:_knob];
    // The native camera swipe zone is intentionally invisible, including on touch.
    _lookRing = [self circle:NO];
    _lookKnob = [self circle:NO];
    _lookRing.hidden = _lookKnob.hidden = YES;
    _lookRing.userInteractionEnabled = _lookKnob.userInteractionEnabled = NO;
    _selectedButton = -1;
    _editToggle = [UIButton buttonWithType:UIButtonTypeSystem];
    if (@available(iOS 13.0, *)) [_editToggle setImage:[UIImage systemImageNamed:@"gearshape.fill"] forState:UIControlStateNormal];
    _editToggle.accessibilityLabel = @"Edit controls";
    _editToggle.tintColor = [UIColor colorWithWhite:1 alpha:0.9];
    _editToggle.backgroundColor = [UIColor colorWithWhite:0 alpha:0.24];
    _editToggle.layer.cornerRadius = 9;
    _editToggle.frame = CGRectMake(12, 12, 38, 38);
    [_editToggle addTarget:self action:@selector(toggleEditing) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_editToggle];

    _trainerButtonGlow = [UIView new];
    _trainerButtonGlow.userInteractionEnabled = NO;
    _trainerButtonGlow.backgroundColor =
        [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.22];
    _trainerButtonGlow.layer.cornerRadius = 26;
    _trainerButtonGlow.layer.borderWidth = 1.2;
    _trainerButtonGlow.layer.borderColor =
        [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.0].CGColor;
    _trainerButtonGlow.layer.shadowColor =
        [UIColor colorWithRed:1 green:.31 blue:.055 alpha:1].CGColor;
    _trainerButtonGlow.layer.shadowOpacity = 0.0;
    _trainerButtonGlow.layer.shadowRadius = 22;
    _trainerButtonGlow.layer.shadowOffset = CGSizeZero;
    [self addSubview:_trainerButtonGlow];

    _trainerButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_trainerButton setTitle:@"IV" forState:UIControlStateNormal];
    _trainerButton.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightHeavy];
    _trainerButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    [_trainerButton setTitleColor:[UIColor colorWithRed:1 green:.88 blue:.71 alpha:1] forState:UIControlStateNormal];
    _trainerButton.backgroundColor = [UIColor colorWithRed:.055 green:.022 blue:.012 alpha:.57];
    _trainerButton.layer.cornerRadius = 26;
    _trainerButton.layer.borderWidth = 1.0;
    _trainerButton.layer.borderColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.62].CGColor;
    _trainerButton.layer.shadowColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:1].CGColor;
    _trainerButton.layer.shadowOpacity = 0.20;
    _trainerButton.layer.shadowRadius = 11;
    _trainerButton.layer.shadowOffset = CGSizeZero;
    _trainerButtonGlass = [[UIVisualEffectView alloc] initWithEffect:
        TrainerLiquidGlassEffect([UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17], YES)];
    _trainerButtonGlass.frame = _trainerButton.bounds;
    _trainerButtonGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _trainerButtonGlass.userInteractionEnabled = NO;
    _trainerButtonGlass.layer.cornerRadius = 26;
    _trainerButtonGlass.layer.borderWidth = 0.8;
    _trainerButtonGlass.layer.borderColor =
        [UIColor colorWithWhite:1 alpha:0.48].CGColor;
    _trainerButtonGlass.clipsToBounds = YES;
    [_trainerButton insertSubview:_trainerButtonGlass atIndex:0];
    _trainerButtonGlass.hidden = YES;  // replaced by the live Metal refraction pass
    NSUserDefaults* trainerDefaults=[NSUserDefaults standardUserDefaults];
    _trainerButtonBaseAlpha=[trainerDefaults objectForKey:@"GtaivTrainerButtonOpacity"]?std::clamp<CGFloat>([trainerDefaults doubleForKey:@"GtaivTrainerButtonOpacity"],.08,1):.94;
    _trainerPanelBaseAlpha=[trainerDefaults objectForKey:@"GtaivTrainerPanelOpacity"]?std::clamp<CGFloat>([trainerDefaults doubleForKey:@"GtaivTrainerPanelOpacity"],.08,1):1;
    _trainerPanelScale=[trainerDefaults objectForKey:@"GtaivTrainerPanelScale"]?std::clamp<CGFloat>([trainerDefaults doubleForKey:@"GtaivTrainerPanelScale"],.62,1.25):1;
    _trainerButtonSide=[trainerDefaults objectForKey:@"GtaivTrainerButtonSize"]?std::clamp<CGFloat>([trainerDefaults doubleForKey:@"GtaivTrainerButtonSize"],36,100):52;
    _pcTrainerEditing=NO;
    _trainerButton.alpha=_trainerButtonBaseAlpha;
    [_trainerButton addTarget:self action:@selector(revealTrainerButton) forControlEvents:UIControlEventTouchDown];
    [_trainerButton addTarget:self action:@selector(pressTrainerButtonGlass) forControlEvents:UIControlEventTouchDown];
    [_trainerButton addTarget:self action:@selector(toggleTrainerPanel) forControlEvents:UIControlEventTouchUpInside];
    [_trainerButton addTarget:self action:@selector(releaseTrainerButtonGlass)
             forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    UILongPressGestureRecognizer* trainerHold = [[UILongPressGestureRecognizer alloc]
        initWithTarget:self action:@selector(handleTrainerLongPress:)];
    trainerHold.minimumPressDuration = 0.38;
    trainerHold.cancelsTouchesInView = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stopTrainerInteraction:) name:UIApplicationWillResignActiveNotification object:nil];
    [_trainerButton addGestureRecognizer:trainerHold];
    [self addSubview:_trainerButton];
    [self fadeTrainerButton];

    _trainerPanel = [UIView new];
    _trainerPanel.backgroundColor = UIColor.clearColor;
    _trainerPanel.layer.cornerRadius = 20;
    _trainerPanel.layer.borderWidth = 1.0;
    _trainerPanel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.30].CGColor;
    if (@available(iOS 26.0, *)) {
      _trainerGlassContainer = [UIGlassContainerEffect new];
      _trainerGlassContainer.spacing = 24.0;
      _trainerGlass = [[UIVisualEffectView alloc] initWithEffect:_trainerGlassContainer];
    } else {
      _trainerGlass = [[UIVisualEffectView alloc] initWithEffect:
          [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    }
    _trainerGlass.frame = _trainerPanel.bounds;
    _trainerGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _trainerGlass.layer.cornerRadius = 0;
    _trainerGlass.clipsToBounds = NO;
    _trainerGlass.alpha = 1.0;
    _trainerGlass.userInteractionEnabled = NO;
    _trainerGlass.contentView.userInteractionEnabled = NO;
    [_trainerPanel addSubview:_trainerGlass];
    [_trainerPanel sendSubviewToBack:_trainerGlass];
    _trainerPanel.layer.cornerRadius = 20;
    _trainerPanel.layer.borderWidth = 1.0;
    _trainerPanel.layer.borderColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.30].CGColor;
    _trainerPanel.layer.shadowColor = UIColor.blackColor.CGColor;
    _trainerPanel.layer.shadowOpacity = 0.42;
    _trainerPanel.alpha=_trainerPanelBaseAlpha;
    _trainerPanel.layer.shadowRadius = 20;
    _trainerPanel.layer.shadowOffset = CGSizeMake(0, 8);
    _trainerPanel.clipsToBounds = YES;
    _trainerPanel.layer.shadowOpacity = 0.0;
    _trainerPanel.hidden = YES;
    [self addSubview:_trainerPanel];
    _trainerGlass.hidden = YES;  // panel glass is rendered from the current GTA IV frame

    _trainerTitleLabel = [UILabel new];
    _trainerTitleLabel.text = @"LIBERTY   /   PRO MAX     •     TRAINER";
    _trainerTitleLabel.textColor = [UIColor colorWithRed:0.82 green:0.70 blue:0.48 alpha:1.0];
    _trainerTitleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    _trainerTitleLabel.textAlignment = NSTextAlignmentLeft;
    _trainerTitleLabel.backgroundColor = UIColor.clearColor;
    [_trainerPanel addSubview:_trainerTitleLabel];

    _trainerStatusLabel = [UILabel new];
    _trainerStatusLabel.text = @"Выберите функцию";
    _trainerStatusLabel.textColor = [UIColor colorWithWhite:1 alpha:0.92];
    _trainerStatusLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    _trainerStatusLabel.textAlignment = NSTextAlignmentCenter;
    _trainerStatusLabel.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    _trainerStatusLabel.layer.cornerRadius = 6;
    _trainerStatusLabel.clipsToBounds = YES;
    [_trainerPanel addSubview:_trainerStatusLabel];

    _godModeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_godModeButton setTitle:@"Бессмертие игрока" forState:UIControlStateNormal];
    _godModeButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_godModeButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _godModeButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _godModeButton.layer.cornerRadius = 7;
    [_godModeButton addTarget:self action:@selector(queueGodMode) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_godModeButton];

    _healButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_healButton setTitle:@"Восстановить здоровье" forState:UIControlStateNormal];
    _healButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_healButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _healButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _healButton.layer.cornerRadius = 7;
    [_healButton addTarget:self action:@selector(queueHeal) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_healButton];

    _armorButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_armorButton setTitle:@"Добавить броню" forState:UIControlStateNormal];
    _armorButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_armorButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _armorButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _armorButton.layer.cornerRadius = 7;
    [_armorButton addTarget:self action:@selector(queueArmor) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_armorButton];

    _clearWantedButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_clearWantedButton setTitle:@"Сбросить розыск" forState:UIControlStateNormal];
    _clearWantedButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_clearWantedButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _clearWantedButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _clearWantedButton.layer.cornerRadius = 7;
    [_clearWantedButton addTarget:self action:@selector(queueClearWanted) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_clearWantedButton];

    _weaponPackButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_weaponPackButton setTitle:@"Выдать набор оружия" forState:UIControlStateNormal];
    _weaponPackButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_weaponPackButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _weaponPackButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _weaponPackButton.layer.cornerRadius = 7;
    [_weaponPackButton addTarget:self action:@selector(queueWeaponPack) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_weaponPackButton];

    _repairVehicleButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_repairVehicleButton setTitle:@"Починить автомобиль" forState:UIControlStateNormal];
    _repairVehicleButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_repairVehicleButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _repairVehicleButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _repairVehicleButton.layer.cornerRadius = 7;
    [_repairVehicleButton addTarget:self action:@selector(queueRepairVehicle) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_repairVehicleButton];

    _vehiclesButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_vehiclesButton setTitle:@"Vehicles · каталог" forState:UIControlStateNormal];
    _vehiclesButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_vehiclesButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _vehiclesButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _vehiclesButton.layer.cornerRadius = 7;
    [_vehiclesButton addTarget:self action:@selector(showVehicleCatalog) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_vehiclesButton];

    _spawnSelectedVehicleButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_spawnSelectedVehicleButton setTitle:@"Создать выбранный автомобиль" forState:UIControlStateNormal];
    _spawnSelectedVehicleButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_spawnSelectedVehicleButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _spawnSelectedVehicleButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _spawnSelectedVehicleButton.layer.cornerRadius = 7;
    _spawnSelectedVehicleButton.enabled = NO;
    _spawnSelectedVehicleButton.alpha = 0.45;
    [_spawnSelectedVehicleButton addTarget:self action:@selector(queueSpawnSelectedVehicle) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_spawnSelectedVehicleButton];

    _nextWeatherButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_nextWeatherButton setTitle:@"Следующая погода" forState:UIControlStateNormal];
    _nextWeatherButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_nextWeatherButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _nextWeatherButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _nextWeatherButton.layer.cornerRadius = 7;
    [_nextWeatherButton addTarget:self action:@selector(queueNextWeather) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_nextWeatherButton];

    _cycleTimeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_cycleTimeButton setTitle:@"Сменить время суток" forState:UIControlStateNormal];
    _cycleTimeButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_cycleTimeButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _cycleTimeButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _cycleTimeButton.layer.cornerRadius = 7;
    [_cycleTimeButton addTarget:self action:@selector(queueCycleTime) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_cycleTimeButton];

    _cycleWeaponButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_cycleWeaponButton setTitle:@"Следующее оружие" forState:UIControlStateNormal];
    _cycleWeaponButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_cycleWeaponButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _cycleWeaponButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _cycleWeaponButton.layer.cornerRadius = 7;
    [_cycleWeaponButton addTarget:self action:@selector(queueCycleWeapon) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_cycleWeaponButton];

    _refillAmmoButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_refillAmmoButton setTitle:@"Пополнить патроны" forState:UIControlStateNormal];
    _refillAmmoButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_refillAmmoButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _refillAmmoButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _refillAmmoButton.layer.cornerRadius = 7;
    [_refillAmmoButton addTarget:self action:@selector(queueRefillAmmo) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_refillAmmoButton];

    _setMoneyButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_setMoneyButton setTitle:@"Выдать $1 000 000" forState:UIControlStateNormal];
    _setMoneyButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_setMoneyButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _setMoneyButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _setMoneyButton.layer.cornerRadius = 7;
    [_setMoneyButton addTarget:self action:@selector(queueSetMoney) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_setMoneyButton];

    _teleportMarkerButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_teleportMarkerButton setTitle:@"Телепорт к метке" forState:UIControlStateNormal];
    _teleportMarkerButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_teleportMarkerButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _teleportMarkerButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _teleportMarkerButton.layer.cornerRadius = 7;
    [_teleportMarkerButton addTarget:self action:@selector(queueTeleportMarker) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_teleportMarkerButton];

    _advancedTrainerButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_advancedTrainerButton setTitle:@"More trainer functions" forState:UIControlStateNormal];
    _advancedTrainerButton.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [_advancedTrainerButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _advancedTrainerButton.backgroundColor = [UIColor colorWithWhite:1 alpha:0.16];
    _advancedTrainerButton.layer.cornerRadius = 7;
    [_advancedTrainerButton addTarget:self action:@selector(showAdvancedTrainerMenu) forControlEvents:UIControlEventTouchUpInside];
    [_trainerPanel addSubview:_advancedTrainerButton];

    for (UIButton* button in @[_godModeButton,_healButton,_armorButton,_clearWantedButton,
        _weaponPackButton,_repairVehicleButton,_vehiclesButton,_spawnSelectedVehicleButton,
        _nextWeatherButton,_cycleTimeButton,_cycleWeaponButton,_refillAmmoButton,
        _setMoneyButton,_teleportMarkerButton,_advancedTrainerButton]) {
      button.hidden = YES;
      button.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
      button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
      button.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 10);
      [button setTitleColor:[UIColor colorWithRed:1 green:.88 blue:.71 alpha:1.0]
                   forState:UIControlStateNormal];
      button.backgroundColor = [UIColor colorWithRed:0.105 green:0.12 blue:0.14 alpha:0.18];
      button.layer.cornerRadius = 9;
      button.layer.borderWidth = 1.0;
      button.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.075].CGColor;
      button.layer.masksToBounds = YES;
      button.accessibilityTraits |= UIAccessibilityTraitButton;
    }



    // A separate top header keeps the brand/title outside the three content panes.
    _trainerHeader = [UIView new];
    _trainerHeader.backgroundColor = UIColor.clearColor;
    _trainerHeader.userInteractionEnabled = NO;
    _trainerHeader.layer.cornerRadius = 13;
    _trainerHeader.layer.borderWidth = 0.8;
    _trainerHeader.layer.borderColor = [UIColor colorWithRed:1 green:.59 blue:.055 alpha:0.34].CGColor;
    _trainerHeader.clipsToBounds = YES;
    _trainerHeaderGlass = [[UIVisualEffectView alloc] initWithEffect:
        TrainerLiquidGlassEffect([UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17], YES)];
    _trainerHeaderGlass.frame = _trainerHeader.bounds;
    _trainerHeaderGlass.layer.cornerRadius = 13;
    _trainerHeaderGlass.layer.borderWidth = 0.8;
    _trainerHeaderGlass.layer.borderColor =
        [UIColor colorWithWhite:1 alpha:0.48].CGColor;
    _trainerHeaderGlass.clipsToBounds = YES;
    _trainerHeaderGlass.userInteractionEnabled = NO;
    [_trainerGlass.contentView addSubview:_trainerHeaderGlass];
    [_trainerTitleLabel removeFromSuperview];
    [_trainerStatusLabel removeFromSuperview];
    _trainerTitleLabel.text = @"LIBERTY   /   PRO MAX     •     TRAINER";
    _trainerTitleLabel.textColor = [UIColor colorWithRed:1 green:.88 blue:.71 alpha:1];
    _trainerTitleLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightHeavy];
    _trainerTitleLabel.textAlignment = NSTextAlignmentLeft;
    _trainerTitleLabel.backgroundColor = UIColor.clearColor;
    _trainerTitleLabel.adjustsFontSizeToFitWidth = YES;
    _trainerStatusLabel.text = @"Выберите функцию";
    _trainerStatusLabel.textColor = [UIColor colorWithWhite:1 alpha:0.78];
    _trainerStatusLabel.font = [UIFont systemFontOfSize:8.5 weight:UIFontWeightSemibold];
    _trainerStatusLabel.textAlignment = NSTextAlignmentLeft;
    _trainerStatusLabel.backgroundColor = UIColor.clearColor;
    _trainerStatusLabel.layer.cornerRadius = 0;
    _trainerStatusLabel.clipsToBounds = NO;
    _trainerStatusLabel.adjustsFontSizeToFitWidth = YES;
    [_trainerHeader addSubview:_trainerTitleLabel];
    [_trainerPanel addSubview:_trainerHeader];
    _trainerCategoryScroll = [LibertyTrainerScroll new];
    _trainerCategoryScroll.delaysContentTouches=NO;
    _trainerCategoryScroll.showsVerticalScrollIndicator = NO;
    _trainerCategoryScroll.backgroundColor = [UIColor colorWithRed:.045 green:.022 blue:.012 alpha:.72];
    _trainerSidebarGlass = [[UIVisualEffectView alloc] initWithEffect:
        TrainerLiquidGlassEffect([UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17], YES)];
    _trainerSidebarGlass.frame = _trainerCategoryScroll.bounds;
    _trainerSidebarGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _trainerSidebarGlass.userInteractionEnabled = NO;
    _trainerSidebarGlass.layer.cornerRadius = 18;
    _trainerSidebarGlass.layer.borderWidth = 0.8;
    _trainerSidebarGlass.layer.borderColor =
        [UIColor colorWithWhite:1 alpha:0.42].CGColor;
    _trainerSidebarGlass.clipsToBounds = YES;
    [_trainerGlass.contentView addSubview:_trainerSidebarGlass];
    _trainerSelectionGlass = [[UIVisualEffectView alloc] initWithEffect:
        TrainerLiquidGlassEffect([UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17], YES)];
    _trainerSelectionGlass.userInteractionEnabled = NO;
    _trainerSelectionGlass.layer.cornerRadius = 10;
    _trainerSelectionGlass.layer.borderWidth = 0.8;
    _trainerSelectionGlass.layer.borderColor =
        [UIColor colorWithWhite:1 alpha:0.50].CGColor;
    _trainerSelectionGlass.clipsToBounds = YES;
    _trainerSelectionGlass.alpha = 0.96;
    _trainerSelectionGlass.hidden = YES;  // the live Metal refraction pass draws this shape
    [_trainerCategoryScroll insertSubview:_trainerSelectionGlass atIndex:1];
    _trainerSelectionGlass.hidden = YES;
    [_trainerPanel addSubview:_trainerCategoryScroll];
    _trainerCategoryPages = [NSMutableDictionary dictionary];
    _trainerCategoryButtons = [NSMutableArray array];
    NSArray<NSString*>* categoryNames = @[@"ИГРОК", @"ОРУЖИЕ", @"ТРАНСПОРТ", @"МИР", @"ВНЕШНОСТЬ", @"ТЮНИНГ"];
    NSArray<NSArray<NSArray*>*>* categoryItems = @[
      @[@[@"Бессмертие игрока",@1],@[@"Восстановить здоровье",@2],@[@"Добавить броню",@3],@[@"Сбросить розыск",@4],
        @[@"Бесконечная выносливость",@20],@[@"Полиция игнорирует игрока",@21],@[@"Невидимость",@22],@[@"Защита игрока от урона",@23],
        @[@"Быстрый бег",@25],@[@"Низкая гравитация",@26]],
      @[@[@"Выдать набор оружия",@5],@[@"Следующее оружие",@10],@[@"Пополнить патроны",@11],@[@"Быстрая перезарядка",@34],
        @[@"Бесконечные патроны",@37],@[@"Без перезарядки",@38],@[@"Максимум патронов",@39]],
      @[@[@"Починить автомобиль",@6],@[@"Полностью восстановить автомобиль",@33],
        @[@"Сесть в ближайший автомобиль",@40],@[@"Ускорение автомобиля",@41],@[@"Взорвать ближайший автомобиль",@43],
        @[@"Каталог автомобилей",@-1],@[@"Создать выбранный автомобиль",@-2]],
      @[@[@"Следующая погода",@8],@[@"Сменить время суток",@9],@[@"Выдать $1 000 000",@12],@[@"Телепорт к метке",@13],
        @[@"Отключить трафик и пешеходов",@27],@[@"Замедление / ускорение времени",@28],@[@"Сохранить позицию",@29],@[@"Вернуться к позиции",@30],
        @[@"Устранить ближайшего пешехода",@31],@[@"Заморозить / разморозить пешехода",@32],@[@"Суперпрыжок",@35],@[@"Изменить уровень розыска",@36],
        @[@"Скрыть / показать HUD и радар",@42],@[@"Атака ближайших противников",@44],@[@"Хаос на дорогах",@45]],
      @[@[@"Примерочная · на персонаже",@-3],@[@"Следующая верхняя одежда",@50],@[@"Следующие брюки",@51],@[@"Следующая обувь",@52],@[@"Следующая куртка",@53],
        @[@"Следующая причёска",@54],@[@"Следующий головной убор",@55],@[@"Следующие очки",@56],
        @[@"Следующие серьги",@72],@[@"Аксессуар для лица",@73],@[@"Аксессуар левой руки",@74],
        @[@"Аксессуар правой руки",@75],@[@"Аксессуар левого запястья",@76],@[@"Аксессуар правого запястья",@77],
        @[@"Аксессуар на бедре",@78],@[@"Аксессуар левой стопы",@79],@[@"Аксессуар правой стопы",@80],
        @[@"Снять головной убор",@57],@[@"Снять очки",@58],@[@"Сохранить образ",@59],@[@"Восстановить образ",@60]],
      @[@[@"Защита автомобиля от повреждений",@24],@[@"Следующая заводская окраска",@61],
        @[@"Следующий цвет кузова · 134 цвета",@65],@[@"Восстановить двигатель и кузов",@62],
        @[@"Спортивная настройка сцепления",@63],@[@"Стандартное сцепление",@64],
        @[@"Следующая ливрея (если есть)",@69],
        @[@"Следующий уровень производительности",@70],@[@"Заводские характеристики",@71],
        @[@"Неоновая подсветка под автомобилем",@82],@[@"Выбрать цвет неона…",@83],
        @[@"Редактор раскладки неона · по модели",@97],
        @[@"Двигатель · уровень 0/3",@93],@[@"Тормоза · уровень 0/3",@94],
        @[@"Подвеска · уровень 0/3",@95],@[@"Тяга шин · уровень 0/3",@96],
        @[@"Переключить Extra 1 (если есть)",@84],@[@"Переключить Extra 2 (если есть)",@85],
        @[@"Переключить Extra 3 (если есть)",@86],@[@"Переключить Extra 4 (если есть)",@87],
        @[@"Переключить Extra 5 (если есть)",@88],@[@"Переключить Extra 6 (если есть)",@89],
        @[@"Переключить Extra 7 (если есть)",@90],@[@"Переключить Extra 8 (если есть)",@91],
        @[@"Переключить Extra 9 (если есть)",@92],@[@"Ремонт автомобиля",@6]]
    ];
    for (NSUInteger c = 0; c < categoryNames.count; ++c) {
      NSString* name = categoryNames[c];
      UIButton* tab = [UIButton buttonWithType:UIButtonTypeSystem];
      tab.tag = (NSInteger)c;
      [tab setTitle:name forState:UIControlStateNormal];
      tab.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
      tab.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
      tab.contentEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 6);
      tab.layer.cornerRadius = 8;
      [tab setTitleColor:[UIColor colorWithWhite:0.82 alpha:1] forState:UIControlStateNormal];
      tab.backgroundColor = [UIColor colorWithWhite:1 alpha:0.045];
      [tab addTarget:self action:@selector(selectTrainerCategory:) forControlEvents:UIControlEventTouchUpInside];
      [_trainerCategoryScroll addSubview:tab];
      [_trainerCategoryButtons addObject:tab];
      UIScrollView* page = [LibertyTrainerScroll new];
      page.delaysContentTouches=NO;
      page.showsVerticalScrollIndicator = YES;
      page.alwaysBounceVertical = YES;
      page.backgroundColor = [UIColor colorWithRed:.04 green:.022 blue:.012 alpha:.68];
      if (c == 0) {
        _trainerMiddleGlass = [[UIVisualEffectView alloc] initWithEffect:
            TrainerLiquidGlassEffect([UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17], YES)];
        _trainerMiddleGlass.userInteractionEnabled = NO;
        _trainerMiddleGlass.layer.cornerRadius = 18;
        _trainerMiddleGlass.layer.borderWidth = 0.8;
        _trainerMiddleGlass.layer.borderColor =
            [UIColor colorWithWhite:1 alpha:0.42].CGColor;
        _trainerMiddleGlass.clipsToBounds = YES;
        [_trainerGlass.contentView addSubview:_trainerMiddleGlass];
      }
      page.hidden = c != 0;
      [_trainerPanel addSubview:page];
      _trainerCategoryPages[name] = page;
      for (NSArray* entry in categoryItems[c]) {
        NSString* title = entry[0];
        NSInteger command = [entry[1] integerValue];
        if (c == 5 && command == 84) {
          _trainerTuningPartsHeading = [UILabel new];
          _trainerTuningPartsHeading.tag = 8401;
          _trainerTuningPartsHeading.text = @"ДЕТАЛИ КУЗОВА И ОБВЕСЫ";
          _trainerTuningPartsHeading.textColor =
              [UIColor colorWithRed:1 green:.59 blue:.055 alpha:1];
          _trainerTuningPartsHeading.font =
              [UIFont systemFontOfSize:10 weight:UIFontWeightHeavy];
          _trainerTuningPartsHeading.numberOfLines = 1;
          _trainerTuningPartsHeading.adjustsFontSizeToFitWidth = YES;
          _trainerTuningPartsHeading.minimumScaleFactor = 0.78;
          [page addSubview:_trainerTuningPartsHeading];

          _trainerTuningPartsStatus = [UILabel new];
          _trainerTuningPartsStatus.tag = 8402;
          _trainerTuningPartsStatus.text =
              @"Сядьте в автомобиль — список деталей зависит от конкретной модели.";
          _trainerTuningPartsStatus.textColor = [UIColor colorWithWhite:0.88 alpha:0.84];
          _trainerTuningPartsStatus.font =
              [UIFont systemFontOfSize:9 weight:UIFontWeightMedium];
          _trainerTuningPartsStatus.numberOfLines = 2;
          _trainerTuningPartsStatus.adjustsFontSizeToFitWidth = YES;
          _trainerTuningPartsStatus.minimumScaleFactor = 0.80;
          [page addSubview:_trainerTuningPartsStatus];
        }
        if (c == 5 && command >= 84 && command <= 92) {
          UIView* row = [UIView new];
          row.tag = command;
          row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.045];
          row.layer.cornerRadius = 12;
          row.layer.borderWidth = 1;
          row.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
          UILabel* label = [UILabel new];
          label.text = title;
          label.textColor = [UIColor colorWithRed:1 green:.88 blue:.71 alpha:1];
          label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
          label.adjustsFontSizeToFitWidth = YES;
          label.minimumScaleFactor = 0.78;
          label.numberOfLines = 1;
          [row addSubview:label];
          GtaivGlassSwitch* partSwitch =
              [[GtaivGlassSwitch alloc] initWithFrame:CGRectMake(0,0,58,36)];
          partSwitch.tag = command;
          [partSwitch setOn:NO animated:NO];
          [partSwitch addTarget:self action:@selector(handleVehicleExtraToggle:)
               forControlEvents:UIControlEventValueChanged];
          [row addSubview:partSwitch];
          [page addSubview:row];
          continue;
        }
        // Persistent effects use an actual iOS switch styled to match the
        // trainer panel. One-shot actions remain push buttons.
        // Only effects with a real game-thread implementation are
        // rendered as persistent switches. Other commands stay one-shot
        // buttons until their native handlers are implemented.
        const BOOL toggle = (command == 1 || command == 20 || command == 21 ||
            command == 22 || command == 23 || command == 24 || command == 25 ||
            command == 26 || command == 27 || command == 34 || command == 37 ||
            command == 38 || command == 42 || command == 45 || command == 82);
        if (toggle) {
          UIView* row = [UIView new];
          row.tag = command;
          row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.035];
          row.layer.cornerRadius = 12;
          row.layer.borderWidth = 1;
          row.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.24].CGColor;
          UILabel* label = [UILabel new];
          label.text = title;
          label.textColor = [UIColor colorWithRed:1 green:.88 blue:.71 alpha:1];
          label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
          label.adjustsFontSizeToFitWidth = YES;
          label.minimumScaleFactor = 0.78;
          label.numberOfLines = 1;
          [row addSubview:label];
          GtaivGlassSwitch* toggleSwitch = [[GtaivGlassSwitch alloc] initWithFrame:CGRectMake(0,0,58,36)];
          toggleSwitch.tag = command;
          NSString* stateKey = [NSString stringWithFormat:@"GtaivTrainerToggle_%ld", (long)command];
          [toggleSwitch setOn:[[NSUserDefaults standardUserDefaults] boolForKey:stateKey] animated:NO];
          // Reapply saved enabled state to the game-thread runtime at startup.
          if (toggleSwitch.on) GtaivTrainerQueueCommand((int)command);
          [toggleSwitch addTarget:self action:@selector(handleTrainerToggle:) forControlEvents:UIControlEventValueChanged];
          [row addSubview:toggleSwitch];
          label.frame = CGRectMake(13, 0,  page.bounds.size.width - 92, 46);
          toggleSwitch.frame = CGRectMake(0, 0, 51, 31);
          toggleSwitch.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
          [row addSubview:toggleSwitch];
          [page addSubview:row];
        } else {
          UIButton* action = [UIButton buttonWithType:UIButtonTypeSystem];
          [action setTitle:title forState:UIControlStateNormal];
          action.tag = command;
          action.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
          action.titleLabel.adjustsFontSizeToFitWidth = YES;
          action.titleLabel.minimumScaleFactor = 0.82;
          action.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
          action.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 8);
          [action setTitleColor:[UIColor colorWithRed:1 green:.88 blue:.71 alpha:1] forState:UIControlStateNormal];
          action.backgroundColor = [UIColor colorWithWhite:1 alpha:0.035];
          action.layer.cornerRadius = 12;
          action.layer.borderWidth = 1;
          action.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
          [action addTarget:self action:@selector(handleTrainerAction:) forControlEvents:UIControlEventTouchUpInside];
          [page addSubview:action];
        }
      }
    }
    _trainerDetailPanel = [UIView new];
    _trainerDetailPanel.backgroundColor = [UIColor colorWithRed:.045 green:.022 blue:.012 alpha:.72];
    _trainerDetailPanel.layer.cornerRadius = 16;
    _trainerDetailPanel.layer.borderWidth = 1.0;
    _trainerDetailPanel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.38].CGColor;
    _trainerDetailPanel.clipsToBounds = YES;
    _trainerDetailGlass = [[UIVisualEffectView alloc] initWithEffect:
        TrainerLiquidGlassEffect([UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17], YES)];
    _trainerDetailGlass.frame = _trainerDetailPanel.bounds;
    _trainerDetailGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _trainerDetailGlass.userInteractionEnabled = NO;
    _trainerDetailGlass.layer.cornerRadius = 18;
    _trainerDetailGlass.layer.borderWidth = 0.8;
    _trainerDetailGlass.layer.borderColor =
        [UIColor colorWithWhite:1 alpha:0.48].CGColor;
    _trainerDetailGlass.clipsToBounds = YES;
    [_trainerGlass.contentView addSubview:_trainerDetailGlass];
    _trainerDetailIcon = [UIImageView new];
    if (@available(iOS 13.0, *)) _trainerDetailIcon.image = [UIImage systemImageNamed:@"car.side.fill"];
    _trainerDetailIcon.tintColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:1];
    _trainerDetailIcon.contentMode = UIViewContentModeScaleAspectFit;
    [_trainerDetailPanel addSubview:_trainerDetailIcon];
    _trainerDetailTitle = [UILabel new];
    _trainerDetailTitle.text = @"LIBERTY PRO";
    _trainerDetailTitle.textColor = UIColor.whiteColor;
    _trainerDetailTitle.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    _trainerDetailTitle.numberOfLines = 2;
    [_trainerDetailPanel addSubview:_trainerDetailTitle];
    _trainerDetailText = [UILabel new];
    _trainerDetailText.text = @"Выберите функцию в центральной панели, чтобы увидеть её описание и доступные действия.";
    _trainerDetailText.textColor = [UIColor colorWithWhite:0.91 alpha:0.88];
    _trainerDetailText.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _trainerDetailText.numberOfLines = 0;
    [_trainerDetailPanel addSubview:_trainerDetailText];
    _trainerDetailHint = [UILabel new];
    _trainerDetailHint.text = @"GTA IV  ·  LIVE TRAINER";
    _trainerDetailHint.textColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:1];
    _trainerDetailHint.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
    [_trainerDetailPanel addSubview:_trainerDetailHint];

    // In-panel vehicle card: no modal picker and no detached screen.
    _vehiclePrevButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _vehicleNextButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _vehicleIndexLabel = [UILabel new];
    for (UIButton* arrow in @[_vehiclePrevButton, _vehicleNextButton]) {
      [arrow setTitleColor:[UIColor colorWithRed:1 green:.59 blue:.055 alpha:1] forState:UIControlStateNormal];
      arrow.titleLabel.font = [UIFont systemFontOfSize:29 weight:UIFontWeightSemibold];
      arrow.backgroundColor = [UIColor colorWithWhite:1 alpha:0.075];
      arrow.layer.cornerRadius = 11;
      arrow.layer.borderWidth = 1;
      arrow.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
      [_trainerDetailPanel addSubview:arrow];
    }
    [_vehiclePrevButton setTitle:@"‹" forState:UIControlStateNormal];
    [_vehicleNextButton setTitle:@"›" forState:UIControlStateNormal];
    [_vehiclePrevButton addTarget:self action:@selector(previousVehicleCard) forControlEvents:UIControlEventTouchUpInside];
    [_vehicleNextButton addTarget:self action:@selector(nextVehicleCard) forControlEvents:UIControlEventTouchUpInside];
    _vehicleIndexLabel.textColor = [UIColor colorWithWhite:0.92 alpha:0.9];
    _vehicleIndexLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    _vehicleIndexLabel.textAlignment = NSTextAlignmentCenter;
    [_trainerDetailPanel addSubview:_vehicleIndexLabel];

    _vehicleSpawnCardButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_vehicleSpawnCardButton setTitle:@"ЗАСПАВНИТЬ МАШИНУ" forState:UIControlStateNormal];
    _vehicleSpawnCardButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightHeavy];
    [_vehicleSpawnCardButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    _vehicleSpawnCardButton.backgroundColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.78];
    _vehicleSpawnCardButton.layer.cornerRadius = 13;
    _vehicleSpawnCardButton.layer.borderWidth = 1.2;
    _vehicleSpawnCardButton.layer.borderColor = [UIColor colorWithRed:1 green:.59 blue:.055 alpha:0.95].CGColor;
    _vehicleSpawnCardButton.layer.shadowColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:1].CGColor;
    _vehicleSpawnCardButton.layer.shadowOpacity = 0.65;
    _vehicleSpawnCardButton.layer.shadowRadius = 10;
    _vehicleSpawnCardButton.layer.shadowOffset = CGSizeZero;
    [_vehicleSpawnCardButton addTarget:self action:@selector(queueSpawnSelectedVehicle) forControlEvents:UIControlEventTouchUpInside];
    [_trainerDetailPanel addSubview:_vehicleSpawnCardButton];
    [_trainerPanel addSubview:_trainerDetailPanel];
    _wardrobe=[UIView new];
    _wardrobe.hidden=YES;
    _wardrobe.backgroundColor=[UIColor colorWithRed:.055 green:.036 blue:.024 alpha:.95];
    _wardrobe.layer.cornerRadius=18;
    _wardrobe.layer.borderWidth=1;
    _wardrobe.layer.borderColor=UIColor.systemOrangeColor.CGColor;
    [self addSubview:_wardrobe];
    UIButton* close=[UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"‹  ГАРДЕРОБ   /   НАЗАД" forState:UIControlStateNormal];
    close.tintColor=UIColor.systemOrangeColor;
    close.frame=CGRectMake(0,0,222,42);
    [close addTarget:self action:@selector(closeWardrobe) forControlEvents:UIControlEventTouchUpInside];
    [_wardrobe addSubview:close];
    _wardrobeList=[LibertyTrainerScroll new];
    _wardrobeList.delaysContentTouches=NO;
    [_wardrobe addSubview:_wardrobeList];
    CGFloat rowY=0;
    for(NSArray* item in categoryItems[4]) {
      if([item[1] integerValue]<0) continue;
      UIButton* choice=[UIButton buttonWithType:UIButtonTypeSystem];
      choice.tag=[item[1] integerValue];
      choice.frame=CGRectMake(6,rowY,210,41);
      choice.layer.cornerRadius=10;
      choice.backgroundColor=[UIColor colorWithWhite:1 alpha:.07];
      choice.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
      choice.titleLabel.adjustsFontSizeToFitWidth=YES;
      choice.tintColor=UIColor.whiteColor;
      [choice setTitle:item[0] forState:UIControlStateNormal];
      [choice addTarget:self action:@selector(tryWardrobeItem:) forControlEvents:UIControlEventTouchUpInside];
      [_wardrobeList addSubview:choice];rowY+=45;
    }
    _wardrobeList.contentSize=CGSizeMake(222,rowY);
    _selectedVehicleIndex = 17; // Comet, the reference vehicle.
    _hasVehicleSelection = YES;
    [self updateVehicleCard];
    [_trainerPanel bringSubviewToFront:_trainerHeader];
    [self selectTrainerCategory:_trainerCategoryButtons.firstObject];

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
    _smaller.frame = CGRectMake(58, 12, 36, 38);
    _larger.frame = CGRectMake(100, 12, 36, 38);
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
      b.hidden = YES;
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
    _sensLabel.hidden = YES;
    [_sensDown addTarget:self action:@selector(changeLookSensitivity:) forControlEvents:UIControlEventTouchUpInside];
    [_sensUp addTarget:self action:@selector(changeLookSensitivity:) forControlEvents:UIControlEventTouchUpInside];
    [self updateSensitivityLabel];
    if(g_trainer_only) {
      _ring.hidden=_knob.hidden=_lookRing.hidden=_lookKnob.hidden=YES;
      _editToggle.hidden=_sensDown.hidden=_sensUp.hidden=_sensLabel.hidden=YES;
      for(UIButton* tool in tools) tool.hidden=YES;
    }
  }
  return self;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGFloat width = CGRectGetWidth(self.bounds);
  const CGFloat height = CGRectGetHeight(self.bounds);
  const CGFloat right = width - 12;
  const CGFloat groupWidth = 42 + 6 + 54 + 6 + 42;
  _sensUp.frame = CGRectMake(right - 42, 12, 42, 38);
  _sensLabel.frame = CGRectMake(right - 42 - 6 - 54, 12, 54, 38);
  _sensDown.frame = CGRectMake(right - groupWidth, 12, 42, 38);
  const CGFloat trainerSide=_trainerButtonSide;
  _trainerButton.frame=CGRectMake(right-trainerSide-12,12,trainerSide,trainerSide);
  _trainerButtonGlass.frame=_trainerButton.bounds;
  _trainerButton.layer.cornerRadius=trainerSide*.5;
  _trainerButtonGlass.layer.cornerRadius=trainerSide*.5;
  NSUserDefaults* trainerDefaults = [NSUserDefaults standardUserDefaults];
  if ([trainerDefaults objectForKey:@"GtaivTrainerButtonX"] && [trainerDefaults objectForKey:@"GtaivTrainerButtonY"]) {
    const CGFloat cx = [trainerDefaults doubleForKey:@"GtaivTrainerButtonX"] * width;
    const CGFloat cy = [trainerDefaults doubleForKey:@"GtaivTrainerButtonY"] * height;
    const CGFloat halfW = CGRectGetWidth(_trainerButton.bounds) * 0.5;
    const CGFloat halfH = CGRectGetHeight(_trainerButton.bounds) * 0.5;
    _trainerButton.center = CGPointMake(
        std::clamp<CGFloat>(cx, halfW, std::max<CGFloat>(halfW, width - halfW)),
        std::clamp<CGFloat>(cy, halfH, std::max<CGFloat>(halfH, height - halfH)));
  }
  const CGFloat glowRadius=trainerSide*.5+4;
  _trainerButtonGlow.frame=CGRectInset(_trainerButton.frame,-4,-4);
  _trainerButtonGlow.layer.cornerRadius=glowRadius;
  _trainerButtonGlow.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:_trainerButtonGlow.bounds cornerRadius:glowRadius].CGPath;

  // Three-column Liquid Glass layout: reference canvas is 926x428 pt.
  // The content block targets 666x261 pt (126 + 14 + 254 + 14 + 256).
  const CGFloat available=std::min<CGFloat>((width-24)/666.0,(height-82)/261.0);
  const CGFloat scale=std::max<CGFloat>(.62,std::min(_trainerPanelScale,available));
  const CGFloat panelW=666.0*scale,panelH=261.0*scale;
  const CGFloat panelX=(width-panelW)*.5,panelY=std::max<CGFloat>(54,(height-panelH)*.5+14);
  _trainerPanel.frame=CGRectMake(panelX,panelY,panelW,panelH);
  if([trainerDefaults objectForKey:@"GtaivTrainerPanelX"]&&[trainerDefaults objectForKey:@"GtaivTrainerPanelY"]){
    CGFloat hw=panelW*.5,hh=panelH*.5,cx=[trainerDefaults doubleForKey:@"GtaivTrainerPanelX"]*width,cy=[trainerDefaults doubleForKey:@"GtaivTrainerPanelY"]*height;
    _trainerPanel.center=CGPointMake(std::clamp<CGFloat>(cx,hw,std::max<CGFloat>(hw,width-hw)),std::clamp<CGFloat>(cy,hh,std::max<CGFloat>(hh,height-hh)));
  }

  const CGFloat s = panelW / 666.0;
  const CGFloat sidebarW = 126.0 * s;
  const CGFloat middleW = 254.0 * s;
  const CGFloat detailW = 256.0 * s;
  const CGFloat gap = 14.0 * s;
  const CGFloat contentH = panelH;
  _trainerPanel.backgroundColor = UIColor.clearColor;
  _trainerPanel.layer.borderWidth = 0;
  _trainerPanel.layer.cornerRadius = 0;
  _trainerPanel.clipsToBounds = NO;

  // All text is positioned in header-local coordinates; none overlaps the content panes.
  // Native Liquid Glass uses a shared 24pt container merge, following the reference's liquid union.
  // Extend the effect container above the panel so the header joins the same glass group.
  _trainerGlass.frame = CGRectMake(0, -38.0 * s, panelW, panelH + 38.0 * s);
  if (_trainerGlassContainer) _trainerGlassContainer.spacing = 24.0 * s;
  _trainerHeader.frame = CGRectMake(0, -38.0 * s, panelW, 34.0 * s);
  _trainerHeader.layer.cornerRadius = 13.0 * s;
  _trainerHeaderGlass.frame = CGRectMake(0, 0, panelW, 34.0 * s);
  _trainerHeaderGlass.layer.cornerRadius = 13.0 * s;
  _trainerTitleLabel.frame = CGRectMake(10.0 * s, 7.0 * s,
      panelW - 20.0 * s, 20.0 * s);
  _trainerStatusLabel.hidden = YES;

  _trainerCategoryScroll.frame = CGRectMake(0, 0, sidebarW, contentH);
  _trainerCategoryScroll.clipsToBounds = YES;
  _trainerCategoryScroll.backgroundColor = [UIColor colorWithRed:.045 green:.022 blue:.012 alpha:.72];
  _trainerSidebarGlass.frame = CGRectMake(0, 38.0 * s, sidebarW, contentH);
  _trainerSidebarGlass.layer.cornerRadius = 18.0 * s;
  _trainerMiddleGlass.frame = CGRectMake(sidebarW + gap, 38.0 * s, middleW, contentH);
  _trainerMiddleGlass.layer.cornerRadius = 18.0 * s;
  _trainerCategoryScroll.layer.cornerRadius = 18.0 * s;
  _trainerCategoryScroll.layer.borderWidth = 1.0;
  _trainerCategoryScroll.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.30].CGColor;

  for (UIScrollView* page in _trainerCategoryPages.allValues) {
    page.frame = CGRectMake(sidebarW + gap, 0, middleW, contentH);
    page.clipsToBounds = YES;
    page.contentInset = UIEdgeInsetsMake(2 * s, 0, 4 * s, 0);
    page.scrollIndicatorInsets = UIEdgeInsetsMake(2 * s, 0, 2 * s, 0);
    page.backgroundColor = [UIColor colorWithRed:.04 green:.022 blue:.012 alpha:.68];
    page.layer.cornerRadius = 18.0 * s;
    page.layer.borderWidth = 1.0;
    page.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.30].CGColor;
  }

  _trainerDetailPanel.frame = CGRectMake(sidebarW + middleW + gap * 2,
      0, detailW, contentH);
  _trainerDetailPanel.backgroundColor = [UIColor colorWithRed:.045 green:.022 blue:.012 alpha:.72];
  _trainerDetailGlass.frame = CGRectMake(sidebarW + middleW + gap * 2,
      38.0 * s, detailW, contentH);
  _trainerDetailGlass.layer.cornerRadius = 18.0 * s;
  _trainerDetailPanel.layer.cornerRadius = 18.0 * s;
  _trainerDetailPanel.layer.borderWidth = 1.0;
  _trainerDetailPanel.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.30].CGColor;

  const CGFloat inset = 10.0 * s;
  const CGFloat imageH = 98.0 * s;
  _trainerDetailIcon.frame = CGRectMake(inset, 34.0 * s,
      detailW - inset * 2, imageH);
  _trainerDetailTitle.frame = CGRectMake(inset, 5.0 * s,
      detailW - inset * 2, 26.0 * s);
  _trainerDetailTitle.font = [UIFont systemFontOfSize:14.0 * s weight:UIFontWeightBold];
  _trainerDetailText.frame = CGRectMake(inset, 139.0 * s,
      detailW - inset * 2, 25.0 * s);
  _trainerDetailText.font = [UIFont systemFontOfSize:9.5 * s weight:UIFontWeightMedium];
  _trainerDetailText.numberOfLines = 1;
  _trainerDetailHint.frame = CGRectMake(inset, 164.0 * s,
      detailW - inset * 2, 14.0 * s);
  _trainerDetailHint.font = [UIFont systemFontOfSize:8.5 * s weight:UIFontWeightBold];
  _vehiclePrevButton.frame = CGRectMake(inset, 34.0 * s, 30.0 * s, imageH);
  _vehicleNextButton.frame = CGRectMake(detailW - inset - 30.0 * s,
      34.0 * s, 30.0 * s, imageH);
  _vehicleIndexLabel.frame = CGRectMake(inset + 32.0 * s, 110.0 * s,
      detailW - inset * 2 - 64.0 * s, 17.0 * s);
  _vehicleSpawnCardButton.frame = CGRectMake(inset, 205.0 * s,
      detailW - inset * 2, 42.0 * s);
  _vehicleSpawnCardButton.titleLabel.font = [UIFont systemFontOfSize:12.0 * s weight:UIFontWeightHeavy];

  const CGFloat catInset = 7.0 * s;
  const CGFloat catW = sidebarW - catInset * 2;
  const CGFloat catRowH = 35.0 * s;
  const CGFloat catGap = 7.0 * s;
  for (NSUInteger i = 0; i < _trainerCategoryButtons.count; ++i) {
    UIButton* tab = _trainerCategoryButtons[i];
    tab.frame = CGRectMake(catInset, 9.0 * s + i * (catRowH + catGap), catW, catRowH);
    tab.titleLabel.font = [UIFont systemFontOfSize:10.0 * s weight:UIFontWeightBold];
    tab.layer.cornerRadius = 10.0 * s;
  }
  _trainerCategoryScroll.contentSize = CGSizeMake(sidebarW,
      18.0 * s + _trainerCategoryButtons.count * (catRowH + catGap));
  if (_selectedTrainerCategory >= 0 &&
      _selectedTrainerCategory < (NSInteger)_trainerCategoryButtons.count) {
    UIButton* selectedTab = _trainerCategoryButtons[(NSUInteger)_selectedTrainerCategory];
    _trainerSelectionGlass.frame = CGRectInset(selectedTab.frame, 0.5 * s, 0.5 * s);
    _trainerSelectionGlass.layer.cornerRadius = 10.0 * s;
  }

  for (UIScrollView* page in _trainerCategoryPages.allValues) {
    const CGFloat pageW = CGRectGetWidth(page.bounds);
    const CGFloat rowInset = 8.0 * s;
    const CGFloat cellW = pageW - rowInset * 2;
    const CGFloat rowH = 35.0 * s;
    const CGFloat rowGap = 7.0 * s;
    // UIScrollView inserts private scroll-indicator views into subviews.
    // Only lay out trainer-owned rows/buttons; never cast system indicators to UIButton.
    NSUInteger rowIndex = 0;
    for (UIView* item in page.subviews) {
      if (item.hidden) continue;
      const BOOL toggleRow =
          item.subviews.count == 2 &&
          [item.subviews[0] isKindOfClass:[UILabel class]] &&
          [item.subviews[1] isKindOfClass:[GtaivGlassSwitch class]];
      const BOOL actionButton = [item isKindOfClass:[UIButton class]];
      const BOOL tuningSectionLabel =
          [item isKindOfClass:[UILabel class]] &&
          (item == _trainerTuningPartsHeading || item == _trainerTuningPartsStatus);
      if (!toggleRow && !actionButton && !tuningSectionLabel) continue;

      item.frame = CGRectMake(rowInset, 9.0 * s + rowIndex * (rowH + rowGap), cellW, rowH);
      if (tuningSectionLabel) {
        UILabel* sectionLabel = (UILabel*)item;
        sectionLabel.textAlignment = NSTextAlignmentLeft;
        sectionLabel.font = [UIFont systemFontOfSize:
            (item == _trainerTuningPartsHeading ? 10.0 : 9.0) * s
            weight:(item == _trainerTuningPartsHeading ? UIFontWeightHeavy : UIFontWeightMedium)];
        ++rowIndex;
        continue;
      }
      item.layer.cornerRadius = 10.0 * s;
      if (toggleRow) {
        UILabel* label = (UILabel*)item.subviews[0];
        GtaivGlassSwitch* toggleSwitch = (GtaivGlassSwitch*)item.subviews[1];
        label.frame = CGRectMake(10.0 * s, 0, std::max<CGFloat>(40, cellW - 66.0 * s), rowH);
        label.font = [UIFont systemFontOfSize:9.5 * s weight:UIFontWeightSemibold];
        toggleSwitch.frame = CGRectMake(cellW - 58.0 * s, (rowH - 30.0 * s) * 0.5,
            54.0 * s, 30.0 * s);
      } else {
        UIButton* action = (UIButton*)item;
        action.titleLabel.font = [UIFont systemFontOfSize:9.5 * s weight:UIFontWeightSemibold];
      }
      ++rowIndex;
    }
    page.contentSize = CGSizeMake(pageW, 18.0 * s + rowIndex * (rowH + rowGap));
  }

  const CGFloat toolWidth = std::max<CGFloat>(40, (width - 24 - 24) / 5.0);
  NSArray<UIButton*>* tools = @[_addButton,_deleteButton,_opacityDown,_opacityUp,_resetLayout];
  for (NSUInteger i = 0; i < tools.count; ++i)
    tools[i].frame = CGRectMake(12 + i * (toolWidth + 6), 58, toolWidth, 32);
  _wardrobe.frame=CGRectMake(self.safeAreaInsets.left+12,12,222,std::max<CGFloat>(120,height-24-self.safeAreaInsets.bottom));
  _wardrobeList.frame=CGRectMake(0,42,222,_wardrobe.bounds.size.height-48);
  [self updateMetalGlassGeometry];
}

- (void)updateMetalGlassGeometry {
  if (!_trainerGlassMetalView) return;

  std::vector<TrainerGlassShape> shapes;
  shapes.reserve(6);

  auto appendShape = [&](CGRect rect, CGFloat radius, UIColor* tint) {
    if (CGRectIsNull(rect) || CGRectIsEmpty(rect)) return;
    TrainerGlassShape shape{};
    shape.rect = CGRectIntersection(rect, self.bounds);
    if (CGRectIsEmpty(shape.rect)) return;
    shape.radius = radius;
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    [tint getRed:&red green:&green blue:&blue alpha:&alpha];
    shape.tint[0] = (float)red;
    shape.tint[1] = (float)green;
    shape.tint[2] = (float)blue;
    shape.tint[3] = (float)alpha;
    shapes.push_back(shape);
  };

  if (_trainerButton && !_trainerButton.hidden) {
    appendShape([self convertRect:_trainerButton.bounds fromView:_trainerButton],
                CGRectGetHeight(_trainerButton.bounds) * 0.5,
                [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17]);
  }

  if (_trainerPanel && !_trainerPanel.hidden && _trainerGlass) {
    UIView* glassContent = _trainerGlass.contentView;
    appendShape([self convertRect:_trainerHeaderGlass.frame fromView:glassContent],
                13.0, [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17]);
    appendShape([self convertRect:_trainerSidebarGlass.frame fromView:glassContent],
                18.0, [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17]);
    appendShape([self convertRect:_trainerMiddleGlass.frame fromView:glassContent],
                18.0, [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17]);
    appendShape([self convertRect:_trainerDetailGlass.frame fromView:glassContent],
                18.0, [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17]);
    if (_trainerSelectionGlass) {
      appendShape([self convertRect:_trainerSelectionGlass.frame fromView:_trainerCategoryScroll],
                  10.0, [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.17]);
    }
  }

  [_trainerGlassMetalView setGlassShapes:shapes];
}

- (void)updateSensitivityLabel {
  _sensLabel.text = [NSString stringWithFormat:@"%.0fx", _lookSensitivity];
}

- (void)changeLookSensitivity:(UIButton*)sender {
  _lookSensitivity = std::clamp<CGFloat>(_lookSensitivity + (sender == _sensUp ? 1 : -1), 1, 30);
  [[NSUserDefaults standardUserDefaults] setDouble:_lookSensitivity forKey:@"GtaivTouchLookSensitivity"];
  [self updateSensitivityLabel];
}

- (void)setTrainerButtonGlassTintAlpha:(CGFloat)alpha {
  if (!_trainerButtonGlass) return;
  if (@available(iOS 26.0, *)) {
    UIGlassEffect* glass = (UIGlassEffect*)_trainerButtonGlass.effect;
    glass.tintColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:alpha];
    _trainerButtonGlass.effect = glass;
  }
}

- (void)fadeTrainerButton {
  if (!_trainerButton || _trainerButton.hidden) return;
  const NSUInteger generation = _trainerButtonPulseGeneration;
  [UIView animateWithDuration:0.55 delay:0.95
      options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
      animations:^{
        if (generation != self->_trainerButtonPulseGeneration) return;
        self->_trainerButton.alpha = self->_trainerButtonBaseAlpha * 0.72;
        self->_trainerButton.layer.shadowOpacity = 0.12;
        self->_trainerButton.layer.shadowRadius = 7.0;
        self->_trainerButton.layer.borderColor =
            [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.40].CGColor;
        self->_trainerButton.layer.borderWidth = 0.8;
        self->_trainerButtonGlow.alpha = 0.0;
        self->_trainerButtonGlow.backgroundColor =
            [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.10];
        self->_trainerButtonGlow.layer.shadowOpacity = 0.0;
        [self setTrainerButtonGlassTintAlpha:0.17];
      } completion:nil];
}

- (void)pressTrainerButtonGlass {
  [_trainerGlassMetalView setButtonPressed:YES];
}

- (void)releaseTrainerButtonGlass {
  [_trainerGlassMetalView setButtonPressed:NO];
}

- (void)revealTrainerButton {
  if (!_trainerButton || _trainerButton.hidden) return;

  // Each tap invalidates the previous fade and restarts a visible spring pulse.
  ++_trainerButtonPulseGeneration;
  const NSUInteger generation = _trainerButtonPulseGeneration;
  [_trainerButton.layer removeAllAnimations];
  [_trainerButtonGlow.layer removeAllAnimations];
  _trainerButton.alpha = _trainerButtonBaseAlpha;
  _trainerButtonGlow.alpha = 1.0;
  _trainerButtonGlow.backgroundColor =
      [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.28];
  _trainerButtonGlow.transform = CGAffineTransformIdentity;
  _trainerButtonGlow.layer.borderColor =
      [UIColor colorWithRed:1 green:.59 blue:.055 alpha:0.98].CGColor;
  _trainerButtonGlow.layer.shadowOpacity = 1.0;
  _trainerButtonGlow.layer.shadowRadius = 24.0;
  _trainerButtonGlow.layer.shadowPath =
      [UIBezierPath bezierPathWithRoundedRect:_trainerButtonGlow.bounds cornerRadius:13].CGPath;
  _trainerButton.transform = CGAffineTransformIdentity;
  _trainerButton.layer.borderColor =
      [UIColor colorWithRed:1 green:.59 blue:.055 alpha:0.98].CGColor;
  _trainerButton.layer.borderWidth = 1.5;
  _trainerButton.layer.shadowColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:1].CGColor;
  _trainerButton.layer.shadowOpacity = 1.0;
  _trainerButton.layer.shadowRadius = 24.0;
  _trainerButton.layer.shadowOffset = CGSizeZero;
  [self setTrainerButtonGlassTintAlpha:0.42];

  [UIView animateWithDuration:0.15 delay:0
      usingSpringWithDamping:0.48 initialSpringVelocity:0.95
      options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
      animations:^{
        self->_trainerButton.transform = CGAffineTransformMakeScale(1.10, 1.08);
        self->_trainerButtonGlow.transform = CGAffineTransformMakeScale(1.16, 1.30);
      } completion:^(BOOL finished) {
        if (generation != self->_trainerButtonPulseGeneration) return;
        [UIView animateWithDuration:0.22 delay:0
            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
            animations:^{
              self->_trainerButton.transform = CGAffineTransformIdentity;
               self->_trainerButtonGlow.transform = CGAffineTransformIdentity;
            } completion:nil];
      }];
  [self fadeTrainerButton];
}

- (void)stopTrainerInteraction:(NSNotification*)notification {
  _trainerDragging=NO; _trainerMoved=NO;
  [_trainerButton cancelTrackingWithEvent:nil];
  _trainerButton.transform=CGAffineTransformIdentity;
  [self releaseTrainerButtonGlass];
}
- (void)closeWardrobe {
  _wardrobe.hidden=YES; _trainerPanel.hidden=NO;
  [self updateMetalGlassGeometry];
}
- (void)tryWardrobeItem:(UIButton*)item {
  BOOL ok=GtaivTrainerQueueCommand((int)item.tag);
  for(UIView* row in _wardrobeList.subviews)
    if([row isKindOfClass:UIButton.class]) row.backgroundColor=[UIColor colorWithWhite:1 alpha:.07];
  item.backgroundColor=ok ? [UIColor colorWithRed:.63 green:.18 blue:.015 alpha:1] : UIColor.systemRedColor;
}
- (void)handleTrainerLongPress:(UILongPressGestureRecognizer*)gesture {
  if (_editing) return;
  if (gesture.state == UIGestureRecognizerStateBegan) {
    _trainerDragging = YES;
    _trainerMoved = NO;
    const CGPoint p = [gesture locationInView:self];
    _trainerDragOffset = CGPointMake(_trainerButton.center.x - p.x, _trainerButton.center.y - p.y);
    _trainerButton.layer.shadowOpacity = 0.0;
    _trainerButton.transform = CGAffineTransformMakeScale(1.08, 1.08);
  } else if (gesture.state == UIGestureRecognizerStateChanged && _trainerDragging) {
    const CGPoint p = [gesture locationInView:self];
    const CGFloat halfW = CGRectGetWidth(_trainerButton.bounds) * 0.5;
    const CGFloat halfH = CGRectGetHeight(_trainerButton.bounds) * 0.5;
    _trainerButton.center = CGPointMake(
        std::clamp<CGFloat>(p.x + _trainerDragOffset.x, halfW, std::max<CGFloat>(halfW, self.bounds.size.width - halfW)),
        std::clamp<CGFloat>(p.y + _trainerDragOffset.y, halfH, std::max<CGFloat>(halfH, self.bounds.size.height - halfH)));
    _trainerButtonGlow.center = _trainerButton.center;
    _trainerMoved = YES; [self updateMetalGlassGeometry];
  } else if ((gesture.state == UIGestureRecognizerStateEnded ||
              gesture.state == UIGestureRecognizerStateCancelled ||
              gesture.state == UIGestureRecognizerStateFailed) && _trainerDragging) {
    _trainerDragging = NO;
    _trainerButton.transform = CGAffineTransformIdentity;
    _trainerButton.layer.shadowOpacity = 0.0;
    if (_trainerMoved) {
      NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
      [defaults setDouble:_trainerButton.center.x / std::max<CGFloat>(1, self.bounds.size.width)
                   forKey:@"GtaivTrainerButtonX"];
      [defaults setDouble:_trainerButton.center.y / std::max<CGFloat>(1, self.bounds.size.height)
                   forKey:@"GtaivTrainerButtonY"];
    }
    _trainerMoved=NO;
    [self releaseTrainerButtonGlass];
    [self updateMetalGlassGeometry];
  }
}

- (void)toggleTrainerPanel {
  if (_editing || _pcTrainerEditing) return;
  if (_trainerDragging) return;
  if (!_wardrobe.hidden) { [self closeWardrobe]; return; }
  _trainerPanel.hidden = !_trainerPanel.hidden;
  if(!_trainerPanel.hidden) {
    [NSNotificationCenter.defaultCenter postNotificationName:@"LibertyTrainerOpened" object:nil];
    [self updateAvailableVehicleExtras];
  }
  [self updateMetalGlassGeometry];
}

- (void)showTrainerDetail:(NSString*)title command:(NSInteger)command enabled:(BOOL)enabled {
  _trainerDetailTitle.text = title ?: @"LIBERTY PRO";
  if (command == -1 || command == -2 || (command >= 1000 && command < 1200)) {
    _trainerDetailText.text = @"Каталог транспорта Liberty City. Выберите модель, затем отправьте команду создания в игровой поток.";
    if (@available(iOS 13.0, *)) _trainerDetailIcon.image = [UIImage systemImageNamed:@"car.side.fill"];
  } else if ((command >= 50 && command <= 60) || (command >= 72 && command <= 80)) {
    _trainerDetailText.text = @"Одежда, текстуры и аксессуары, доступные текущей модели Нико. GTA IV одновременно отображает не более двух аксессуаров.";
    if (@available(iOS 13.0, *)) _trainerDetailIcon.image = [UIImage systemImageNamed:@"tshirt.fill"];
  } else if (command >= 93 && command <= 96) {
    const NSInteger level = command == 93 ? GtaivTrainerCurrentVehicleEngineLevel()
        : command == 94 ? GtaivTrainerCurrentVehicleBrakeLevel()
        : command == 95 ? GtaivTrainerCurrentVehicleSuspensionLevel()
                        : GtaivTrainerCurrentVehicleTractionLevel();
    NSString* part = command == 93 ? @"Двигатель"
        : command == 94 ? @"Тормоза"
        : command == 95 ? @"Подвеска" : @"Сцепление шин";
    _trainerDetailTitle.text = [NSString stringWithFormat:@"%@ · уровень %ld/3",
        part, (long)level];
    _trainerDetailText.text =
        @"Независимая настройка текущей машины. Параметры рассчитываются от заводской handling-записи конкретной модели и применяются только к этому экземпляру автомобиля.";
    if (@available(iOS 13.0, *)) _trainerDetailIcon.image = [UIImage systemImageNamed:@"wrench.and.screwdriver.fill"];
  } else if (command >= 84 && command <= 92) {
    const unsigned extra = (unsigned)(command - 83);
    const uint32_t modelHash = GtaivTrainerCurrentVehicleModelHash();
    const char* rawContext = recomp::gen::trainer::VehicleExtraContext(modelHash, extra);
    NSString* context = [NSString stringWithUTF8String:rawContext ?: "кузовной элемент"];
    _trainerDetailTitle.text = [NSString stringWithFormat:@"%@ · Extra %u", context, extra];
    _trainerDetailText.text = @"Реальная съёмная деталь, встроенная в геометрию этой модели GTA IV. Переключение учитывает вложенные Extra и порядок родительских элементов. На повреждённой машине включение блокируется, когда игра не предоставляет безопасный режим без автоматического ремонта.";
    if (@available(iOS 13.0, *)) _trainerDetailIcon.image = [UIImage systemImageNamed:@"wrench.and.screwdriver.fill"];
  } else if (command == 6 || command == 24 || command == 33 || command == 41 ||
             (command >= 61 && command <= 71) || command == 82 || command == 83 ||
             (command >= 93 && command <= 96)) {
    _trainerDetailText.text = enabled
        ? @"Настройка транспорта активирована. Результат зависит от того, находится ли персонаж в автомобиле."
        : @"Настройка текущего автомобиля: окраска, состояние двигателя, сцепление и защита кузова. Для применения нужно находиться в машине.";
    if (@available(iOS 13.0, *)) _trainerDetailIcon.image = [UIImage systemImageNamed:@"wrench.and.screwdriver.fill"];
  } else {
    _trainerDetailText.text = enabled
        ? @"Переключатель отправил команду в игровой поток. Состояние сохранено в настройках трейнера."
        : @"Разовая команда или игровой переключатель. Изменения применяются непосредственно в GTA IV.";
    if (@available(iOS 13.0, *)) _trainerDetailIcon.image = [UIImage systemImageNamed:@"slider.horizontal.3"];
  }
  _trainerDetailHint.text = enabled ? @"СОСТОЯНИЕ  ·  ВКЛ" : @"GTA IV  ·  LIBERTY PRO";
}

- (void)selectTrainerCategory:(UIButton*)sender {
  NSArray<NSString*>* names = @[@"ИГРОК", @"ОРУЖИЕ", @"ТРАНСПОРТ", @"МИР", @"ВНЕШНОСТЬ", @"ТЮНИНГ"];
  const NSInteger index = sender ? sender.tag : 0;
  if (index < 0 || index >= (NSInteger)names.count) return;
  _selectedTrainerCategory = index;
  NSString* selected = names[(NSUInteger)index];
  for (NSUInteger i = 0; i < _trainerCategoryButtons.count; ++i) {
    UIButton* tab = _trainerCategoryButtons[i];
    const BOOL active = (NSInteger)i == index;
    tab.backgroundColor = active ? [UIColor colorWithRed:.85 green:.20 blue:.015 alpha:.42] : UIColor.clearColor;
    tab.layer.borderWidth = active ? 0.65 : 0.35;
    tab.layer.borderColor = active
        ? [UIColor colorWithRed:1 green:.59 blue:.055 alpha:0.50].CGColor
        : [UIColor colorWithWhite:1 alpha:0.08].CGColor;
    [tab setTitleColor:active
        ? [UIColor colorWithRed:1 green:.88 blue:.71 alpha:1]
        : [UIColor colorWithWhite:0.78 alpha:1] forState:UIControlStateNormal];
  }
  if (_trainerSelectionGlass && sender && !CGRectIsEmpty(sender.frame)) {
    const CGRect target = CGRectInset(sender.frame, 0.5, 0.5);
    _trainerSelectionGlass.frame = target;
  }
  for (NSString* name in _trainerCategoryPages)
    _trainerCategoryPages[name].hidden = ![name isEqualToString:selected];
  _trainerStatusLabel.text = [NSString stringWithFormat:@"%@  /  SELECT AN ACTION", selected];
  _trainerStatusLabel.textColor = [UIColor colorWithRed:1 green:.59 blue:.055 alpha:1];
  [self showTrainerDetail:selected command:-999 enabled:NO];
  const BOOL showVehicle = index == 2;
  _vehiclePrevButton.hidden = !showVehicle;
  _vehicleNextButton.hidden = !showVehicle;
  _vehicleIndexLabel.hidden = !showVehicle;
  _vehicleSpawnCardButton.hidden = !showVehicle;
  if (showVehicle) [self updateVehicleCard];
  if(index==5) [self updateAvailableVehicleExtras];
  [self updateMetalGlassGeometry];
}

- (void)handleVehicleExtraToggle:(GtaivGlassSwitch*)sender {
  const NSInteger command = sender.tag;
  const BOOL accepted = GtaivTrainerQueueCommand((int)command);
  UIView* row = sender.superview;
  UILabel* label = row.subviews.count > 0 && [row.subviews[0] isKindOfClass:[UILabel class]]
      ? (UILabel*)row.subviews[0] : nil;
  if (!accepted) {
    [sender setOn:!sender.isOn animated:YES];
    _trainerStatusLabel.text = @"Очередь заполнена — повторите";
    _trainerStatusLabel.textColor = UIColor.systemRedColor;
    return;
  }
  row.layer.borderColor = sender.isOn
      ? [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.92].CGColor
      : [UIColor colorWithWhite:1 alpha:0.22].CGColor;
  NSString* title = label.text ?: [NSString stringWithFormat:@"Extra %ld", (long)(command - 83)];
  _trainerStatusLabel.text = [NSString stringWithFormat:@"%@  ·  %@",
      title, sender.isOn ? @"ВКЛЮЧЕНИЕ" : @"ОТКЛЮЧЕНИЕ"];
  _trainerStatusLabel.textColor = [UIColor colorWithRed:1 green:.59 blue:.055 alpha:1];
  [self showTrainerDetail:title command:command enabled:sender.isOn];
}

- (void)handleTrainerToggle:(GtaivGlassSwitch*)sender {
  const NSInteger command = sender.tag;
  const BOOL accepted = GtaivTrainerQueueCommand((int)command);
  if (!accepted) {
    [sender setOn:!sender.isOn animated:YES];
    _trainerStatusLabel.text = @"Очередь заполнена — повторите";
    _trainerStatusLabel.textColor = UIColor.systemRedColor;
    return;
  }
  NSString* stateKey = [NSString stringWithFormat:@"GtaivTrainerToggle_%ld", (long)command];
  [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:stateKey];
  UIView* row = sender.superview;
  row.layer.borderColor = sender.isOn
      ? [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.85].CGColor
      : [UIColor colorWithWhite:1 alpha:0.075].CGColor;
  _trainerStatusLabel.text = [NSString stringWithFormat:@"%@: %@",
      ((UILabel*)row.subviews.firstObject).text, sender.isOn ? @"ВКЛ" : @"ВЫКЛ"];
  _trainerStatusLabel.textColor = sender.isOn
      ? [UIColor colorWithRed:1 green:.59 blue:.055 alpha:1]
      : [UIColor colorWithWhite:0.82 alpha:1];
  [self showTrainerDetail:((UILabel*)row.subviews.firstObject).text command:command enabled:sender.isOn];
}

- (UIViewController*)trainerPresenter {
  UIResponder* responder = self;
  while ((responder = [responder nextResponder])) {
    if ([responder isKindOfClass:[UIViewController class]])
      return (UIViewController*)responder;
  }
  return nil;
}

- (void)showNeonHeightOffsetEditorForModel:(uint32_t)modelHash {
  if (!modelHash) return;
  UIViewController* presenter = [self trainerPresenter];
  if (!presenter) return;
  const float current = GtaivTrainerLoadNeonHeightOffset(modelHash);
  UIAlertController* alert = [UIAlertController
      alertControllerWithTitle:@"Смещение высоты профиля"
      message:@"Отдельное смещение для всей раскладки этой модели. Допустимый диапазон: −0.50…+0.50."
      preferredStyle:UIAlertControllerStyleAlert];
  [alert addTextFieldWithConfigurationHandler:^(UITextField* field) {
    field.keyboardType = UIKeyboardTypeDecimalPad;
    field.text = [NSString stringWithFormat:@"%.3f", current];
    field.placeholder = @"0.000";
  }];
  [alert addAction:[UIAlertAction actionWithTitle:@"Отмена"
      style:UIAlertActionStyleCancel handler:nil]];
  [alert addAction:[UIAlertAction actionWithTitle:@"Сохранить"
      style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction* action) {
    NSString* raw = alert.textFields.firstObject.text ?: @"";
    NSString* normalized =
        [[raw stringByReplacingOccurrencesOfString:@"," withString:@"."]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSScanner* scanner = [NSScanner scannerWithString:normalized];
    double parsed = 0.0;
    if (![scanner scanDouble:&parsed] || !scanner.isAtEnd || !std::isfinite(parsed)) {
      self->_trainerStatusLabel.text = @"Некорректное смещение высоты";
      self->_trainerStatusLabel.textColor = UIColor.systemRedColor;
      return;
    }
    const float value = std::clamp(static_cast<float>(parsed), -0.5f, 0.5f);
    if (!GtaivTrainerSaveNeonHeightOffset(modelHash, value)) {
      self->_trainerStatusLabel.text = @"Не удалось сохранить смещение";
      self->_trainerStatusLabel.textColor = UIColor.systemRedColor;
      return;
    }
    if (GtaivTrainerQueueCommand(97)) {
      self->_trainerStatusLabel.text =
          [NSString stringWithFormat:@"Смещение высоты сохранено: %+.3f", value];
      self->_trainerStatusLabel.textColor = UIColor.systemGreenColor;
    } else {
      self->_trainerStatusLabel.text =
          @"Смещение сохранено; пересядьте в другой автомобиль для применения";
      self->_trainerStatusLabel.textColor = UIColor.systemOrangeColor;
    }
  }]];
  [presenter presentViewController:alert animated:YES completion:nil];
}

- (void)showNeonProfileEditor {
  const uint32_t modelHash = GtaivTrainerCurrentVehicleModelHash();
  if (!modelHash) {
    _trainerStatusLabel.text = @"Сначала сядьте в автомобиль";
    _trainerStatusLabel.textColor = UIColor.systemOrangeColor;
    return;
  }
  NSMutableArray* zones = [NSMutableArray arrayWithCapacity:4];
  std::size_t counts[4]{};
  const bool hasProfile = GtaivTrainerNeonProfileCounts(modelHash, counts);
  std::size_t total = 0;
  for (std::size_t count : counts) total += count;
  std::vector<float> packed(total * 3);
  const bool loadedProfile = hasProfile &&
      total > 0 &&
      GtaivTrainerLoadNeonProfile(modelHash, packed.data(), total, counts);
  if (loadedProfile) {
    std::size_t cursor = 0;
    for (std::size_t zone = 0; zone < 4; ++zone) {
      NSMutableArray* points = [NSMutableArray arrayWithCapacity:counts[zone]];
      for (std::size_t i = 0; i < counts[zone]; ++i) {
        [points addObject:@[@(packed[cursor]), @(packed[cursor + 1]), @(packed[cursor + 2])]];
        cursor += 3;
      }
      [zones addObject:points];
    }
  } else {
    for (NSUInteger zone = 0; zone < 4; ++zone)
      [zones addObject:[NSMutableArray array]];
    // Start the editor from the same model-specific automatic geometry used
    // by the renderer. The user can adjust it and save a persistent profile.
    float rawBounds[6]{};
    if (GtaivTrainerCurrentVehicleNeonBounds(modelHash, rawBounds)) {
      const recomp::gen::trainer::neon::Bounds bounds{
          rawBounds[0], rawBounds[1], rawBounds[2],
          rawBounds[3], rawBounds[4], rawBounds[5]};
      const auto automatic =
          recomp::gen::trainer::neon::GenerateAutomaticLayout(modelHash, bounds);
      if (automatic.Valid()) {
        for (std::size_t zone = 0; zone < 4; ++zone) {
          NSMutableArray* points = zones[zone];
          for (const auto& point : automatic.zones[zone]) {
            [points addObject:@[@(point.x), @(point.y), @(point.z)]];
          }
        }
      }
    }
  }

  UIViewController* presenter = [self trainerPresenter];
  if (!presenter) return;
  const char* rawModelName =
      recomp::gen::trainer::neon::VehicleModelName(modelHash);
  NSString* modelName = rawModelName
      ? [NSString stringWithUTF8String:rawModelName]
      : [NSString stringWithFormat:@"UNKNOWN %08X", modelHash];
  UIAlertController* menu = [UIAlertController
      alertControllerWithTitle:[NSString stringWithFormat:@"NEON · %@ · %08X", modelName, modelHash]
      message:@"Каждая зона хранит собственные локальные координаты X, Y, Z. Изменения сохраняются отдельно для этой модели."
      preferredStyle:UIAlertControllerStyleActionSheet];
  NSArray* names = @[@"Front · перед", @"Left · левый борт",
                     @"Right · правый борт", @"Rear · зад"];
  for (NSUInteger zone = 0; zone < 4; ++zone) {
    NSString* title = [NSString stringWithFormat:@"%@  ·  %lu точек",
        names[zone], (unsigned long)[zones[zone] count]];
    [menu addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction* action) {
      [self showNeonProfileZone:zone modelHash:modelHash zones:zones];
    }]];
  }
  const float heightOffset = GtaivTrainerLoadNeonHeightOffset(modelHash);
  [menu addAction:[UIAlertAction actionWithTitle:
      [NSString stringWithFormat:@"Смещение высоты · %+.3f", heightOffset]
      style:UIAlertActionStyleDefault
      handler:^(__unused UIAlertAction* action) {
    [self showNeonHeightOffsetEditorForModel:modelHash];
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:@"Параметры неона этой модели"
      style:UIAlertActionStyleDefault
      handler:^(__unused UIAlertAction* action) {
    [self showNeonModelSettingsEditorForModel:modelHash];
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:@"Сбросить профиль модели" style:UIAlertActionStyleDestructive
      handler:^(__unused UIAlertAction* action) {
    GtaivTrainerDeleteNeonProfile(modelHash);
    if (GtaivTrainerQueueCommand(97))
      self->_trainerStatusLabel.text = @"Профиль удалён; восстановлена автоматическая раскладка";
    else
      self->_trainerStatusLabel.text = @"Профиль удалён; пересаживание в другой автомобиль применит сброс";
  }]];
  [menu addAction:[UIAlertAction actionWithTitle:@"Закрыть" style:UIAlertActionStyleCancel handler:nil]];
  menu.popoverPresentationController.sourceView = self;
  menu.popoverPresentationController.sourceRect = self.bounds;
  [presenter presentViewController:menu animated:YES completion:nil];
}

- (void)showNeonModelSettingsEditorForModel:(uint32_t)modelHash {
  if (!modelHash) return;
  int enabled = 1, red = 0, green = 100, blue = 255;
  float intensity = 40.0f;
  GtaivTrainerLoadNeonModelSettings(modelHash, &enabled, &intensity,
                                    &red, &green, &blue);
  UIAlertController* alert = [UIAlertController
      alertControllerWithTitle:@"Параметры неона модели"
      message:@"Значения сохраняются отдельно для выбранной модели. По умолчанию: включён, интенсивность 40, RGB 0/100/255."
      preferredStyle:UIAlertControllerStyleAlert];
  NSArray<NSString*>* labels = @[@"Включён (1/0)", @"Интенсивность (0–255)",
                                  @"Красный (0–255)", @"Зелёный (0–255)",
                                  @"Синий (0–255)"];
  NSArray<NSString*>* values = @[@(enabled).stringValue,
      [NSString stringWithFormat:@"%.2f", intensity], @(red).stringValue,
      @(green).stringValue, @(blue).stringValue];
  for (NSUInteger index = 0; index < labels.count; ++index) {
    [alert addTextFieldWithConfigurationHandler:^(UITextField* field) {
      field.placeholder = labels[index];
      field.text = values[index];
      field.keyboardType = UIKeyboardTypeDecimalPad;
    }];
  }
  __weak GtaivTouchView* weakSelf = self;
  [alert addAction:[UIAlertAction actionWithTitle:@"Сохранить"
      style:UIAlertActionStyleDefault
      handler:^(__unused UIAlertAction* action) {
    GtaivTouchView* strongSelf = weakSelf;
    if (!strongSelf) return;
    NSArray<UITextField*>* fields = alert.textFields;
    int parsed[5]{};
    double parsedValues[5]{};
    for (NSUInteger index = 0; index < 5; ++index) {
      NSString* raw = [fields[index].text stringByReplacingOccurrencesOfString:@"," withString:@"."];
      NSScanner* scanner = [NSScanner scannerWithString:raw];
      double value = 0.0;
      if (![scanner scanDouble:&value] || !scanner.isAtEnd || !std::isfinite(value)) {
        strongSelf->_trainerStatusLabel.text = @"Некорректное значение параметров";
        strongSelf->_trainerStatusLabel.textColor = UIColor.systemRedColor;
        return;
      }
      if (index == 1) {
        if (value < 0.0 || value > 255.0) {
          strongSelf->_trainerStatusLabel.text = @"Интенсивность должна быть от 0 до 255";
          strongSelf->_trainerStatusLabel.textColor = UIColor.systemRedColor;
          return;
        }
      } else if (value < 0.0 || value > 255.0 ||
                 std::floor(value) != value ||
                 (index == 0 && value > 1.0)) {
        strongSelf->_trainerStatusLabel.text = @"Включённость: 0/1; RGB: целые 0–255";
        strongSelf->_trainerStatusLabel.textColor = UIColor.systemRedColor;
        return;
      }
      parsed[index] = (int)value;
      parsedValues[index] = value;
    }
    const BOOL saved = GtaivTrainerSaveNeonModelSettings(
        modelHash, parsed[0], (float)parsedValues[1],
        parsed[2], parsed[3], parsed[4]);
    const BOOL queued = saved && GtaivTrainerQueueCommand(97);
    strongSelf->_trainerStatusLabel.text = queued
        ? @"Параметры неона модели сохранены"
        : (saved ? @"Сохранено; пересаживание применит параметры" : @"Ошибка сохранения параметров");
    strongSelf->_trainerStatusLabel.textColor = saved
        ? [UIColor colorWithRed:0.56 green:0.82 blue:1 alpha:1]
        : UIColor.systemRedColor;
  }]];
  [alert addAction:[UIAlertAction actionWithTitle:@"Отмена"
      style:UIAlertActionStyleCancel handler:nil]];
  UIViewController* presenter = [self trainerPresenter];
  if (presenter) [presenter presentViewController:alert animated:YES completion:nil];
}

- (BOOL)saveNeonProfileModel:(uint32_t)modelHash zones:(NSArray*)zones {
  if (!modelHash || zones.count != 4) return NO;
  std::size_t counts[4]{};
  std::size_t total = 0;
  for (NSUInteger zone = 0; zone < 4; ++zone) {
    NSArray* points = zones[zone];
    if (![points isKindOfClass:NSArray.class] ||
        points.count > recomp::gen::trainer::neon::kMaxProfilePointsPerZone) return NO;
    counts[zone] = points.count;
    total += counts[zone];
  }
  if (!total) {
    // An entirely empty four-zone layout means "remove the custom profile"
    // and restore the generated fallback for this model.
    GtaivTrainerDeleteNeonProfile(modelHash);
    return YES;
  }
  std::vector<float> packed;
  packed.reserve(total * 3);
  for (NSUInteger zone = 0; zone < 4; ++zone) {
    for (NSArray* point in zones[zone]) {
      if (![point isKindOfClass:NSArray.class] || point.count != 3) return NO;
      for (NSNumber* value in point) {
        if (![value isKindOfClass:NSNumber.class]) return NO;
        const float coordinate = value.floatValue;
        if (!std::isfinite(coordinate) || std::fabs(coordinate) > 20.0f) return NO;
        packed.push_back(coordinate);
      }
    }
  }
  return GtaivTrainerSaveNeonProfile(modelHash, packed.data(), counts) ? YES : NO;
}

- (void)showNeonProfileZone:(NSUInteger)zone modelHash:(uint32_t)modelHash
                      zones:(NSMutableArray*)zones {
  if (zone >= 4) return;
  NSArray* names = @[@"Front", @"Left", @"Right", @"Rear"];
  NSMutableArray* points = zones[zone];
  UIViewController* presenter = [self trainerPresenter];
  if (!presenter) return;
  const char* rawModelName =
      recomp::gen::trainer::neon::VehicleModelName(modelHash);
  NSString* modelName = rawModelName
      ? [NSString stringWithUTF8String:rawModelName]
      : [NSString stringWithFormat:@"UNKNOWN %08X", modelHash];
  UIAlertController* menu = [UIAlertController
      alertControllerWithTitle:[NSString stringWithFormat:@"%@ · %@ · %08X",
          names[zone], modelName, modelHash]
      message:@"Выберите точку для изменения или добавьте новую."
      preferredStyle:UIAlertControllerStyleActionSheet];
  for (NSUInteger index = 0; index < points.count; ++index) {
    NSArray* p = points[index];
    NSString* title = [NSString stringWithFormat:@"#%lu  %.3f, %.3f, %.3f",
        (unsigned long)(index + 1), [p[0] floatValue], [p[1] floatValue], [p[2] floatValue]];
    [menu addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction* action) {
      [self showNeonPointEditor:index zone:zone modelHash:modelHash zones:zones];
    }]];
  }
  [menu addAction:[UIAlertAction actionWithTitle:@"＋ Добавить точку" style:UIAlertActionStyleDefault
      handler:^(__unused UIAlertAction* action) {
    [self showNeonPointEditor:NSNotFound zone:zone modelHash:modelHash zones:zones];
  }]];
  if (points.count) {
    [menu addAction:[UIAlertAction actionWithTitle:@"Очистить эту зону" style:UIAlertActionStyleDestructive
        handler:^(__unused UIAlertAction* action) {
      [points removeAllObjects];
      if ([self saveNeonProfileModel:modelHash zones:zones]) {
        if (GtaivTrainerQueueCommand(97))
          self->_trainerStatusLabel.text = @"Зона очищена и профиль сохранён";
        else
          self->_trainerStatusLabel.text = @"Сохранено; для применения пересядьте в другой автомобиль и обратно";
      } else {
        self->_trainerStatusLabel.text = @"Не удалось сохранить профиль";
      }
    }]];
  }
  [menu addAction:[UIAlertAction actionWithTitle:@"Назад" style:UIAlertActionStyleCancel
      handler:^(__unused UIAlertAction* action) { [self showNeonProfileEditor]; }]];
  menu.popoverPresentationController.sourceView = self;
  menu.popoverPresentationController.sourceRect = self.bounds;
  [presenter presentViewController:menu animated:YES completion:nil];
}

- (void)showNeonPointEditor:(NSUInteger)index zone:(NSUInteger)zone
                  modelHash:(uint32_t)modelHash zones:(NSMutableArray*)zones {
  if (zone >= 4) return;
  NSMutableArray* points = zones[zone];
  const BOOL editing = index != NSNotFound && index < points.count;
  NSArray* existing = editing ? points[index] : nil;
  UIAlertController* alert = [UIAlertController
      alertControllerWithTitle:editing ? @"Изменить координаты" : @"Новая точка"
      message:@"Локальные координаты относительно центра модели."
      preferredStyle:UIAlertControllerStyleAlert];
  NSArray* labels = @[@"X", @"Y", @"Z"];
  for (NSUInteger axis = 0; axis < 3; ++axis) {
    [alert addTextFieldWithConfigurationHandler:^(UITextField* field) {
      field.placeholder = labels[axis];
      field.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
      field.text = editing ? [NSString stringWithFormat:@"%.3f", [existing[axis] floatValue]]
                           : (axis == 2 ? @"-0.400" : @"0.000");
    }];
  }
  [alert addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
  [alert addAction:[UIAlertAction actionWithTitle:@"Сохранить" style:UIAlertActionStyleDefault
      handler:^(__unused UIAlertAction* action) {
    NSMutableArray* point = [NSMutableArray arrayWithCapacity:3];
    for (UITextField* field in alert.textFields) {
      NSString* value = [field.text stringByTrimmingCharactersInSet:
          NSCharacterSet.whitespaceAndNewlineCharacterSet];
      if (!value.length) {
        self->_trainerStatusLabel.text = @"Введите все три координаты";
        return;
      }
      NSString* normalized = [value stringByReplacingOccurrencesOfString:@"," withString:@"."];
      NSScanner* scanner = [NSScanner scannerWithString:normalized];
      double coordinate = 0.0;
      if (![scanner scanDouble:&coordinate] || !scanner.isAtEnd ||
          !std::isfinite(coordinate) || std::fabs(coordinate) > 20.0) {
        self->_trainerStatusLabel.text = @"Введите число от -20 до 20 (например, 0.125)";
        return;
      }
      [point addObject:@(coordinate)];
    }
    if (editing) points[index] = point;
    else if (points.count < recomp::gen::trainer::neon::kMaxProfilePointsPerZone)
      [points addObject:point];
    else {
      self->_trainerStatusLabel.text = @"Достигнут лимит точек в зоне";
      return;
    }
    if ([self saveNeonProfileModel:modelHash zones:zones]) {
      if (GtaivTrainerQueueCommand(97)) {
        self->_trainerStatusLabel.text = @"Точка сохранена для этой модели";
        self->_trainerStatusLabel.textColor = UIColor.systemGreenColor;
      } else {
        self->_trainerStatusLabel.text = @"Сохранено; пересаживание в другой автомобиль применит профиль";
        self->_trainerStatusLabel.textColor = UIColor.systemOrangeColor;
      }
    } else {
      self->_trainerStatusLabel.text = @"Ошибка сохранения профиля";
      self->_trainerStatusLabel.textColor = UIColor.systemRedColor;
    }
  }]];
  if (editing) {
    [alert addAction:[UIAlertAction actionWithTitle:@"Дублировать точку" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction* action) {
      if (points.count >= recomp::gen::trainer::neon::kMaxProfilePointsPerZone) {
        self->_trainerStatusLabel.text = @"Достигнут лимит точек в зоне";
        return;
      }
      [points insertObject:[existing mutableCopy] atIndex:index + 1];
      if ( [self saveNeonProfileModel:modelHash zones:zones] ) {
        if (GtaivTrainerQueueCommand(97))
          self->_trainerStatusLabel.text = @"Точка продублирована";
        else
          self->_trainerStatusLabel.text = @"Дубликат сохранён; смените автомобиль для применения";
      } else {
        self->_trainerStatusLabel.text = @"Ошибка сохранения профиля";
      }
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Удалить точку" style:UIAlertActionStyleDestructive
        handler:^(__unused UIAlertAction* action) {
      [points removeObjectAtIndex:index];
      if ([self saveNeonProfileModel:modelHash zones:zones]) {
        if (GtaivTrainerQueueCommand(97))
          self->_trainerStatusLabel.text = @"Точка удалена";
        else
          self->_trainerStatusLabel.text = @"Удалено; пересядьте в другой автомобиль для применения";
      } else {
        self->_trainerStatusLabel.text = @"Ошибка сохранения профиля";
      }
    }]];
  }
  UIViewController* presenter = [self trainerPresenter];
  if (presenter) [presenter presentViewController:alert animated:YES completion:nil];
}

- (void)showNeonColorPicker {
  if (@available(iOS 14.0, *)) {
    UIColorPickerViewController* picker = [UIColorPickerViewController new];
    picker.delegate = self;
    picker.supportsAlpha = NO;
    const CGFloat r = GtaivTrainerLoadSetting(120, 0) / 255.0;
    const CGFloat g = GtaivTrainerLoadSetting(121, 100) / 255.0;
    const CGFloat b = GtaivTrainerLoadSetting(122, 255) / 255.0;
    picker.selectedColor = [UIColor colorWithRed:r green:g blue:b alpha:1];
    UIResponder* responder = self;
    UIViewController* presenter = nil;
    while ((responder = [responder nextResponder])) {
      if ([responder isKindOfClass:[UIViewController class]]) {
        presenter = (UIViewController*)responder;
        break;
      }
    }
    if (!presenter) {
      _trainerStatusLabel.text = @"Не удалось открыть выбор цвета";
      return;
    }
    [presenter presentViewController:picker animated:YES completion:nil];
  }
}

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController*)viewController {
  CGFloat r = 0, g = 0, b = 0, a = 1;
  if (![viewController.selectedColor getRed:&r green:&g blue:&b alpha:&a]) return;
  GtaivTrainerSaveSetting(120, (int)std::lround(std::clamp<CGFloat>(r, 0, 1) * 255));
  GtaivTrainerSaveSetting(121, (int)std::lround(std::clamp<CGFloat>(g, 0, 1) * 255));
  GtaivTrainerSaveSetting(122, (int)std::lround(std::clamp<CGFloat>(b, 0, 1) * 255));
  const BOOL accepted = GtaivTrainerQueueCommand(83);
  _trainerStatusLabel.text = accepted ? @"Цвет неона сохранён" : @"Очередь заполнена — повторите";
  _trainerStatusLabel.textColor = accepted
      ? [UIColor colorWithRed:0.56 green:0.82 blue:1 alpha:1] : UIColor.systemRedColor;
}

- (void)handleTrainerAction:(UIButton*)sender {
  const NSInteger command = sender.tag;
  if (command == -3) {
    _trainerPanel.hidden=YES; _wardrobe.hidden=NO;
    [self bringSubviewToFront:_wardrobe]; [self updateMetalGlassGeometry]; return;
  }
  if (command == 83) {
    [self showNeonColorPicker];
    return;
  }
  if (command == 97) {
    [self showNeonProfileEditor];
    return;
  }
  if (command == -1) {
    [self showVehicleCatalog];
    return;
  }
  if (command == -2) {
    if (!_hasVehicleSelection) {
      _trainerStatusLabel.text = @"Сначала выберите модель в каталоге";
      _trainerStatusLabel.textColor = UIColor.systemOrangeColor;
      return;
    }
    const int spawnCommand = 1000 + (int)_selectedVehicleIndex;
    const BOOL accepted = GtaivTrainerQueueCommand(spawnCommand);
    _trainerStatusLabel.text = accepted ? @"Создание транспорта: команда отправлена" : @"Очередь заполнена";
    _trainerStatusLabel.textColor = accepted ? [UIColor colorWithRed:0.48 green:0.78 blue:0.57 alpha:1] : UIColor.systemRedColor;
    return;
  }
  const BOOL accepted = GtaivTrainerQueueCommand((int)command);
  NSString* title = sender.currentTitle ?: @"Команда";
  [self showTrainerDetail:title command:command enabled:NO];
  _trainerStatusLabel.text = accepted ? [NSString stringWithFormat:@"%@  ·  QUEUED", title] : @"Очередь заполнена — повторите";
  _trainerStatusLabel.textColor = accepted ? [UIColor colorWithRed:0.48 green:0.78 blue:0.57 alpha:1] : UIColor.systemRedColor;
  sender.backgroundColor = accepted
      ? [UIColor colorWithRed:0.15 green:0.27 blue:0.20 alpha:1]
      : [UIColor colorWithRed:0.36 green:0.13 blue:0.13 alpha:1];
  [UIView animateWithDuration:0.35 delay:0.18 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
    sender.backgroundColor = [UIColor colorWithRed:0.105 green:0.12 blue:0.14 alpha:0.98];
  } completion:nil];
}

- (void)queueTrainerCommand:(int)command button:(UIButton*)button message:(NSString*)message {
  const BOOL accepted = GtaivTrainerQueueCommand(command);
  _trainerStatusLabel.text = accepted ? message : @"Очередь заполнена — повторите";
  _trainerStatusLabel.textColor = accepted ? UIColor.systemGreenColor : UIColor.systemRedColor;
  UIColor* oldColor = button.backgroundColor;
  button.backgroundColor = accepted ? [UIColor colorWithRed:0.18 green:0.48 blue:0.28 alpha:0.92] : [UIColor colorWithRed:0.62 green:0.16 blue:0.16 alpha:0.92];
  button.transform = CGAffineTransformMakeScale(0.97, 0.97);
  [UIView animateWithDuration:0.28 delay:0.12 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
    button.backgroundColor = oldColor;
    button.transform = CGAffineTransformIdentity;
  } completion:nil];
}

- (void)queueGodMode {
  [self queueTrainerCommand:1 button:_godModeButton message:@"Бессмертие: команда в очереди"];
}

- (void)queueHeal {
  [self queueTrainerCommand:2 button:_healButton message:@"Восстановление здоровья: команда в очереди"];
}

- (void)queueArmor {
  [self queueTrainerCommand:3 button:_armorButton message:@"Броня: команда в очереди"];
}

- (void)queueClearWanted {
  [self queueTrainerCommand:4 button:_clearWantedButton message:@"Сброс розыска: команда в очереди"];
}

- (void)queueWeaponPack {
  [self queueTrainerCommand:5 button:_weaponPackButton message:@"Набор оружия: команда в очереди"];
}

- (void)queueRepairVehicle {
  [self queueTrainerCommand:6 button:_repairVehicleButton message:@"Ремонт машины: команда в очереди"];
}

- (void)showVehicleCatalog {
  // The vehicle catalogue is browsed in the persistent right-hand card.
  if (!_hasVehicleSelection) {
    _selectedVehicleIndex = 17;
    _hasVehicleSelection = YES;
  }
  [self updateVehicleCard];
  _trainerStatusLabel.text = @"КАТАЛОГ ТРАНСПОРТА · ВЫБЕРИТЕ МОДЕЛЬ СПРАВА";
  _trainerStatusLabel.textColor = [UIColor colorWithRed:1 green:.59 blue:.055 alpha:1];
}

- (void)updateVehicleCard {
  const NSUInteger count = recomp::gen::trainer::kVehicleModelCount;
  if (count == 0) return;
  _selectedVehicleIndex %= count;
  const auto& vehicle = recomp::gen::trainer::kVehicleModels[_selectedVehicleIndex];
  NSString* name = [NSString stringWithUTF8String:vehicle.label] ?: @"Vehicle";
  _hasVehicleSelection = YES;
  _spawnSelectedVehicleButton.enabled = YES;
  _spawnSelectedVehicleButton.alpha = 1.0;
  _vehicleIndexLabel.text = [NSString stringWithFormat:@"%lu / %lu",
      (unsigned long)(_selectedVehicleIndex + 1), (unsigned long)count];
  _trainerDetailTitle.text = name;
  _trainerDetailHint.text = [NSString stringWithFormat:@"MODEL ID  %08X", vehicle.model_hash];
  NSString* vehicleImageName = [NSString stringWithFormat:@"%08X", vehicle.model_hash];
  NSString* vehicleImagePath = [[NSBundle mainBundle] pathForResource:vehicleImageName
                                                               ofType:@"png"
                                                          inDirectory:@"VehicleImages"];
  NSString* pack=nil;
  UIImage* vehiclePreview=VehicleCardImage(vehicleImageName,vehicleImagePath,&pack);
  _trainerDetailText.text=pack.length ? [@"МОД · " stringByAppendingString:pack] : @"LIBERTY CITY   /   ЗАВОДСКАЯ МОДЕЛЬ";
  _trainerDetailText.adjustsFontSizeToFitWidth=YES;
  _trainerDetailIcon.image = vehiclePreview ?: [UIImage systemImageNamed:@"car.side.fill"];
  _trainerDetailIcon.contentMode = UIViewContentModeScaleAspectFit;
  _vehiclePrevButton.hidden = NO;
  _vehicleNextButton.hidden = NO;
  _vehicleIndexLabel.hidden = NO;
  _vehicleSpawnCardButton.hidden = NO;
  _trainerDetailIcon.backgroundColor = vehiclePreview ? UIColor.clearColor : [UIColor colorWithWhite:1 alpha:0.055];
  _trainerDetailIcon.layer.cornerRadius = 12;
  _trainerDetailIcon.layer.borderWidth = 1;
  _trainerDetailIcon.layer.borderColor = [UIColor colorWithRed:1 green:.31 blue:.055 alpha:0.32].CGColor;
}

- (void)previousVehicleCard {
  const NSUInteger count = recomp::gen::trainer::kVehicleModelCount;
  _selectedVehicleIndex = (_selectedVehicleIndex + count - 1) % count;
  [self updateVehicleCard];
}

- (void)nextVehicleCard {
  const NSUInteger count = recomp::gen::trainer::kVehicleModelCount;
  _selectedVehicleIndex = (_selectedVehicleIndex + 1) % count;
  [self updateVehicleCard];
}

- (void)queueSpawnSelectedVehicle {
  if (!_hasVehicleSelection) return;
  const int command = 1000 + (int)_selectedVehicleIndex;
  [self queueTrainerCommand:command button:_spawnSelectedVehicleButton
                    message:@"Создание выбранного транспорта: команда в очереди"];
}

- (void)queueNextWeather {
  [self queueTrainerCommand:8 button:_nextWeatherButton message:@"Смена погоды: команда в очереди"];
}

- (void)queueCycleTime {
  [self queueTrainerCommand:9 button:_cycleTimeButton message:@"Смена времени: команда в очереди"];
}

- (void)queueCycleWeapon {
  [self queueTrainerCommand:10 button:_cycleWeaponButton message:@"Смена оружия: команда в очереди"];
}

- (void)queueRefillAmmo {
  [self queueTrainerCommand:11 button:_refillAmmoButton message:@"Пополнение патронов: команда в очереди"];
}

- (void)queueSetMoney {
  [self queueTrainerCommand:12 button:_setMoneyButton message:@"Выдача денег: команда в очереди"];
}

- (void)queueTeleportMarker {
  [self queueTrainerCommand:13 button:_teleportMarkerButton message:@"Телепорт: команда в очереди"];
}

- (void)showNikoAppearanceMenu {
  UIAlertController* menu = [UIAlertController alertControllerWithTitle:@"Niko · одежда"
      message:@"Переключает на следующий доступный вариант в модели Нико. Список определяется самой игрой."
      preferredStyle:UIAlertControllerStyleActionSheet];
  NSArray<NSArray*>* entries = @[
    @[@"Верхняя одежда", @50],
    @[@"Брюки", @51],
    @[@"Обувь", @52],
    @[@"Куртка", @53],
    @[@"Причёска", @54],
    @[@"Головной убор · следующий", @55],
    @[@"Очки · следующие", @56],
    @[@"Снять головной убор", @57],
    @[@"Снять очки", @58],
    @[@"Сохранить текущий образ", @59],
    @[@"Восстановить сохранённый образ", @60]
  ];
  for (NSArray* entry in entries) {
    NSString* title = entry[0];
    NSInteger command = [entry[1] integerValue];
    [menu addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction* action) {
      const BOOL accepted = GtaivTrainerQueueCommand((int)command);
      self->_trainerStatusLabel.text = accepted ? [NSString stringWithFormat:@"%@: команда отправлена", title] : @"Очередь заполнена";
      self->_trainerStatusLabel.textColor = accepted ? UIColor.systemGreenColor : UIColor.systemRedColor;
    }]];
  }
  [menu addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:nil]];
  UIResponder* responder = self;
  UIViewController* presenter = nil;
  while ((responder = [responder nextResponder])) {
    if ([responder isKindOfClass:[UIViewController class]]) { presenter = (UIViewController*)responder; break; }
  }
  if (!presenter) return;
  UIPopoverPresentationController* popover = menu.popoverPresentationController;
  if (popover) {
    popover.sourceView = self;
    popover.sourceRect = [self convertRect:_advancedTrainerButton.bounds fromView:_advancedTrainerButton];
    popover.permittedArrowDirections = UIPopoverArrowDirectionAny;
  }
  [presenter presentViewController:menu animated:YES completion:nil];
}

- (void)showAdvancedTrainerMenu {
  UIAlertController* menu = [UIAlertController alertControllerWithTitle:@"More trainer functions"
      message:@"Новые игровые функции трейнера" preferredStyle:UIAlertControllerStyleActionSheet];
  NSArray<NSArray*>* entries = @[
    @[@"Бесконечная выносливость", @20],
    @[@"Полиция игнорирует игрока", @21],
    @[@"Невидимость", @22],
    @[@"Защита игрока от урона", @23],
    @[@"Vehicle damage proofs", @24],
    @[@"Быстрый бег", @25],
    @[@"Низкая гравитация", @26],
    @[@"Stop new traffic / pedestrian spawns", @27],
    @[@"Замедление / ускорение времени", @28],
    @[@"Save current position", @29],
    @[@"Restore saved position", @30],
    @[@"Kill nearest ambient pedestrian", @31],
    @[@"Freeze / unfreeze nearest ambient pedestrian", @32],
    @[@"Repair and restore vehicle", @33],
    @[@"Быстрая перезарядка", @34],
    @[@"Суперпрыжок", @35],
    @[@"Изменить уровень розыска", @36],
    @[@"Бесконечные патроны", @37],
    @[@"Без перезарядки", @38],
    @[@"Max ammo for trainer weapon set", @39],
    @[@"Сесть в ближайший автомобиль", @40],
    @[@"Ускорение автомобиля", @41],
    @[@"Hide / show HUD and radar", @42],
    @[@"Взорвать ближайший автомобиль", @43],
    @[@"Attack nearby hostile NPCs", @44],
    @[@"Chaos traffic mode", @45],
    @[@"Niko appearance · clothes", @46]
  ];
  for (NSArray* entry in entries) {
    NSString* title = entry[0];
    NSInteger command = [entry[1] integerValue];
    [menu addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction* action) {
      if (command == 46) {
        [self showNikoAppearanceMenu];
        return;
      }
      const BOOL accepted = GtaivTrainerQueueCommand((int)command);
      self->_trainerStatusLabel.text = accepted ? [NSString stringWithFormat:@"%@: queued", title] : @"Очередь заполнена";
      self->_trainerStatusLabel.textColor = accepted ? UIColor.systemGreenColor : UIColor.systemRedColor;
    }]];
  }
  [menu addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
  UIResponder* responder = self;
  UIViewController* presenter = nil;
  while ((responder = [responder nextResponder])) {
    if ([responder isKindOfClass:[UIViewController class]]) { presenter = (UIViewController*)responder; break; }
  }
  if (!presenter) return;
  UIPopoverPresentationController* popover = menu.popoverPresentationController;
  if (popover) {
    popover.sourceView = self;
    popover.sourceRect = [self convertRect:_advancedTrainerButton.bounds fromView:_advancedTrainerButton];
    popover.permittedArrowDirections = UIPopoverArrowDirectionAny;
  }
  [presenter presentViewController:menu animated:YES completion:nil];
}

- (void)toggleEditing {
  _editing = !_editing;
  _trainerButton.hidden = _editing;
  _trainerButtonGlow.hidden = _editing;
  if (_editing) _trainerPanel.hidden = YES;
  else [self revealTrainerButton];
  [self updateMetalGlassGeometry];
  [self releaseAll];
  _tracks.clear();
  _ring.hidden = _knob.hidden = YES;
  _lookRing.hidden = _lookKnob.hidden = YES;
  _lookX = _lookY = 0;
  _sensDown.hidden = _sensUp.hidden = _sensLabel.hidden = !_editing;
  _smaller.hidden = _larger.hidden = !_editing;
  for (UIButton* b in @[_addButton,_deleteButton,_opacityDown,_opacityUp,_resetLayout]) b.hidden = !_editing;
  _editToggle.accessibilityLabel = _editing ? @"Finish editing controls" : @"Edit controls";
  _editToggle.tintColor = _editing ? UIColor.systemYellowColor : [UIColor colorWithWhite:1 alpha:0.9];
  for (NSUInteger i=0; i<_buttons.count; ++i) {
    UIView* v = _buttons[i];
    v.layer.borderColor = (_editing ? UIColor.systemYellowColor : UIColor.whiteColor).CGColor;
  }
}

- (NSString*)layoutDataKey { return [NSString stringWithFormat:@"GtaivTouchLayoutData.%d",_layout]; }
- (void)saveCurrentLayout {
  if (_layout < 0 || _layout > 2 || self.bounds.size.width <= 0 || self.bounds.size.height <= 0) return;
  NSMutableArray* saved = [NSMutableArray arrayWithCapacity:_buttons.count];
  for (NSUInteger i=0; i<_buttons.count && i<_defs.size(); ++i) {
    UIView* v = _buttons[i];
    const Def& d = _defs[i];
    [saved addObject:@{
      @"label": [NSString stringWithUTF8String:(d.label.empty() ? "Control" : d.label.c_str())],
      @"press": @(d.press),
      @"main": @(d.main),
      @"kind": @((int)d.kind),
      @"x": @(v.center.x / self.bounds.size.width),
      @"y": @(v.center.y / self.bounds.size.height),
      @"r": @(v.bounds.size.width / self.bounds.size.width),
      @"alpha": @(v.alpha)
    }];
  }
  [[NSUserDefaults standardUserDefaults] setObject:saved forKey:[self layoutDataKey]];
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
  const CGFloat delta = sender == _larger ? 8 : -8;
  if (_selectedButton == -2) {
    _stickRadius = std::clamp(_stickRadius + delta, 24.0, 140.0);
    [[NSUserDefaults standardUserDefaults] setDouble:_stickRadius forKey:@"GtaivTouchStickRadius"];
    _ring.bounds = CGRectMake(0, 0, _stickRadius * 2, _stickRadius * 2);
    _ring.layer.cornerRadius = _stickRadius;
    const CGFloat knobSide = _stickRadius * 0.7;
    _knob.bounds = CGRectMake(0, 0, knobSide, knobSide);
    _knob.layer.cornerRadius = knobSide / 2;
    return;
  }
  if (_selectedButton < 0 || _selectedButton >= (NSInteger)_buttons.count) return;
  UIView* v = _buttons[_selectedButton];
  const CGFloat side = std::clamp(v.bounds.size.width + delta, 34.0, 220.0);
  v.bounds = CGRectMake(0, 0, side, side);
  v.layer.cornerRadius = side / 2;
  if (_defs[_selectedButton].kind == kRightStickControl) [self layoutRightStickView:v];
  else for (UIView* sub in v.subviews) sub.frame = v.bounds;
  [self saveButton:_selectedButton];
}

- (void)addControl {
  if (!_editing || _layout < 0) return;
  const auto& catalog = ControlCatalog();
  NSMutableArray<NSString*>* titles=[NSMutableArray arrayWithCapacity:catalog.size()];
  for(const Def& item:catalog)
    [titles addObject:[NSString stringWithUTF8String:item.label.c_str()] ?: @"Control"];
  GtaivPadControlPicker* picker=[[GtaivPadControlPicker alloc]initWithTitles:titles];
  picker.selectionHandler=^(NSInteger index){ [self addControlFromCatalog:index]; };
  UINavigationController* navigation=[[UINavigationController alloc]initWithRootViewController:picker];
  navigation.modalPresentationStyle=UIModalPresentationPageSheet;
  UIViewController* presenter=self.window.rootViewController;
  while(presenter.presentedViewController)presenter=presenter.presentedViewController;
  if(presenter)[presenter presentViewController:navigation animated:YES completion:nil];
}

- (UIView*)viewForDef:(const Def&)d diameter:(CGFloat)diameter {
  UIView* v = [self circle:d.main];
  v.bounds = CGRectMake(0, 0, diameter, diameter);
  v.layer.cornerRadius = diameter / 2;
  if (d.kind == kRightStickControl) {
    v.backgroundColor = [UIColor colorWithWhite:0 alpha:0.32];
    UIView* knob = [self circle:NO];
    knob.tag = kRightStickKnobTag;
    knob.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.95];
    knob.alpha = 0.95;
    [v addSubview:knob];
    [self layoutRightStickView:v];
  } else {
    UILabel* label = [[UILabel alloc] initWithFrame:v.bounds];
    label.text = [NSString stringWithUTF8String:(d.label.empty() ? "Control" : d.label.c_str())];
    label.numberOfLines = 2;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont boldSystemFontOfSize:14];
    label.adjustsFontSizeToFitWidth = YES;
    [v addSubview:label];
  }
  return v;
}

- (void)layoutRightStickView:(UIView*)v {
  UIView* knob = [v viewWithTag:kRightStickKnobTag];
  if (!knob) return;
  const CGFloat side = v.bounds.size.width;
  const CGFloat knobSide = side * 0.42;
  knob.bounds = CGRectMake(0, 0, knobSide, knobSide);
  knob.center = CGPointMake(side * 0.5, side * 0.5);
  knob.layer.cornerRadius = knobSide * 0.5;
}

- (void)updateRightStick:(NSInteger)index at:(CGPoint)point {
  if (index < 0 || index >= (NSInteger)_buttons.count || !g_pad) return;
  UIView* v = _buttons[index];
  const CGFloat radius = std::max<CGFloat>(1, v.bounds.size.width * 0.31);
  CGFloat dx = point.x - v.center.x;
  CGFloat dy = point.y - v.center.y;
  const CGFloat length = std::hypot(dx, dy);
  if (length > radius) { dx *= radius / length; dy *= radius / length; }
  UIView* knob = [v viewWithTag:kRightStickKnobTag];
  if (knob) knob.center = CGPointMake(v.bounds.size.width * 0.5 + dx, v.bounds.size.height * 0.5 + dy);
  SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_RIGHTX, Axis((dx / radius) * _lookSensitivity));
  SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_RIGHTY, Axis((dy / radius) * _lookSensitivity));
}

- (void)addControlFromCatalog:(NSInteger)index {
  if (!_editing || _layout < 0) return;
  const auto& catalog = ControlCatalog();
  if (index < 0 || index >= (NSInteger)catalog.size()) return;
  const Def d = catalog[(NSUInteger)index];
  _defs.push_back(d);
  const CGFloat diameter = d.kind == kRightStickControl ? 112 : 58;
  UIView* v = [self viewForDef:d diameter:diameter];
  v.center = CGPointMake(self.bounds.size.width * 0.5, self.bounds.size.height * 0.5);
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

- (void)resetCurrentLayout {
  if (!_editing || _layout < 0) return;
  NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
  [defaults removeObjectForKey:[self layoutDataKey]];
  for (NSUInteger i=0; i<kLayouts[_layout].size(); ++i)
    [defaults removeObjectForKey:[self preferenceKey:i]];
  _stickRadius = kDefaultStickRadius;
  _leftStickX = 0.25;
  _leftStickY = 0.70;
  [defaults setDouble:_stickRadius forKey:@"GtaivTouchStickRadius"];
  [defaults setDouble:_leftStickX forKey:@"GtaivTouchLeftStickX"];
  [defaults setDouble:_leftStickY forKey:@"GtaivTouchLeftStickY"];
  [self showLayout:_layout];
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

- (void)releaseAll {
  _lookX = _lookY = 0;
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
  _lookX = _lookY = 0;
  _ring.hidden = _knob.hidden = YES;
  _lookRing.hidden = _lookKnob.hidden = YES;
  for (UIView* v in _buttons) [v removeFromSuperview];
  [_buttons removeAllObjects];
  _layout = layout;
  _selectedButton = -1;
  _laidOutFor = self.bounds.size;
  _defs = kLayouts[layout];
  NSArray* savedLayout = [[NSUserDefaults standardUserDefaults] arrayForKey:[self layoutDataKey]];
  if (savedLayout) {
    std::vector<Def> restored;
    restored.reserve(savedLayout.count);
    NSUInteger savedIndex = 0;
    for (id object in savedLayout) {
      const NSUInteger currentIndex = savedIndex++;
      if (![object isKindOfClass:NSDictionary.class]) continue;
      NSDictionary* item = (NSDictionary*)object;
      const int pressValue = [item[@"press"] intValue];
      const int kindValue = [item[@"kind"] respondsToSelector:@selector(intValue)] ? [item[@"kind"] intValue] : 0;
      const ControlKind kind = kindValue == (int)kRightStickControl ? kRightStickControl : kButtonControl;
      NSString* label = item[@"label"];
      const BOOL badLabel = ![label isKindOfClass:NSString.class] || label.length == 0 ||
          [label caseInsensitiveCompare:@"main"] == NSOrderedSame;
      if (badLabel) {
        // Repair older/corrupt saves that stored the generic "main" label
        // for every element instead of each control's own name.
        if (kind == kRightStickControl) {
          label = @"Right Stick";
        } else if (currentIndex < kLayouts[layout].size() &&
                   kLayouts[layout][currentIndex].press == pressValue) {
          label = [NSString stringWithUTF8String:kLayouts[layout][currentIndex].label.c_str()];
        } else if (pressValue == A) label = @"A";
        else if (pressValue == B) label = @"B";
        else if (pressValue == X) label = @"X";
        else if (pressValue == Y) label = @"Y";
        else if (pressValue == LB) label = @"L1";
        else if (pressValue == kLeftTrigger) label = @"LT";
        else if (pressValue == LS) label = @"L3";
        else if (pressValue == RB) label = @"R1";
        else if (pressValue == kRightTrigger) label = @"RT";
        else if (pressValue == RS) label = @"R3";
        else if (pressValue == UP) label = @"D-Up";
        else if (pressValue == DOWN) label = @"D-Down";
        else if (pressValue == LEFT) label = @"D-Left";
        else if (pressValue == RIGHT) label = @"D-Right";
        else if (pressValue == START) label = @"START";
        else if (pressValue == BACK) label = @"SELECT";
        else label = [NSString stringWithFormat:@"Control %lu", (unsigned long)(currentIndex + 1)];
      }
      const char* labelUtf8 = [label UTF8String];
      restored.push_back({std::string(labelUtf8 ? labelUtf8 : "Control"), 0, 0, 0,
                          pressValue, [item[@"main"] boolValue], kind});
    }
    _defs = std::move(restored);
  }
  for (NSUInteger i=0; i<_defs.size(); ++i) {
    const Def& d = _defs[i];
    const CGFloat radius = d.kind == kRightStickControl ? 56 : [self radius:d];
    const CGPoint center = CGPointMake(d.x == 0 && d.y == 0 ? self.bounds.size.width * 0.5 : [self place:d].x,
                                       d.x == 0 && d.y == 0 ? self.bounds.size.height * 0.5 : [self place:d].y);
    UIView* v = [self viewForDef:d diameter:radius * 2];
    v.center = center;
    NSDictionary* saved = savedLayout.count > i ? savedLayout[i] : nil;
    if (!saved) saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:[self preferenceKey:i]];
    if ([saved isKindOfClass:NSDictionary.class]) {
      const CGFloat sx = [saved[@"x"] doubleValue] * self.bounds.size.width;
      const CGFloat sy = [saved[@"y"] doubleValue] * self.bounds.size.height;
      const CGFloat sr = [saved[@"r"] doubleValue] * self.bounds.size.width;
      if (sr >= 28 && sr <= 260 && sx >= 0 && sy >= 0) {
        v.bounds = CGRectMake(0, 0, sr, sr);
        v.center = CGPointMake(sx, sy);
      }
      if ([saved[@"alpha"] respondsToSelector:@selector(doubleValue)])
        v.alpha = std::clamp<CGFloat>([saved[@"alpha"] doubleValue], 0.08, 1.0);
    }
    v.layer.cornerRadius = v.bounds.size.width * 0.5;
    if (d.kind == kRightStickControl) [self layoutRightStickView:v];
    else for (UIView* sub in v.subviews) sub.frame = v.bounds;
    [self insertSubview:v belowSubview:_ring];
    [_buttons addObject:v];
  }
  _ring.center = CGPointMake(self.bounds.size.width * _leftStickX, self.bounds.size.height * _leftStickY);
}

- (void)set:(int)press down:(bool)down {
  if (!g_pad) return;
  if (press == kLeftTrigger) SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_LEFT_TRIGGER, down ? 32767 : 0);
  else if (press == kRightTrigger) SDL_SetJoystickVirtualAxis(g_pad, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER, down ? 32767 : 0);
  else SDL_SetJoystickVirtualButton(g_pad, press, down);
}

- (void)press:(int)button down:(bool)down {
  if (button < 0 || button >= (NSInteger)_defs.size() || _defs[button].kind != kButtonControl) return;
  const int pressValue = _defs[button].press;
  bool held = down;
  for (const auto& entry : _tracks) {
    const Track& track = entry.second;
    if (track.button >= 0 && track.button != button &&
        track.button < (int)_defs.size() && _defs[track.button].kind == kButtonControl &&
        _defs[track.button].press == pressValue) held = true;
  }
  [self set:pressValue down:held];
  if (down) {
    _buttons[button].alpha = 0.75;
  } else {
    CGFloat baseAlpha = 0.4;
    NSArray* saved = [[NSUserDefaults standardUserDefaults] arrayForKey:[self layoutDataKey]];
    if (button < (NSInteger)saved.count && [saved[button] isKindOfClass:NSDictionary.class] && saved[button][@"alpha"])
      baseAlpha = [saved[button][@"alpha"] doubleValue];
    else if (button < (NSInteger)_buttons.count)
      baseAlpha = _defs[button].main ? 0.4 : 0.4;
    _buttons[button].alpha = std::clamp<CGFloat>(baseAlpha, 0.08, 1.0);
  }
}

- (void)setPCTrainerEditing:(BOOL)editing {
  if(_pcTrainerEditing==editing)return;
  if(editing && !_wardrobe.hidden) [self closeWardrobe];
  _pcTrainerEditing=editing;
  if(editing){
    _trainerButton.alpha=_trainerButtonBaseAlpha;
    _trainerPanelWasHidden=_trainerPanel.hidden;_trainerPanel.hidden=NO;
    _trainerButton.hidden=NO;_trainerButtonGlow.hidden=NO;
    _trainerButton.userInteractionEnabled=NO;_trainerPanel.userInteractionEnabled=NO;
  }else{
    _trainerPanel.hidden=_trainerPanelWasHidden;
    _trainerButton.userInteractionEnabled=YES;_trainerPanel.userInteractionEnabled=YES;
    _trainerButton.alpha=_trainerButtonBaseAlpha;[self revealTrainerButton];
  }
  [self updateMetalGlassGeometry];
}
- (int)selectPCTrainerElementAt:(CGPoint)p center:(CGPoint*)center {
  if(!_pcTrainerEditing)return -1;
  if(!_trainerButton.hidden&&CGRectContainsPoint(_trainerButton.frame,p)){if(center)*center=_trainerButton.center;return -3;}
  if(!_trainerPanel.hidden&&CGRectContainsPoint(_trainerPanel.frame,p)){if(center)*center=_trainerPanel.center;return -4;}
  return -1;
}
- (void)movePCTrainerElement:(int)selection center:(CGPoint)c {
  if(!_pcTrainerEditing)return;
  if(selection==-3){
    CGFloat h=_trainerButton.bounds.size.width*.5;
    _trainerButton.center=CGPointMake(std::clamp<CGFloat>(c.x,h,self.bounds.size.width-h),std::clamp<CGFloat>(c.y,h,self.bounds.size.height-h));
    _trainerButtonGlow.center=_trainerButton.center;
  }else if(selection==-4){
    CGFloat hw=_trainerPanel.bounds.size.width*.5,hh=_trainerPanel.bounds.size.height*.5;
    _trainerPanel.center=CGPointMake(std::clamp<CGFloat>(c.x,hw,self.bounds.size.width-hw),std::clamp<CGFloat>(c.y,hh,self.bounds.size.height-hh));
    [self updateMetalGlassGeometry];
  }
}
- (void)savePCTrainerElement:(int)selection {
  NSUserDefaults*d=NSUserDefaults.standardUserDefaults;
  if(selection==-3){
    [d setDouble:_trainerButton.center.x/std::max<CGFloat>(1,self.bounds.size.width) forKey:@"GtaivTrainerButtonX"];
    [d setDouble:_trainerButton.center.y/std::max<CGFloat>(1,self.bounds.size.height) forKey:@"GtaivTrainerButtonY"];
  }else if(selection==-4){
    [d setDouble:_trainerPanel.center.x/std::max<CGFloat>(1,self.bounds.size.width) forKey:@"GtaivTrainerPanelX"];
    [d setDouble:_trainerPanel.center.y/std::max<CGFloat>(1,self.bounds.size.height) forKey:@"GtaivTrainerPanelY"];
  }
}
- (BOOL)resizePCTrainerElement:(int)selection increase:(BOOL)increase {
  if(!_pcTrainerEditing)return NO;
  NSUserDefaults*d=NSUserDefaults.standardUserDefaults;
  if(selection==-3){
    _trainerButtonSide=std::clamp<CGFloat>(_trainerButtonSide+(increase?8:-8),36,100);
    [d setDouble:_trainerButtonSide forKey:@"GtaivTrainerButtonSize"];
    [self setNeedsLayout];[self layoutIfNeeded];return YES;
  }
  if(selection==-4){
    _trainerPanelScale=std::clamp<CGFloat>(_trainerPanelScale+(increase?.05:-.05),.62,1.25);
    [d setDouble:_trainerPanelScale forKey:@"GtaivTrainerPanelScale"];
    [self setNeedsLayout];[self layoutIfNeeded];[self updateMetalGlassGeometry];return YES;
  }
  return NO;
}
- (BOOL)changePCTrainerElementOpacity:(int)selection increase:(BOOL)increase {
  if(!_pcTrainerEditing)return NO;
  CGFloat delta=increase?.08:-.08;NSUserDefaults*d=NSUserDefaults.standardUserDefaults;
  if(selection==-3){
    _trainerButtonBaseAlpha=std::clamp<CGFloat>(_trainerButtonBaseAlpha+delta,.08,1);
    [d setDouble:_trainerButtonBaseAlpha forKey:@"GtaivTrainerButtonOpacity"];
    _trainerButton.alpha=_trainerButtonBaseAlpha;[self updateMetalGlassGeometry];return YES;
  }
  if(selection==-4){
    _trainerPanelBaseAlpha=std::clamp<CGFloat>(_trainerPanelBaseAlpha+delta,.08,1);
    [d setDouble:_trainerPanelBaseAlpha forKey:@"GtaivTrainerPanelOpacity"];
    _trainerPanel.alpha=_trainerPanelBaseAlpha;[self updateMetalGlassGeometry];return YES;
  }
  return NO;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent*)event {
  if(g_trainer_only&&_pcTrainerEditing)return NO;
  if (!g_trainer_only) return [super pointInside:point withEvent:event];
  if(_wardrobe && !_wardrobe.hidden && CGRectContainsPoint(_wardrobe.frame,point)) return YES;
  if (_trainerButton && !_trainerButton.hidden &&
      CGRectContainsPoint(CGRectInset(_trainerButton.frame, -8, -9), point)) return YES;
  return _trainerPanel && !_trainerPanel.hidden && CGRectContainsPoint(_trainerPanel.frame, point);
}

- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_layout < 0) return;
  for (UITouch* touch in touches) {
    const CGPoint p = [touch locationInView:self];
    Track t;
    t.start = t.at = t.last = p;
    if (_editing) {
      CGFloat best = CGFLOAT_MAX;
      for (NSUInteger i=0; i<_buttons.count; ++i) {
        UIView* v = _buttons[i];
        const CGFloat distance = std::hypot(p.x-v.center.x, p.y-v.center.y);
        if (distance <= v.bounds.size.width * 0.65 && distance < best) {
          best = distance;
          t.button = (int)i;
        }
      }
      if (t.button >= 0) {
        _selectedButton = t.button;
        t.buttonOffset = CGPointMake(_buttons[t.button].center.x-p.x, _buttons[t.button].center.y-p.y);
      } else if (p.x < self.bounds.size.width * 0.5) {
        t.leftStickHandle = true;
        t.button = -2;
        _selectedButton = -2;
        const CGPoint center = CGPointMake(self.bounds.size.width*_leftStickX, self.bounds.size.height*_leftStickY);
        t.buttonOffset = CGPointMake(center.x-p.x, center.y-p.y);
        _ring.bounds = CGRectMake(0,0,_stickRadius*2,_stickRadius*2);
        _ring.center = center;
        _ring.layer.cornerRadius = _stickRadius;
        _ring.hidden = NO;
      }
      _tracks[(__bridge void*)touch] = t;
      continue;
    }

    CGFloat bestDistance = CGFLOAT_MAX;
    for (NSUInteger i=0; i<_buttons.count; ++i) {
      UIView* v = _buttons[i];
      const CGFloat distance = std::hypot(p.x-v.center.x, p.y-v.center.y);
      if (distance <= v.bounds.size.width * 0.55 && distance < bestDistance) {
        bestDistance = distance;
        t.button = (int)i;
      }
    }
    if (t.button >= 0 && _defs[t.button].kind == kRightStickControl) {
      t.rightStick = true;
      for (const auto& entry : _tracks)
        if (entry.second.rightStick && !entry.second.ignored) { t.ignored = true; break; }
    } else if (t.button < 0) {
      t.left = p.x < self.bounds.size.width * 0.5;
      t.right = !t.left;
      if (t.left) {
        for (const auto& entry : _tracks)
          if (entry.second.left && !entry.second.ignored) { t.ignored = true; break; }
      }
      if (t.left && !t.ignored) {
        t.start = CGPointMake(self.bounds.size.width*_leftStickX, self.bounds.size.height*_leftStickY);
        _ring.bounds = CGRectMake(0,0,_stickRadius*2,_stickRadius*2);
        _ring.center = t.start;
        _ring.layer.cornerRadius = _stickRadius;
        const CGFloat knobSide = _stickRadius*0.7;
        _knob.bounds = CGRectMake(0,0,knobSide,knobSide);
        _knob.layer.cornerRadius = knobSide*0.5;
        _knob.center = t.start;
        _ring.hidden = _knob.hidden = NO;
        CGFloat dx = p.x-t.start.x, dy = p.y-t.start.y;
        const CGFloat len = std::hypot(dx,dy);
        if (len > _stickRadius) { dx *= _stickRadius/len; dy *= _stickRadius/len; }
        _knob.center = CGPointMake(t.start.x+dx,t.start.y+dy);
        if (g_pad) {
          SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_LEFTX,Axis(dx/_stickRadius));
          SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_LEFTY,Axis(dy/_stickRadius));
        }
      }
      // A raw camera swipe is deliberately invisible. No touch ring is created.
    }
    _tracks[(__bridge void*)touch] = t;
    if (t.button >= 0 && !t.rightStick) [self press:t.button down:true];
    else if (t.rightStick && !t.ignored) [self updateRightStick:t.button at:p];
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
        const CGFloat half = v.bounds.size.width * 0.5;
        v.center = CGPointMake(
          std::clamp(t.at.x+t.buttonOffset.x, half, std::max(half,self.bounds.size.width-half)),
          std::clamp(t.at.y+t.buttonOffset.y, half, std::max(half,self.bounds.size.height-half)));
        if (_defs[t.button].kind == kRightStickControl) [self layoutRightStickView:v];
      } else if (t.leftStickHandle) {
        const CGFloat x = std::clamp(t.at.x+t.buttonOffset.x, _stickRadius, std::max(_stickRadius,self.bounds.size.width*0.49));
        const CGFloat y = std::clamp(t.at.y+t.buttonOffset.y, _stickRadius, std::max(_stickRadius,self.bounds.size.height-_stickRadius));
        _leftStickX = x / self.bounds.size.width;
        _leftStickY = y / self.bounds.size.height;
        _ring.center = CGPointMake(x,y);
      }
      continue;
    }
    if (t.rightStick && !t.ignored) {
      [self updateRightStick:t.button at:t.at];
    } else if (t.left && !t.ignored && g_pad) {
      CGFloat dx = t.at.x-t.start.x, dy = t.at.y-t.start.y;
      const CGFloat len = std::hypot(dx,dy);
      if (len > _stickRadius) { dx *= _stickRadius/len; dy *= _stickRadius/len; }
      _knob.center = CGPointMake(t.start.x+dx,t.start.y+dy);
      SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_LEFTX,Axis(dx/_stickRadius));
      SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_LEFTY,Axis(dy/_stickRadius));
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
      if (t.button >= 0) [self saveButton:t.button];
      else if (t.leftStickHandle) {
        NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
        [defaults setDouble:_leftStickX forKey:@"GtaivTouchLeftStickX"];
        [defaults setDouble:_leftStickY forKey:@"GtaivTouchLeftStickY"];
      }
      continue;
    }
    if (t.button >= 0 && !t.rightStick) {
      [self press:t.button down:false];
    } else if (t.rightStick && !t.ignored) {
      if (t.button >= 0 && t.button < (NSInteger)_buttons.count) [self layoutRightStickView:_buttons[t.button]];
      if (g_pad) {
        SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_RIGHTX,0);
        SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_RIGHTY,0);
      }
    } else if (t.left && !t.ignored) {
      _ring.hidden = _knob.hidden = YES;
      if (g_pad) {
        SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_LEFTX,0);
        SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_LEFTY,0);
      }
    }
  }
}

- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self end:touches]; }
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event { [self end:touches]; }

// Each frame: the right layout for the moment, and the camera from how fast the
// finger went since the last one, eased so that a stopped finger stops it. Both
// by the time since the last tick, so the camera feels the same at any frame rate.
- (void)updateAvailableVehicleExtras {
  if (!_trainerCategoryPages) return;
  const NSInteger mask = GtaivTrainerCurrentVehicleExtraMask();
  const NSInteger activeMask = GtaivTrainerCurrentVehicleExtraActiveMask();
  const NSInteger engineLevel = GtaivTrainerCurrentVehicleEngineLevel();
  const NSInteger brakeLevel = GtaivTrainerCurrentVehicleBrakeLevel();
  const NSInteger suspensionLevel = GtaivTrainerCurrentVehicleSuspensionLevel();
  const NSInteger tractionLevel = GtaivTrainerCurrentVehicleTractionLevel();
  const uint32_t modelHash = GtaivTrainerCurrentVehicleModelHash();
  if (mask == _lastVehicleExtraMask &&
      activeMask == _lastVehicleExtraActiveMask &&
      engineLevel == _lastVehicleEngineLevel &&
      brakeLevel == _lastVehicleBrakeLevel &&
      suspensionLevel == _lastVehicleSuspensionLevel &&
      tractionLevel == _lastVehicleTractionLevel &&
      modelHash == _lastVehicleExtraModelHash) return;
  _lastVehicleExtraMask = mask;
  _lastVehicleExtraActiveMask = activeMask;
  _lastVehicleEngineLevel = engineLevel;
  _lastVehicleBrakeLevel = brakeLevel;
  _lastVehicleSuspensionLevel = suspensionLevel;
  _lastVehicleTractionLevel = tractionLevel;
  _lastVehicleExtraModelHash = modelHash;
  UIScrollView* page = _trainerCategoryPages[@"ТЮНИНГ"];
  if (!page) return;
  BOOL changed = NO;

  const NSArray<NSString*>* tuningTitles = @[
    [NSString stringWithFormat:@"Двигатель · уровень %ld/3", (long)engineLevel],
    [NSString stringWithFormat:@"Тормоза · уровень %ld/3", (long)brakeLevel],
    [NSString stringWithFormat:@"Подвеска · уровень %ld/3", (long)suspensionLevel],
    [NSString stringWithFormat:@"Тяга шин · уровень %ld/3", (long)tractionLevel]
  ];
  for (UIView* item in page.subviews) {
    if (![item isKindOfClass:[UIButton class]]) continue;
    UIButton* button = (UIButton*)item;
    if (button.tag < 93 || button.tag > 96) continue;
    NSString* title = tuningTitles[(NSUInteger)(button.tag - 93)];
    if (![button.currentTitle isEqualToString:title]) {
      [button setTitle:title forState:UIControlStateNormal];
      changed = YES;
    }
    button.enabled = modelHash != 0;
    button.alpha = modelHash ? 1.0 : 0.48;
  }

  NSUInteger availableParts = 0;
  for (unsigned extra = 1; extra <= 9; ++extra)
    if (modelHash && (mask & (1 << (extra - 1)))) ++availableParts;

  if (_trainerTuningPartsHeading && _trainerTuningPartsStatus) {
    if (!modelHash) {
      _trainerTuningPartsHeading.hidden = YES;
      _trainerTuningPartsStatus.hidden = NO;
      _trainerTuningPartsStatus.text =
          @"Сядьте в автомобиль — покажу реальные детали, встроенные в эту модель.";
    } else if (!availableParts) {
      _trainerTuningPartsHeading.hidden = NO;
      _trainerTuningPartsHeading.text = @"ДЕТАЛИ КУЗОВА И ОБВЕСЫ";
      _trainerTuningPartsStatus.hidden = NO;
      _trainerTuningPartsStatus.text =
          @"У этой модели нет переключаемых деталей Extra. Доступны окраска, ливрея и настройки характеристик.";
    } else {
      _trainerTuningPartsHeading.hidden = NO;
      _trainerTuningPartsHeading.text = [NSString stringWithFormat:
          @"ДЕТАЛИ КУЗОВА И ОБВЕСЫ  ·  %lu",
          (unsigned long)availableParts];
      _trainerTuningPartsStatus.hidden = YES;
    }
  }
  // A changed model may reveal only the status label and no Extra buttons.
  // Force the page's content size and frames to be recalculated in that case.
  changed = YES;

  for (UIView* item in page.subviews) {
    if (item.tag < 84 || item.tag > 92 || item.subviews.count != 2) continue;
    if (![item.subviews[0] isKindOfClass:[UILabel class]] ||
        ![item.subviews[1] isKindOfClass:[GtaivGlassSwitch class]]) continue;
    const unsigned extra = (unsigned)(item.tag - 83);
    const uint16_t bit = uint16_t(1u) << (extra - 1);
    const BOOL supported = modelHash && (mask & bit) != 0;
    const BOOL shouldHide = !supported;
    if (item.hidden != shouldHide) {
      item.hidden = shouldHide;
      changed = YES;
    }
    const char* rawContext =
        recomp::gen::trainer::VehicleExtraContext(modelHash, extra);
    NSString* context = [NSString stringWithUTF8String:rawContext ?: "кузовной элемент"];
    NSString* title = [NSString stringWithFormat:@"%@ · Extra %u", context, extra];
    UILabel* label = (UILabel*)item.subviews[0];
    if (![label.text isEqualToString:title]) {
      label.text = title;
      changed = YES;
    }
    GtaivGlassSwitch* partSwitch = (GtaivGlassSwitch*)item.subviews[1];
    const BOOL isActive = (activeMask & bit) != 0;
    if (partSwitch.isOn != isActive)
      [partSwitch setOn:isActive animated:YES];
    item.layer.borderColor = isActive
        ? [UIColor colorWithRed:0.20 green:0.63 blue:1 alpha:0.92].CGColor
        : [UIColor colorWithWhite:1 alpha:0.22].CGColor;
  }
  if (changed) {
    [self setNeedsLayout];
    [self layoutIfNeeded];
  }
}

- (void)tick {
  if(g_trainer_only) {
    if(!_trainerPanel.hidden && _selectedTrainerCategory==5) [self updateAvailableVehicleExtras];
    return;
  }
  const int want = g_context.load();
  if (want != _layout || !CGSizeEqualToSize(_laidOutFor,self.bounds.size)) [self showLayout:want];
  if (_editing) {
    _lookX = _lookY = 0;
    if (g_pad) {
      SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_RIGHTX,0);
      SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_RIGHTY,0);
    }
    return;
  }
  const CFTimeInterval now = CACurrentMediaTime();
  const CGFloat dt = _lastTick > 0 ? std::max<CGFloat>(now-_lastTick,1.0/240) : 1.0/60;
  _lastTick = now;
  bool virtualStickActive = false;
  for (const auto& entry : _tracks)
    virtualStickActive = virtualStickActive || (entry.second.rightStick && !entry.second.ignored);
  CGFloat dx = 0, dy = 0;
  for (auto& entry : _tracks) {
    Track& t = entry.second;
    if (!t.right || t.button >= 0) continue;
    if (!virtualStickActive) {
      dx += t.at.x-t.last.x;
      dy += t.at.y-t.last.y;
    }
    t.last = t.at;
  }
  if (virtualStickActive) {
    // The explicitly touched virtual stick owns the right axes until release.
    _lookX = _lookY = 0;
    return;
  }
  const CGFloat ease = 1-std::pow(0.5,dt*60);
  const CGFloat sensitivity = _lookSensitivity;
  _lookX += ((dx*sensitivity)/(kLookFullSpeed*dt)-_lookX)*ease;
  _lookY += ((dy*sensitivity)/(kLookFullSpeed*dt)-_lookY)*ease;
  if (g_pad) {
    SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_RIGHTX,Axis(_lookX));
    SDL_SetJoystickVirtualAxis(g_pad,SDL_GAMEPAD_AXIS_RIGHTY,Axis(_lookY));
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
  // PC-touch builds reuse this view solely for the trainer UI. Do not attach
  // an SDL virtual gamepad or let a connected controller hide the trainer.
  const bool trainerOnly = g_trainer_only;
  const bool real = trainerOnly ? false : RealPad();
  if (trainerOnly || real) {
    if (real && self.view) [self.view suspendForRealController];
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
  self.view.hidden = trainerOnly ? NO : real;
  if (trainerOnly || !real) [self.view tick];
}

@end

static GtaivTouchView* TrainerViewForPCBridge(){
  for(UIScene*scene in UIApplication.sharedApplication.connectedScenes){
    if(![scene isKindOfClass:UIWindowScene.class])continue;
    for(UIWindow*w in ((UIWindowScene*)scene).windows){
      if(!w.isKeyWindow||!w.rootViewController.view)continue;
      for(UIView*v in w.rootViewController.view.subviews)if([v isKindOfClass:GtaivTouchView.class])return (GtaivTouchView*)v;
    }
  }return nil;
}
extern "C" void GtaivTrainerOverlaySetPCEditing(bool editing){[TrainerViewForPCBridge() setPCTrainerEditing:editing?YES:NO];}
extern "C" int GtaivTrainerOverlaySelectAt(CGFloat x,CGFloat y,CGFloat*cx,CGFloat*cy){
  GtaivTouchView*v=TrainerViewForPCBridge();if(!v)return -1;CGPoint c=CGPointZero;
  int s=[v selectPCTrainerElementAt:CGPointMake(x,y) center:&c];if(cx)*cx=c.x;if(cy)*cy=c.y;return s;
}
extern "C" void GtaivTrainerOverlayMoveSelected(int s,CGFloat x,CGFloat y){[TrainerViewForPCBridge() movePCTrainerElement:s center:CGPointMake(x,y)];}
extern "C" void GtaivTrainerOverlaySaveSelected(int s){[TrainerViewForPCBridge() savePCTrainerElement:s];}
extern "C" bool GtaivTrainerOverlayResizeSelected(int s,bool up){return [TrainerViewForPCBridge() resizePCTrainerElement:s increase:up?YES:NO];}
extern "C" bool GtaivTrainerOverlayChangeSelectedOpacity(int s,bool up){return [TrainerViewForPCBridge() changePCTrainerElementOpacity:s increase:up?YES:NO];}

// main.cpp: once the launcher is gone.
void GtaivTrainerOverlayStart() {
  if (const char* e = std::getenv("GTAIV_TOUCH"); e && *e == '0') return;
  g_trainer_only = true;
  static GtaivTouchDriver* driver = [GtaivTouchDriver new];
  CADisplayLink* link = [CADisplayLink displayLinkWithTarget:driver selector:@selector(frame:)];
  link.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
  [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSDefaultRunLoopMode];
}

// bench.cpp, from the game's main loop.
void GtaivTrainerOverlayContext(bool in_game, bool in_vehicle, bool menu) {
  g_context.store(!in_game || menu ? kMenu : in_vehicle ? kInVehicle : kOnFoot);
}

// Called by the PC-touch driver after it installs its full-screen view.
void GtaivTrainerOverlayBringToFront() {
  static __weak UIView* cached;
  UIView* overlay=cached;
  if(!overlay.window) { overlay=TrainerViewForPCBridge(); cached=overlay; }
  UIView* root=overlay.superview;
  if(overlay && root.subviews.lastObject!=overlay) [root bringSubviewToFront:overlay];
}
