#pragma once
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <string>
#include <vector>
#include <fcntl.h>
#include <unistd.h>
#include "unzip.h"
#include "vehicle_img.h"

namespace liberty_mod {
namespace fs = std::filesystem;
enum class Status { Ok, Invalid, Space, IO, Unsupported, NoData };
struct Archive {
  unzFile zip;
  ~Archive() { if (zip) unzClose(zip); }
};

inline bool Plugin(const std::string& ext) {
  return ext==".asi" || ext==".dll" || ext==".exe" || ext==".net" ||
         ext==".cs" || ext==".lua" || ext==".dylib" || ext==".bat";
}

// The game already resolves nested pc/, common/ and episode folders.
// Keep those paths intact, even when a ZIP contains just one root.
inline Status Extract(const fs::path& input, const fs::path& stage, bool& skipped) {
  skipped = false;
  Archive a{unzOpen64(input.c_str())};
  unz_global_info64 info{};
  if (!a.zip || unzGetGlobalInfo64(a.zip,&info)!=UNZ_OK || !info.number_entry)
    return Status::Invalid;
  std::error_code ec;
  if (!fs::create_directories(stage,ec) || ec) return Status::IO;
  std::vector<char> buf(128*1024);
  uint64_t required=0, packBytes=0;
  bool hasData=false;
  for (int pass=0; pass<2; ++pass) {
    int code=unzGoToFirstFile(a.zip);
    for (uint64_t i=0; i<info.number_entry; ++i,code=unzGoToNextFile(a.zip)) {
      unz_file_info64 z{};
      if (code!=UNZ_OK || unzGetCurrentFileInfo64(a.zip,&z,buf.data(),buf.size(),
          nullptr,0,nullptr,0)!=UNZ_OK || !z.size_filename || z.size_filename>=buf.size())
        return Status::Invalid;
      std::string name(buf.data(),z.size_filename);
      std::replace(name.begin(),name.end(),'\\','/');
      if (name.front()=='/' || name.find(':')!=std::string::npos ||
          name.find('\0')!=std::string::npos || ((z.external_fa>>16)&0170000)==0120000)
        return Status::Invalid;
      if ((z.flag&1) || z.disk_num_start || (z.compression_method!=0 && z.compression_method!=8))
        return Status::Unsupported;
      fs::path rel;
      bool data=false, episode=false, hidden=false;
      std::string last;
      for (const auto& part:fs::path(name)) {
        if (part=="..") return Status::Invalid;
        if (part.empty() || part==".") continue;
        last=part.string();
        for (auto& ch:last) if (ch>='A' && ch<='Z') ch+=32;
        hidden |= last.front()=='.' || last=="__macosx";
        episode |= last=="tlad" || last=="tbogt";
        data |= last=="pc" || last=="common" || last=="audio" || last=="movies";
        rel/=part;
      }
      if (hidden || rel.empty() || name.back()=='/') continue;
      const auto ext=fs::path(last).extension().string();
      if (Plugin(ext)) { skipped=true; continue; }
      if (ext==".img") {
        if (episode || last=="update.img") { skipped=true; continue; }
      } else if (!data && !episode && !LooseResource(ext) && !Photo(ext)) {
        const auto dest=DataPath(last);
        if(dest.empty()) continue;
        rel=dest;
      }
      if (!Photo(ext) && z.uncompressed_size) hasData=true;
      if (!pass && LooseResource(ext)) {
        if(z.uncompressed_size>UINT64_MAX-packBytes) return Status::Space;
        packBytes+=z.uncompressed_size;
      }
      if (!pass) {
        if (z.uncompressed_size>UINT64_MAX-required) return Status::Space;
        required+=z.uncompressed_size;
        continue;
      }
      const auto dst=stage/rel;
      fs::create_directories(dst.parent_path(),ec);
      if (ec) return Status::IO;
      int fd=open(dst.c_str(),O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0600);
      if (fd<0) return Status::IO;
      FILE* out=fdopen(fd,"wb");
      if (!out) { close(fd); return Status::IO; }
      if (unzOpenCurrentFile(a.zip)!=UNZ_OK) { fclose(out); return Status::Invalid; }
      uint64_t written=0;
      Status result=Status::Ok;
      for (;;) {
        int n=unzReadCurrentFile(a.zip,buf.data(),buf.size());
        if (!n) break;
        if (n<0 || uint64_t(n)>z.uncompressed_size-written) { result=Status::Invalid; break; }
        if (fwrite(buf.data(),1,n,out)!=size_t(n)) { result=Status::IO; break; }
        written+=n;
      }
      const int check=unzCloseCurrentFile(a.zip);
      if (fclose(out)!=0 || result==Status::IO) return Status::IO;
      if (check!=UNZ_OK || written!=z.uncompressed_size || result!=Status::Ok)
        return Status::Invalid;
    }
    if (code!=UNZ_END_OF_LIST_OF_FILE) return Status::Invalid;
    if (!pass) {
      if (!required || !hasData) return Status::NoData;
      auto space=fs::space(stage,ec);
      if (ec) return Status::IO;
      if (required>space.available || packBytes>space.available-required) return Status::Space;
    }
  }
  return Status::Ok;
}
} // namespace liberty_mod
