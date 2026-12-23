#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "mod_zip.h"
#include "launcher_text_ios.h"
namespace {
NSString *T(NSString *en, NSString *ru) {
  NSString *lang=[NSUserDefaults.standardUserDefaults stringForKey:@"LauncherInterfaceLanguage"]?:@"system";
  if([lang isEqualToString:@"system"]) lang=[NSLocale.preferredLanguages.firstObject.lowercaseString componentsSeparatedByString:@"-"].firstObject;
  return LibertyLabel(en,lang) ?: ([lang isEqualToString:@"ru"]?ru:en);
}
NSString *Root(){return [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/gtaiv/drive_c/mods"];}
bool InstallData(NSURL* url, NSURL* stage, NSString** why, bool& skipped) {
  NSString* ext=url.pathExtension.lowercaseString;
  if ([ext isEqualToString:@"img"] || liberty_mod::LooseResource(ext.UTF8String ?: "")) {
    NSFileManager* fm=NSFileManager.defaultManager;
    NSError* error=nil;
    if ([url.lastPathComponent.lowercaseString isEqualToString:@"update.img"] ||
        ![[fm attributesOfItemAtPath:url.path error:&error] fileSize]) {
      *why=T(@"Select a nonempty add-on IMG.",@"Выберите непустой дополнительный IMG.");
      return false;
    }
    if (![fm createDirectoryAtURL:stage withIntermediateDirectories:YES attributes:nil error:&error] ||
        ![fm copyItemAtURL:url toURL:[stage URLByAppendingPathComponent:url.lastPathComponent] error:&error]) {
      *why=error.localizedDescription;
      return false;
    }
    return true;
  }
  using liberty_mod::Status;
  switch (liberty_mod::Extract(url.fileSystemRepresentation,stage.fileSystemRepresentation,skipped)) {
    case Status::Ok: return true;
    case Status::Invalid: *why=T(@"Invalid ZIP, path or checksum.",@"Повреждён ZIP, путь или контрольная сумма."); break;
    case Status::IO: *why=T(@"Cannot write files. Check space and duplicate paths.",@"Ошибка записи. Проверьте место и дубликаты путей."); break;
    case Status::Space: *why=T(@"Insufficient disk space.",@"Недостаточно места для распаковки."); break;
    case Status::Unsupported: *why=T(@"Use an unencrypted ZIP with Store or Deflate.",@"Нужен ZIP без пароля со сжатием Deflate или без сжатия."); break;
    case Status::NoData: *why=T(@"No game data or add-on IMG found. Windows plugins cannot run here.",@"Нет игровых данных или дополнительных IMG. Плагины Windows не запускаются."); break;
  }
  return false;
}
bool BuildReplacements(NSURL* stage, NSString** why) {
  NSString* manifest=[NSBundle.mainBundle pathForResource:@"manifest" ofType:@"json" inDirectory:@"VehicleImages"];
  NSData* bytes=manifest ? [NSData dataWithContentsOfFile:manifest] : nil;
  NSArray* rows=bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil] : nil;
  std::set<std::string> cars, replaced;
  for(NSDictionary* row in rows) {
    NSString* model=[row[@"source_model"] stringByDeletingPathExtension];
    if(model.length) cars.insert(model.lowercaseString.UTF8String);
  }
  using liberty_mod::PackResult;
  switch(liberty_mod::PackResources(stage.fileSystemRepresentation,cars,replaced)) {
    case PackResult::Ok: return true;
    case PackResult::Duplicate: *why=T(@"Choose one variant per model.",@"Оставьте один вариант каждой модели в архиве."); break;
    case PackResult::BadResource: *why=T(@"Invalid GTA IV PC resource.",@"Нужен корректный ресурс RSC5 для GTA IV на ПК."); break;
    case PackResult::FormatLimit: *why=T(@"File exceeds IMG v3 sector range.",@"Размер ресурса превышает возможности IMG v3."); break;
    default: *why=T(@"Could not create IMG.",@"Не удалось создать IMG. Проверьте свободное место."); break;
  }
  return false;
}
NSString*Name(NSString*s){s=[s stringByDeletingPathExtension];NSCharacterSet*bad=[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 _-()."]invertedSet];s=[[s componentsSeparatedByCharactersInSet:bad]componentsJoinedByString:@"_"];s=[s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];while([s hasPrefix:@"."])s=[s substringFromIndex:1];return s.length?[s substringToIndex:MIN((NSUInteger)48,s.length)]:@"Imported Mod";}
NSArray*Folders(){NSArray*a=[NSFileManager.defaultManager contentsOfDirectoryAtPath:Root() error:nil]?:@[];NSMutableArray*r=[NSMutableArray array];for(NSString*n in a)if(![n hasPrefix:@"."]||[n hasPrefix:@".disabled-"]){BOOL d=NO;if([NSFileManager.defaultManager fileExistsAtPath:[Root() stringByAppendingPathComponent:n] isDirectory:&d]&&d)[r addObject:n];}return [r sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];}
}
@interface IosMods:UIViewController<UITableViewDataSource,UITableViewDelegate,UIDocumentPickerDelegate>
@property(nonatomic,strong)UITableView*table;@property(nonatomic,strong)UIButton*add;@property(nonatomic,strong)UIActivityIndicatorView*spin;@property(nonatomic,strong)NSArray*mods;@property(nonatomic,strong)NSArray*backups;
@end
@implementation IosMods
-(void)viewDidLoad{[super viewDidLoad];self.title=T(@"Mods",@"Моды");self.view.backgroundColor=UIColor.blackColor;self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
 UIButton*done=[UIButton buttonWithType:UIButtonTypeSystem];[done setTitle:T(@"Done",@"Готово") forState:UIControlStateNormal];[done addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];done.translatesAutoresizingMaskIntoConstraints=NO;
 self.add=[UIButton buttonWithType:UIButtonTypeSystem];[self.add setTitle:T(@"＋ Import ZIP · IMG · WFT / WTD",@"＋ Импорт ZIP · IMG · WFT / WTD") forState:UIControlStateNormal];[self.add addTarget:self action:@selector(import) forControlEvents:UIControlEventTouchUpInside];self.add.translatesAutoresizingMaskIntoConstraints=NO;
 UIButton*back=[UIButton buttonWithType:UIButtonTypeSystem];[back setTitle:T(@"Backups",@"Резервные копии") forState:UIControlStateNormal];[back addTarget:self action:@selector(presentBackups) forControlEvents:UIControlEventTouchUpInside];back.translatesAutoresizingMaskIntoConstraints=NO;
 UILabel*note=[UILabel new];note.numberOfLines=0;note.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];note.textColor=UIColor.secondaryLabelColor;note.text=T(@"ZIP / ZIP64, IMG or loose models. Match WFT, WTD and photos by vehicle name. Windows plugins are skipped.",@"ZIP / ZIP64, IMG или файлы моделей. Назовите WFT, WTD и фото по имени машины, например admiral. Оригиналы сохраняются. Плагины Windows пропускаются.");note.translatesAutoresizingMaskIntoConstraints=NO;
 self.table=[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];self.table.dataSource=self;self.table.delegate=self;self.table.backgroundColor=UIColor.blackColor;self.table.translatesAutoresizingMaskIntoConstraints=NO;
 self.spin=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];self.spin.hidesWhenStopped=YES;self.spin.translatesAutoresizingMaskIntoConstraints=NO;
 for(UIView*v in @[done,self.add,back,note,self.table,self.spin])[self.view addSubview:v];UILayoutGuide*g=self.view.safeAreaLayoutGuide;
 [NSLayoutConstraint activateConstraints:@[[done.topAnchor constraintEqualToAnchor:g.topAnchor constant:8],[done.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-20],[self.add.topAnchor constraintEqualToAnchor:g.topAnchor constant:8],[self.add.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],[back.topAnchor constraintEqualToAnchor:self.add.bottomAnchor constant:2],[back.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],[note.topAnchor constraintEqualToAnchor:back.bottomAnchor constant:8],[note.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24],[note.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-24],[self.table.topAnchor constraintEqualToAnchor:note.bottomAnchor constant:4],[self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[self.table.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],[self.spin.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[self.spin.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor]]];[self reload];}
-(void)close{[self dismissViewControllerAnimated:YES completion:nil];}
-(void)reload{[NSFileManager.defaultManager createDirectoryAtPath:Root() withIntermediateDirectories:YES attributes:nil error:nil];self.mods=Folders();self.backups=[NSFileManager.defaultManager contentsOfDirectoryAtPath:[Root() stringByAppendingPathComponent:@".backups"] error:nil]?:@[];[self.table reloadData];}
-(NSInteger)tableView:(UITableView*)t numberOfRowsInSection:(NSInteger)s{return self.mods.count;}
-(UITableViewCell*)tableView:(UITableView*)t cellForRowAtIndexPath:(NSIndexPath*)ip{UITableViewCell*c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];NSString*n=self.mods[ip.row];BOOL off=[n hasPrefix:@".disabled-"];c.textLabel.text=off?[n substringFromIndex:10]:n;c.detailTextLabel.text=off?T(@"Disabled",@"Отключён"):T(@"Enabled · tap for actions",@"Включён · нажмите для действий");NSString* list=[NSString stringWithContentsOfFile:[[Root() stringByAppendingPathComponent:n] stringByAppendingPathComponent:@".vehicles"] encoding:NSUTF8StringEncoding error:nil];
 if(list.length) {
    NSString* cars=[[list stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] stringByReplacingOccurrencesOfString:@"\n" withString:@", "];
    c.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@", c.detailTextLabel.text,cars.uppercaseString];
    c.detailTextLabel.numberOfLines=0;
 }
 c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;c.backgroundColor=[UIColor colorWithWhite:.11 alpha:1];return c;}
-(void)tableView:(UITableView*)t didSelectRowAtIndexPath:(NSIndexPath*)ip{[t deselectRowAtIndexPath:ip animated:YES];NSString*n=self.mods[ip.row];BOOL off=[n hasPrefix:@".disabled-"];UIAlertController*a=[UIAlertController alertControllerWithTitle:n message:T(@"Choose an action",@"Выберите действие") preferredStyle:UIAlertControllerStyleActionSheet];
 [a addAction:[UIAlertAction actionWithTitle:off?T(@"Enable",@"Включить"):T(@"Disable",@"Отключить") style:UIAlertActionStyleDefault handler:^(UIAlertAction*x){NSString*d=off?[n substringFromIndex:10]:[@".disabled-" stringByAppendingString:n];NSError*e=nil;[NSFileManager.defaultManager moveItemAtPath:[Root() stringByAppendingPathComponent:n] toPath:[Root() stringByAppendingPathComponent:d] error:&e];if(e)[self alert:e.localizedDescription];[self reload];}]];
 [a addAction:[UIAlertAction actionWithTitle:T(@"Remove (keep backup)",@"Удалить (сохранить копию)") style:UIAlertActionStyleDestructive handler:^(UIAlertAction*x){NSString*b=[Root() stringByAppendingPathComponent:@".backups"];[NSFileManager.defaultManager createDirectoryAtPath:b withIntermediateDirectories:YES attributes:nil error:nil];NSString*d=[b stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@",n,NSUUID.UUID.UUIDString]];NSError*e=nil;[NSFileManager.defaultManager moveItemAtPath:[Root() stringByAppendingPathComponent:n] toPath:d error:&e];if(e)[self alert:e.localizedDescription];[self reload];}]];
 [a addAction:[UIAlertAction actionWithTitle:T(@"Cancel",@"Отмена") style:UIAlertActionStyleCancel handler:nil]];if(UI_USER_INTERFACE_IDIOM()==UIUserInterfaceIdiomPad){a.popoverPresentationController.sourceView=t;a.popoverPresentationController.sourceRect=[t rectForRowAtIndexPath:ip];}[self presentViewController:a animated:YES completion:nil];}
-(void)import {
  UTType* img=[UTType typeWithFilenameExtension:@"img"] ?: UTTypeData;
  NSMutableArray* types=[NSMutableArray arrayWithObjects:([UTType typeWithIdentifier:@"public.zip-archive"] ?: UTTypeData),img,nil];
  for (NSString* ext in @[@"wft",@"wtd",@"wdr",@"wdd",@"wbn"]) {
    UTType* type=[UTType typeWithFilenameExtension:ext];
    if(type) [types addObject:type];
  }
  UIDocumentPickerViewController* p=[[UIDocumentPickerViewController alloc]
      initForOpeningContentTypes:types asCopy:YES];
  p.delegate=self;
  [self presentViewController:p animated:YES completion:nil];
}
-(void)documentPicker:(UIDocumentPickerViewController*)c didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls{NSURL*u=urls.firstObject;if(!u)return;self.add.enabled=NO;[self.spin startAnimating];dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSString*root=Root();NSString*tmp=[@".staging-" stringByAppendingString:NSUUID.UUID.UUIDString];NSURL*stage=[NSURL fileURLWithPath:[root stringByAppendingPathComponent:tmp] isDirectory:YES];NSString*why=nil;bool skipped=false;BOOL ok=InstallData(u,stage,&why,skipped);NSError*e=nil;
 if(ok) ok=BuildReplacements(stage,&why);
 if(ok){NSString*n=Name(u.lastPathComponent),*dest=n;for(int i=2;[[NSFileManager defaultManager]fileExistsAtPath:[root stringByAppendingPathComponent:dest]];i++)dest=[NSString stringWithFormat:@"%@ (%d)",n,i];if(![[NSFileManager defaultManager]moveItemAtPath:stage.path toPath:[root stringByAppendingPathComponent:dest] error:&e]){ok=NO;why=e.localizedDescription;}}
 if(!ok)[NSFileManager.defaultManager removeItemAtURL:stage error:nil];dispatch_async(dispatch_get_main_queue(),^{[self.spin stopAnimating];self.add.enabled=YES;[self reload];[self alert:ok?(skipped?T(@"Data installed. Unsupported plugins or archives were skipped. Some features may not work.",@"Данные установлены. Несовместимые плагины или архивы пропущены. Часть функций может не работать."):T(@"Data installed. Restart the game to apply.",@"Данные установлены. Перезапустите игру.")):why?:T(@"Import failed.",@"Ошибка импорта.")];});});}
-(void)presentBackups {
  if (self.backups.count == 0) {
    [self alert:T(@"No backups yet.", @"Резервных копий пока нет.")];
    return;
  }
  UIAlertController *a = [UIAlertController
      alertControllerWithTitle:T(@"Backups", @"Резервные копии")
      message:T(@"Select a backup to restore.", @"Выберите копию для восстановления.")
      preferredStyle:UIAlertControllerStyleActionSheet];
  for (NSString *backup in self.backups) {
    [a addAction:[UIAlertAction actionWithTitle:backup
        style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
          NSString *name = backup.length > 37
              ? [backup substringToIndex:backup.length - 37] : @"Restored Mod";
          if ([name hasPrefix:@".disabled-"])
            name = [name substringFromIndex:10];
          NSString *destination = name;
          for (int i = 2; [[NSFileManager defaultManager]
              fileExistsAtPath:[Root() stringByAppendingPathComponent:destination]]; i++) {
            destination = [NSString stringWithFormat:@"%@ (%d)", name, i];
          }
          NSString *backupPath = [[Root() stringByAppendingPathComponent:@".backups"]
              stringByAppendingPathComponent:backup];
          NSString *destinationPath = [Root() stringByAppendingPathComponent:destination];
          NSError *error = nil;
          [[NSFileManager defaultManager] moveItemAtPath:backupPath
              toPath:destinationPath error:&error];
          if (error) [self alert:error.localizedDescription];
          [self reload];
        }]];
  }
  [a addAction:[UIAlertAction actionWithTitle:T(@"Cancel", @"Отмена")
      style:UIAlertActionStyleCancel handler:nil]];
  if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(20, 60, 220, 40);
  }
  [self presentViewController:a animated:YES completion:nil];
}
-(void)alert:(NSString*)s{UIAlertController*a=[UIAlertController alertControllerWithTitle:T(@"Mods",@"Моды") message:s preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];[self presentViewController:a animated:YES completion:nil];}
@end
void PresentIosModsManager(UIViewController*p){IosMods*m=[IosMods new];UINavigationController*n=[[UINavigationController alloc]initWithRootViewController:m];n.modalPresentationStyle=UIModalPresentationPageSheet;[p presentViewController:n animated:YES completion:nil];}
