#!/usr/bin/env python3
"""Inspect GTA IV WFT vehicle fragments for extra_N geometry and component parts."""
from __future__ import annotations
import argparse, concurrent.futures, csv, json, re, struct, subprocess, tempfile
from pathlib import Path

EXTRA = re.compile(r"^extra[_ -]?(\d+)$", re.I)
SIZES = {5120: ("b",1), 5121: ("B",1), 5122: ("h",2), 5123: ("H",2), 5125: ("I",4), 5126: ("f",4)}
VECTORS = {"SCALAR":1,"VEC2":2,"VEC3":3,"VEC4":4,"MAT2":4,"MAT3":9,"MAT4":16}

def joaat(s):
    h=0
    for b in s.lower().encode("ascii","ignore"):
        h=(h+b)&0xffffffff; h=(h+(h<<10))&0xffffffff; h^=h>>6
    h=(h+(h<<3))&0xffffffff; h^=h>>11; h=(h+(h<<15))&0xffffffff
    return h

def read_glb(path):
    b=path.read_bytes()
    if len(b)<20 or b[:4]!=b"glTF": raise ValueError("invalid GLB")
    version,total=struct.unpack_from("<II",b,4)
    if version!=2 or total>len(b): raise ValueError("unsupported/truncated GLB")
    p=12; doc=None; binary=b""
    while p+8<=total:
        n,kind=struct.unpack_from("<II",b,p); p+=8; chunk=b[p:p+n]; p+=n
        if kind==0x4e4f534a: doc=json.loads(chunk.decode("utf-8").rstrip(" \0"))
        elif kind==0x004e4942: binary=chunk
    if doc is None: raise ValueError("GLB JSON missing")
    return doc,binary

def accessor(doc,binary,index):
    a=doc["accessors"][index]; v=doc["bufferViews"][a["bufferView"]]
    code,size=SIZES[a["componentType"]]; n=VECTORS[a["type"]]
    stride=v.get("byteStride",size*n); start=v.get("byteOffset",0)+a.get("byteOffset",0)
    fmt=struct.Struct("<"+code*n)
    return [fmt.unpack_from(binary,start+i*stride) for i in range(a["count"])]

def parse_parts(text):
    out=[]
    for line in text.splitlines():
        if " at (" not in line or not line.startswith("  "): continue
        p=line[2:]
        if len(p)<3 or p[0] not in "* ": continue
        left,right=p[2:].split(" at (",1)
        coords,sep,draw=right.partition(")  ")
        if not sep: continue
        fields=left.split()
        if not fields: continue
        try: pos=[float(x.strip()) for x in coords.split(",")]
        except ValueError: pos=[]
        out.append({"name":fields[0],"group":" ".join(fields[1:]),"visible_by_default":p[0]=="*","position":pos,"drawable":draw.strip()})
    return out

