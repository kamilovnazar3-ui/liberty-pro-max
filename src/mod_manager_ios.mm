#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <zlib.h>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace {
NSString *T(NSString *en, NSString *ru) {
  NSString *lang=[NSUserDefaults.standardUserDefaults stringForKey:@"LauncherInterfaceLanguage"]?:@"system";
  return ([lang isEqualToString:@"ru"]||([lang isEqualToString:@"system"]&&[NSLocale.preferredLanguages.firstObject hasPrefix:@"ru"]))?ru:en;
}
NSString *Root(){return [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/gtaiv/drive_c/mods"];}
uint16_t R16(const uint8_t*p){return p[0]|(uint16_t(p[1])<<8);}
uint32_t R32(const uint8_t*p){return p[0]|(uint32_t(p[1])<<8)|(uint32_t(p[2])<<16)|(uint32_t(p[3])<<24);}
uint32_t CRC(const uint8_t*p,size_t n){uint32_t c=~0u;for(size_t i=0;i<n;i++){c^=p[i];for(int j=0;j<8;j++)c=(c>>1)^(0xedb88320u&(0u-(c&1)));}return ~c;}
struct Entry{std::string path;uint16_t method;uint32_t crc,cs,us,off;bool dir;};
bool Unzip(NSURL *url,NSURL *out,NSString **why){
 NSError *e=nil;NSDictionary *a=[NSFileManager.defaultManager attributesOfItemAtPath:url.path error:&e];
 if(e||[a fileSize]>300ull*1024*1024){*why=T(@"ZIP is unreadable or larger than 300 MB.",@"ZIP не читается или больше 300 МБ.");return false;}
 NSData*d=[NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:&e];if(!d||d.length<22){*why=T(@"Could not read ZIP.",@"Не удалось прочитать ZIP.");return false;}
 const uint8_t*p=(const uint8_t*)d.bytes;size_t end=0,lo=d.length>65557?d.length-65557:0;bool found=false;
 for(size_t i=d.length-22;;--i){if(R32(p+i)==0x06054b50){end=i;found=true;break;}if(i==lo)break;}
 if(!found){*why=T(@"Invalid ZIP directory.",@"Повреждённая таблица ZIP.");return false;}
 uint16_t count=R16(p+end+10);uint32_t cds=R32(p+end+12),cdo=R32(p+end+16);
 if(R16(p+end+4)||R16(p+end+6)||count==0xffff||count>5000||cds==0xffffffff||cdo==0xffffffff||uint64_t(cdo)+cds>d.length){*why=T(@"ZIP64 and multi-part archives are not supported.",@"ZIP64 и многотомные архивы не поддерживаются.");return false;}
 std::vector<Entry> es;size_t q=cdo;uint64_t total=0;NSString*root=nil;bool one=true,rootFile=false;
 for(int i=0;i<count;i++){
  if(q+46>d.length||R32(p+q)!=0x02014b50){*why=T(@"Damaged ZIP directory.",@"Повреждена таблица ZIP.");return false;}
  uint16_t flags=R16(p+q+8),method=R16(p+q+10),nl=R16(p+q+28),xl=R16(p+q+30),cl=R16(p+q+32);
  uint32_t crc=R32(p+q+16),cs=R32(p+q+20),us=R32(p+q+24),off=R32(p+q+42),ext=R32(p+q+38);
  if(q+46ull+nl+xl+cl>d.length||(flags&1)||(method!=0&&method!=8)||cs==0xffffffff||us==0xffffffff||us>256ull*1024*1024||total+us>768ull*1024*1024||((ext>>16)&0170000)==0120000){*why=T(@"Unsupported, encrypted or oversized ZIP entry.",@"Зашифрованный, неподдерживаемый или слишком большой файл.");return false;}
  NSString*n=[[NSString alloc]initWithBytes:p+q+46 length:nl encoding:NSUTF8StringEncoding];if(!n)n=[[NSString alloc]initWithBytes:p+q+46 length:nl encoding:NSISOLatin1StringEncoding];
  n=[n stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];if(!n||!n.length||[n hasPrefix:@"/"]||[n containsString:@":"]){*why=T(@"Unsafe path in ZIP.",@"Небезопасный путь в ZIP.");return false;}
  bool dir=[n hasSuffix:@"/"];NSMutableArray*parts=[NSMutableArray array];
  for(NSString*x in [n componentsSeparatedByString:@"/"]){if(!x.length||[x isEqualToString:@"."])continue;if([x isEqualToString:@".."]){*why=T(@"ZIP path traversal was blocked.",@"Опасный путь в ZIP заблокирован.");return false;}[parts addObject:x];}
  if(!parts.count){*why=T(@"Invalid ZIP path.",@"Некорректный путь в ZIP.");return false;}
  n=[parts componentsJoinedByString:@"/"];
  if(!dir){total+=us;if(parts.count<2)rootFile=true;else if(!root)root=parts[0];else if(![root isEqualToString:parts[0]])one=false;}
  es.push_back({std::string(n.UTF8String),method,crc,cs,us,off,dir});q+=46+nl+xl+cl;
 }
 NSString*strip=(one&&!rootFile)?root:nil;NSFileManager*fm=NSFileManager.defaultManager;
 if(![fm createDirectoryAtURL:out withIntermediateDirectories:YES attributes:nil error:&e]){*why=e.localizedDescription;return false;}
 for(const Entry&z:es){
  NSString*rel=[[NSString alloc]initWithBytes:z.path.data() length:z.path.size() encoding:NSUTF8StringEncoding];
  if(strip){NSString*pre=[strip stringByAppendingString:@"/"];if(![rel hasPrefix:pre])continue;rel=[rel substringFromIndex:pre.length];}
  if(!rel.length)continue;NSString*dest=[out.path stringByAppendingPathComponent:rel];
  if(z.dir){if(![fm createDirectoryAtPath:dest withIntermediateDirectories:YES attributes:nil error:&e]){*why=e.localizedDescription;return false;}continue;}
  if(z.off+30ull>d.length||R32(p+z.off)!=0x04034b50){*why=T(@"Damaged ZIP file header.",@"Повреждён заголовок ZIP-файла.");return false;}
  uint64_t start=uint64_t(z.off)+30+R16(p+z.off+26)+R16(p+z.off+28);if(start+z.cs>d.length){*why=T(@"ZIP entry is out of bounds.",@"Файл выходит за границы ZIP.");return false;}
  NSMutableData*b=[NSMutableData dataWithLength:z.us];
  if(z.method==0){if(z.cs!=z.us){*why=T(@"Invalid stored ZIP entry.",@"Некорректный ZIP-файл.");return false;}if(z.us)memcpy(b.mutableBytes,p+start,z.us);}
  else{z_stream s{};s.next_in=(Bytef*)(p+start);s.avail_in=z.cs;s.next_out=(Bytef*)b.mutableBytes;s.avail_out=z.us;
   if(inflateInit2(&s,-MAX_WBITS)!=Z_OK){*why=@"zlib init failed";return false;}int r=inflate(&s,Z_FINISH);inflateEnd(&s);
   if(r!=Z_STREAM_END||s.total_out!=z.us){*why=T(@"Could not decompress ZIP entry.",@"Не удалось распаковать файл ZIP.");return false;}}
  if(CRC((const uint8_t*)b.bytes,b.length)!=z.crc){*why=T(@"ZIP checksum mismatch.",@"Ошибка контрольной суммы ZIP.");return false;}
  if(![fm createDirectoryAtPath:[dest stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:&e]||![b writeToFile:dest options:NSDataWritingAtomic error:&e]){*why=e.localizedDescription;return false;}
 }
 return true;
}
NSString*Name(NSString*s){s=[s stringByDeletingPathExtension];NSCharacterSet*bad=[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 _-()."]invertedSet];s=[[s componentsSeparatedByCharactersInSet:bad]componentsJoinedByString:@"_"];s=[s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];return s.length?[s substringToIndex:MIN((NSUInteger)48,s.length)]:@"Imported Mod";}
NSArray*Folders(){NSArray*a=[NSFileManager.defaultManager contentsOfDirectoryAtPath:Root() error:nil]?:@[];NSMutableArray*r=[NSMutableArray array];for(NSString*n in a)if(![n hasPrefix:@"."]||[n hasPrefix:@".disabled-"]){BOOL d=NO;if([NSFileManager.defaultManager fileExistsAtPath:[Root() stringByAppendingPathComponent:n] isDirectory:&d]&&d)[r addObject:n];}return [r sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];}
}
@interface IosMods:UIViewController<UITableViewDataSource,UITableViewDelegate,UIDocumentPickerDelegate>
@property(nonatomic,strong)UITableView*table;@property(nonatomic,strong)UIButton*add;@property(nonatomic,strong)UIActivityIndicatorView*spin;@property(nonatomic,strong)NSArray*mods;@property(nonatomic,strong)NSArray*backups;
@end
@implementation IosMods
-(void)viewDidLoad{[super viewDidLoad];self.title=T(@"Mods",@"Моды");self.view.backgroundColor=UIColor.blackColor;self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
 UIButton*done=[UIButton buttonWithType:UIButtonTypeSystem];[done setTitle:T(@"Done",@"Готово") forState:UIControlStateNormal];[done addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];done.translatesAutoresizingMaskIntoConstraints=NO;
 self.add=[UIButton buttonWithType:UIButtonTypeSystem];[self.add setTitle:T(@"＋ Import ZIP",@"＋ Импорт ZIP") forState:UIControlStateNormal];[self.add addTarget:self action:@selector(import) forControlEvents:UIControlEventTouchUpInside];self.add.translatesAutoresizingMaskIntoConstraints=NO;
 UIButton*back=[UIButton buttonWithType:UIButtonTypeSystem];[back setTitle:T(@"Backups",@"Резервные копии") forState:UIControlStateNormal];[back addTarget:self action:@selector(presentBackups) forControlEvents:UIControlEventTouchUpInside];back.translatesAutoresizingMaskIntoConstraints=NO;
 UILabel*note=[UILabel new];note.numberOfLines=0;note.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];note.textColor=UIColor.secondaryLabelColor;note.text=T(@"Data mods and .img files only. ASI/DLL plugins are not supported.",@"Поддерживаются игровые файлы и .img. Плагины ASI/DLL не поддерживаются.");note.translatesAutoresizingMaskIntoConstraints=NO;
 self.table=[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];self.table.dataSource=self;self.table.delegate=self;self.table.backgroundColor=UIColor.blackColor;self.table.translatesAutoresizingMaskIntoConstraints=NO;
 self.spin=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];self.spin.hidesWhenStopped=YES;self.spin.translatesAutoresizingMaskIntoConstraints=NO;
 for(UIView*v in @[done,self.add,back,note,self.table,self.spin])[self.view addSubview:v];UILayoutGuide*g=self.view.safeAreaLayoutGuide;
 [NSLayoutConstraint activateConstraints:@[[done.topAnchor constraintEqualToAnchor:g.topAnchor constant:8],[done.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-20],[self.add.topAnchor constraintEqualToAnchor:g.topAnchor constant:8],[self.add.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],[back.topAnchor constraintEqualToAnchor:self.add.bottomAnchor constant:2],[back.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],[note.topAnchor constraintEqualToAnchor:back.bottomAnchor constant:8],[note.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24],[note.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-24],[self.table.topAnchor constraintEqualToAnchor:note.bottomAnchor constant:4],[self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[self.table.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],[self.spin.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[self.spin.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor]]];[self reload];}
-(void)close{[self dismissViewControllerAnimated:YES completion:nil];}
-(void)reload{[NSFileManager.defaultManager createDirectoryAtPath:Root() withIntermediateDirectories:YES attributes:nil error:nil];self.mods=Folders();self.backups=[NSFileManager.defaultManager contentsOfDirectoryAtPath:[Root() stringByAppendingPathComponent:@".backups"] error:nil]?:@[];[self.table reloadData];}
-(NSInteger)tableView:(UITableView*)t numberOfRowsInSection:(NSInteger)s{return self.mods.count;}
-(UITableViewCell*)tableView:(UITableView*)t cellForRowAtIndexPath:(NSIndexPath*)ip{UITableViewCell*c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];NSString*n=self.mods[ip.row];BOOL off=[n hasPrefix:@".disabled-"];c.textLabel.text=off?[n substringFromIndex:10]:n;c.detailTextLabel.text=off?T(@"Disabled",@"Отключён"):T(@"Enabled · tap for actions",@"Включён · нажмите для действий");c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;c.backgroundColor=[UIColor colorWithWhite:.11 alpha:1];return c;}
-(void)tableView:(UITableView*)t didSelectRowAtIndexPath:(NSIndexPath*)ip{[t deselectRowAtIndexPath:ip animated:YES];NSString*n=self.mods[ip.row];BOOL off=[n hasPrefix:@".disabled-"];UIAlertController*a=[UIAlertController alertControllerWithTitle:n message:T(@"Choose an action",@"Выберите действие") preferredStyle:UIAlertControllerStyleActionSheet];
 [a addAction:[UIAlertAction actionWithTitle:off?T(@"Enable",@"Включить"):T(@"Disable",@"Отключить") style:UIAlertActionStyleDefault handler:^(UIAlertAction*x){NSString*d=off?[n substringFromIndex:10]:[@".disabled-" stringByAppendingString:n];NSError*e=nil;[NSFileManager.defaultManager moveItemAtPath:[Root() stringByAppendingPathComponent:n] toPath:[Root() stringByAppendingPathComponent:d] error:&e];if(e)[self alert:e.localizedDescription];[self reload];}]];
 [a addAction:[UIAlertAction actionWithTitle:T(@"Remove (keep backup)",@"Удалить (сохранить копию)") style:UIAlertActionStyleDestructive handler:^(UIAlertAction*x){NSString*b=[Root() stringByAppendingPathComponent:@".backups"];[NSFileManager.defaultManager createDirectoryAtPath:b withIntermediateDirectories:YES attributes:nil error:nil];NSString*d=[b stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@",n,NSUUID.UUID.UUIDString]];NSError*e=nil;[NSFileManager.defaultManager moveItemAtPath:[Root() stringByAppendingPathComponent:n] toPath:d error:&e];if(e)[self alert:e.localizedDescription];[self reload];}]];
 [a addAction:[UIAlertAction actionWithTitle:T(@"Cancel",@"Отмена") style:UIAlertActionStyleCancel handler:nil]];if(UI_USER_INTERFACE_IDIOM()==UIUserInterfaceIdiomPad){a.popoverPresentationController.sourceView=t;a.popoverPresentationController.sourceRect=[t rectForRowAtIndexPath:ip];}[self presentViewController:a animated:YES completion:nil];}
-(void)import{UIDocumentPickerViewController*p=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[([UTType typeWithIdentifier:@"public.zip-archive"] ?: [UTType typeWithIdentifier:@"public.data"])] asCopy:YES];p.delegate=self;[self presentViewController:p animated:YES completion:nil];}
-(void)documentPicker:(UIDocumentPickerViewController*)c didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls{NSURL*u=urls.firstObject;if(!u)return;self.add.enabled=NO;[self.spin startAnimating];dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{NSString*root=Root();NSString*tmp=[@".staging-" stringByAppendingString:NSUUID.UUID.UUIDString];NSURL*stage=[NSURL fileURLWithPath:[root stringByAppendingPathComponent:tmp] isDirectory:YES];NSString*why=nil;BOOL ok=Unzip(u,stage,&why);NSError*e=nil;
 if(ok){NSArray*items=[NSFileManager.defaultManager contentsOfDirectoryAtPath:stage.path error:nil]?:@[];BOOL valid=NO;for(NSString*x in items)if([@[@"pc",@"common",@"update",@"TLAD",@"TBoGT"] containsObject:x]||[x.lowercaseString isEqualToString:@"pc"]||[x.lowercaseString isEqualToString:@"common"]||[x.lowercaseString isEqualToString:@"update"]||[x.lowercaseString isEqualToString:@"tlad"]||[x.lowercaseString isEqualToString:@"tbogt"])valid=YES;if(!valid){ok=NO;why=T(@"Not a GTA IV data mod. Expected pc/, common/, update/, TLAD/ or TBoGT/.",@"Это не похоже на мод GTA IV: нужны папки pc/, common/, update/, TLAD/ или TBoGT/.");}}
 if(ok){NSString*n=Name(u.lastPathComponent),*dest=n;for(int i=2;[[NSFileManager defaultManager]fileExistsAtPath:[root stringByAppendingPathComponent:dest]];i++)dest=[NSString stringWithFormat:@"%@ (%d)",n,i];if(![[NSFileManager defaultManager]moveItemAtPath:stage.path toPath:[root stringByAppendingPathComponent:dest] error:&e]){ok=NO;why=e.localizedDescription;}}
 if(!ok)[NSFileManager.defaultManager removeItemAtURL:stage error:nil];dispatch_async(dispatch_get_main_queue(),^{[self.spin stopAnimating];self.add.enabled=YES;[self reload];[self alert:ok?T(@"Mod installed. It will load next time the game starts.",@"Мод установлен. Он загрузится при следующем запуске игры."):why?:T(@"Import failed.",@"Ошибка импорта.")];});});}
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
