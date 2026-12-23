#pragma once
#include <array>
#include <filesystem>
#include <fstream>
#include <map>
#include <set>
#include <string>
#include <vector>
#include <zlib.h>

namespace liberty_mod {
namespace fs = std::filesystem;
inline std::string LowerName(std::string s) {
  for (auto& ch:s) if(ch>='A'&&ch<='Z') ch+=32;
  return s;
}
inline bool LooseResource(const std::string& ext) {
  return ext==".wft" || ext==".wtd" || ext==".wdr" || ext==".wdd" || ext==".wbn";
}
inline bool Photo(const std::string& ext) {
  return ext==".jpg" || ext==".png" || ext==".jpeg";
}
inline std::string DataPath(const std::string& name) {
  if(name=="handling.dat" || name=="vehicles.ide" || name=="carcols.dat" ||
     name=="weaponinfo.xml" || name=="visualsettings.dat" || name=="cargrp.dat")
    return "common/data/"+name;
  if(name=="timecyc.dat") return "pc/data/"+name;
  return {};
}
struct ImgEntry {
  fs::path file;
  uint32_t flags, type, block, count;
};
enum class PackResult { Ok, BadResource, Duplicate, WriteError, FormatLimit };

// Validate compressed RSC5 data before registration. Process chunks so large
// textures never have to coexist in RAM with their decompressed copies.
inline bool CheckResource(std::ifstream& in, uint32_t flags) {
  uint64_t expected=(uint64_t(flags&2047)<<(((flags>>11)&15)+8))+
                    (uint64_t((flags>>15)&2047)<<(((flags>>26)&15)+8));
  if (!expected || (flags&0xc0000000u)!=0xc0000000u) return false;
  z_stream s{};
  if(inflateInit(&s)!=Z_OK) return false;
  std::vector<unsigned char> src(65536), dst(65536);
  int rc=Z_OK;
  while(rc==Z_OK && s.total_out<=expected) {
    if(!s.avail_in) {
      in.read(reinterpret_cast<char*>(src.data()),src.size());
      s.next_in=src.data(); s.avail_in=unsigned(in.gcount());
    }
    s.next_out=dst.data(); s.avail_out=unsigned(dst.size());
    rc=inflate(&s,Z_NO_FLUSH);
  }
  bool ok=rc==Z_STREAM_END && s.total_out==expected;
  inflateEnd(&s);
  return ok;
}

// Build a separate, sector-aligned PC IMG v3 in the hidden staging folder.
// The existing add-on loader registers this after the stock archives.
inline PackResult PackResources(const fs::path& stage,const std::set<std::string>& cars,
                                std::set<std::string>& replaced) {
  std::map<std::string,ImgEntry> entries;
  std::vector<fs::path> photos;
  std::error_code ec;
  uint64_t toc=0;
  fs::recursive_directory_iterator it(stage,ec),end;
  for (; !ec && it!=end; it.increment(ec)) {
    if(!it->is_regular_file(ec)) continue;
    auto file=it->path();
    auto name=LowerName(file.filename().string()), ext=LowerName(file.extension().string());
    auto stem=LowerName(file.stem().string());
    if (Photo(ext) && cars.count(stem)) {photos.push_back(file);continue;}
    if (!LooseResource(ext)) continue;
    auto path=LowerName(file.lexically_relative(stage).generic_string());
    if (path.find("tlad/")!=std::string::npos || path.find("tbogt/")!=std::string::npos) continue;
    bool car=cars.count(stem);
    if (!car && ("/"+path).find("/pc/")!=std::string::npos &&
        path.find(".img/")==std::string::npos && ext!=".wft") continue;
    if(name.size()>127 || name.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789_-.+")!=std::string::npos)
      return PackResult::BadResource;
    if(entries.count(name)) return PackResult::Duplicate;
    uint32_t h[3]{};
    std::ifstream in(file,std::ios::binary);
    if(!in.read(reinterpret_cast<char*>(h),12) || h[0]!=0x05435352 ||
       (ext==".wft" && h[1]!=112) || (ext==".wtd" && h[1]!=8) || !CheckResource(in,h[2]))
      return PackResult::BadResource;
    const auto bytes=it->file_size(ec);
    if(ec || bytes>65535ull*2048) return PackResult::FormatLimit;
    entries[name]={file,h[2],h[1],0,uint32_t((bytes+2047)/2048)};
    toc+=16+name.size()+1;
    if(car) replaced.insert(stem);
  }
  if(ec) return PackResult::WriteError;
  if(entries.empty()) return PackResult::Ok;
  if(toc>UINT32_MAX-2068) return PackResult::FormatLimit;
  uint64_t block=(20+toc+2047)/2048;
  auto output=stage/"liberty_replacements.img";
  if(fs::exists(output,ec) || ec) return PackResult::Duplicate;
  std::ofstream out(output,std::ios::binary);
  auto put=[&](uint32_t x){out.write(reinterpret_cast<const char*>(&x),4);};
  put(0xa94e2a52); put(3); put(uint32_t(entries.size())); put(uint32_t(toc)); put(16);
  for(auto& [name,e]:entries) {
    if(block+e.count>UINT32_MAX) return PackResult::FormatLimit;
    e.block=uint32_t(block);
    put(e.flags); put(e.type); put(e.block); put(e.count);
    block+=e.count;
  }
  for(const auto& [name,e]:entries) out.write(name.c_str(),name.size()+1);
  const char pad[2048]{};
  auto align=[&](){auto pos=std::streamoff(out.tellp());if(pos>=0)out.write(pad,(2048-pos%2048)%2048);};
  align();
  for(const auto& [name,e]:entries) {
    std::ifstream in(e.file,std::ios::binary);
    out<<in.rdbuf();
    align();
    if(!out || std::streamoff(out.tellp())!=int64_t(e.block+e.count)*2048)
      return PackResult::WriteError;
  }
  out.close();
  if(!out) return PackResult::WriteError;
  for(const auto& [name,e]:entries)
    if(!fs::remove(e.file,ec) || ec) return PackResult::WriteError;
  for(const auto& p:photos) {
    auto stem=LowerName(p.stem().string());
    if(!replaced.count(stem)) continue;
    fs::create_directories(stage/".photos",ec);
    if(ec) return PackResult::WriteError;
    fs::rename(p,stage/".photos"/stem,ec);
    if(ec) return PackResult::WriteError;
  }
  if(!replaced.empty()) {
    std::ofstream list(stage/".vehicles");
    for(const auto& model:replaced) list<<model<<"\n";
    list.close();
    if(!list) return PackResult::WriteError;
  }
  return PackResult::Ok;
}
}