def inspect(glb,output):
    doc,binary=read_glb(glb); nodes=doc.get("nodes",[]); skins=doc.get("skins",[]); meshes=doc.get("meshes",[])
    mesh_skin={}
    parents={child:parent for parent,node in enumerate(nodes)
             for child in node.get("children",[]) if isinstance(child,int) and 0<=child<len(nodes)}
    for node in nodes:
        if isinstance(node.get("mesh"),int) and isinstance(node.get("skin"),int): mesh_skin[node["mesh"]]=node["skin"]
    skin_names={}; bone_names=set()
    extra_node_hierarchy={}
    for node_index,node in enumerate(nodes):
        name=node.get("name")
        match=EXTRA.match(str(name or "").strip())
        if not match: continue
        slot="extra_"+str(int(match.group(1)))
        chain=[]; current=node_index; visited=set()
        while current is not None and current not in visited and 0<=current<len(nodes):
            visited.add(current)
            ancestor=nodes[current]
            chain.append({"node_index":current,"name":str(ancestor.get("name","")),
                          "translation":ancestor.get("translation",[]),
                          "rotation":ancestor.get("rotation",[]),
                          "scale":ancestor.get("scale",[])})
            current=parents.get(current)
        chain.reverse()
        children=[{"node_index":child,"name":str(nodes[child].get("name",""))}
                  for child in node.get("children",[]) if isinstance(child,int) and 0<=child<len(nodes)]
        extra_node_hierarchy.setdefault(slot,[]).append({
            "node_index":node_index,"name":name,"parent_chain":chain,"children":children,
            "mesh_index":node.get("mesh"),"skin_index":node.get("skin")
        })
    for si,skin in enumerate(skins):
        ns=[str(nodes[j].get("name","bone_"+str(j))) for j in skin.get("joints",[]) if j<len(nodes)]
        skin_names[si]=ns; bone_names.update(ns)
    weighted={}; part_meshes={}
    for node in nodes:
        name=node.get("name"); mi=node.get("mesh")
        if isinstance(name,str): bone_names.add(name)
        m=meshes[mi] if isinstance(mi,int) and 0<=mi<len(meshes) else None
        match=EXTRA.match(str(name or "").strip())
        if match and m is not None:
            slot="extra_"+str(int(match.group(1))); vv=tt=0
            for prim in m.get("primitives",[]):
                pos=prim.get("attributes",{}).get("POSITION")
                if isinstance(pos,int): vv+=doc["accessors"][pos].get("count",0)
                ix=prim.get("indices")
                if isinstance(ix,int): tt+=doc["accessors"][ix].get("count",0)//3
            part_meshes.setdefault(slot,[]).append({"vertices":vv,"triangles":tt,"primitives":len(m.get("primitives",[]))})
    for mi,m in enumerate(meshes):
        si=mesh_skin.get(mi,0 if len(skins)==1 else None)
        if si not in skin_names: continue
        names=skin_names[si]
        for prim in m.get("primitives",[]):
            attrs=prim.get("attributes",{})
            if "JOINTS_0" not in attrs or "WEIGHTS_0" not in attrs: continue
            js=accessor(doc,binary,attrs["JOINTS_0"]); ws=accessor(doc,binary,attrs["WEIGHTS_0"])
            for jj,ww in zip(js,ws):
                seen=set()
                for j,w in zip(jj,ww):
                    if w<=0.01 or j>=len(names) or j in seen: continue
                    seen.add(j); name=names[j]
                    if EXTRA.match(name.strip()):
                        x=weighted.setdefault(name,{"weighted_vertices":0,"weight_sum":0.0})
                        x["weighted_vertices"]+=1; x["weight_sum"]+=float(w)
    slots={}
    def new_slot(slot):
        return slots.setdefault(slot,{"bone_names":[],"weighted_vertices":0,"weight_sum":0.0,
            "bone_hierarchy":[],"separate_part_meshes":[],"part_instances":[]})
    for name in sorted(bone_names,key=str.casefold):
        m=EXTRA.match(name.strip())
        if m:
            slot="extra_"+str(int(m.group(1)))
            x=new_slot(slot); x["bone_names"].append(name)
            u=weighted.get(name,{})
            x["weighted_vertices"]+=u.get("weighted_vertices",0); x["weight_sum"]+=u.get("weight_sum",0.0)
            x["bone_hierarchy"].extend(extra_node_hierarchy.get(slot,[]))
    for slot,parts in part_meshes.items(): new_slot(slot)["separate_part_meshes"]=parts
    for value in slots.values():
        value["bone_hierarchy"].sort(key=lambda item:item["node_index"])
    parts=parse_parts(output)
    for part in parts:
        m=EXTRA.match(part["name"].strip())
        if m: new_slot("extra_"+str(int(m.group(1))))["part_instances"].append(part)
    slots={k:v for k,v in sorted(slots.items(),key=lambda x:int(x[0].split("_")[1]))}
    with_geometry=[k for k,v in slots.items() if v["weighted_vertices"] or v["separate_part_meshes"] or v["part_instances"]]
    return {"bones":sorted(bone_names,key=str.casefold),"parts":parts,"extras":slots,"extras_with_geometry":with_geometry}

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--openrage",required=True,type=Path); ap.add_argument("--game-dir",required=True,type=Path)
    ap.add_argument("--output",required=True,type=Path); ap.add_argument("--jobs",type=int,default=4)
    a=ap.parse_args(); archive=a.game_dir/"pc"/"vehicles.img"
    if not archive.is_file() or not (a.game_dir/"GTAIV.exe").is_file(): raise FileNotFoundError("GTA IV files are missing")
    a.output.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="vehicle-extra-") as td:
        root=Path(td); extracted=root/"vehicles"; extracted.mkdir()
        r=subprocess.run([str(a.openrage),"--game",str(a.game_dir),"extract","pc/vehicles.img","--out",str(extracted)],capture_output=True,text=True)
        if r.returncode: raise RuntimeError(r.stdout+"\n"+r.stderr)
        files=sorted((p for p in extracted.rglob("*.wft") if p.is_file()),key=lambda p:p.name.casefold())
        if not files: raise RuntimeError("No WFT files were extracted")
        def one(p):
            glb=root/(p.stem+".glb"); rel=p.relative_to(extracted).as_posix()
            virtual_path="pc/vehicles.img/"+p.name
            cmd=subprocess.run([str(a.openrage),"--game",str(a.game_dir),"model",virtual_path,"--export",str(glb)],capture_output=True,text=True)
            base={"model":p.stem,"model_hash":f"{joaat(p.stem):08X}","source":rel}
            if cmd.returncode or not glb.is_file(): return {**base,"status":"export_failed","error":(cmd.stdout+cmd.stderr)[-1000:],"extras":{},"extras_with_geometry":[]}
            try: return {**base,"status":"ok",**inspect(glb,cmd.stdout)}
            except Exception as e: return {**base,"status":"parse_failed","error":str(e),"parts":parse_parts(cmd.stdout),"extras":{},"extras_with_geometry":[]}
            finally: glb.unlink(missing_ok=True)
        results=[]
        with concurrent.futures.ThreadPoolExecutor(max_workers=max(1,a.jobs)) as pool:
            fs=[pool.submit(one,p) for p in files]
            for i,f in enumerate(concurrent.futures.as_completed(fs),1):
                results.append(f.result())
                if i%10==0 or i==len(fs): print(f"Scanned {i}/{len(fs)} WFT",flush=True)
    results.sort(key=lambda x:x["model"].casefold())
    summary={"models_total":len(results),"models_exported":sum(x["status"]=="ok" for x in results),
      "models_failed":sum(x["status"]!="ok" for x in results),
      "models_with_extra_bones":sum(bool(x.get("extras")) for x in results),
      "models_with_extra_geometry":sum(bool(x.get("extras_with_geometry")) for x in results)}
    (a.output/"vehicle-extras.json").write_text(json.dumps({"summary":summary,"vehicles":results},ensure_ascii=False,indent=2)+"\n")
    with (a.output/"vehicle-extras.csv").open("w",newline="",encoding="utf-8") as f:
        w=csv.writer(f); w.writerow(["model","hash","status","extra_bones","extras_with_geometry","extra_parts","source"])
        for x in results:
            w.writerow([x["model"],x["model_hash"],x["status"],";".join(x.get("extras",{})), ";".join(x.get("extras_with_geometry",[])),
              ";".join(k for k,v in x.get("extras",{}).items() if v.get("part_instances")),x["source"]])
    (a.output/"README.md").write_text("# GTA IV vehicle extras audit\n\n"+json.dumps(summary,ensure_ascii=False,indent=2)+"\n\nextra_N entries are model-specific component slots. Geometry is confirmed only when weighted vertices, an exported mesh, or a separately listed WFT part is present. A slot alone is not proof of an in-game upgrade or compatibility.\n")
    print("AUDIT SUMMARY "+json.dumps(summary),flush=True)
    failed=[row for row in results if row["status"]!="ok"]
    for row in failed[:8]:
        print("MODEL FAILURE "+json.dumps({"model":row["model"],"status":row["status"],"error":row.get("error","")},ensure_ascii=False),flush=True)
    return 0 if summary["models_exported"] else 1

if __name__=="__main__": raise SystemExit(main())
