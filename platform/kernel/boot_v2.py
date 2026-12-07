#!/usr/bin/env python3
"""Build or verify this ROCK 5B's fixed-size Android boot v2 image offline."""
import argparse, hashlib, struct, pathlib, json
P=pathlib.Path
STOCK='4ec7eb5082c899cb9f43a7feb740efe472e37cae1425785831f1ece50167b300'
def check(ok,msg):
    if not ok: raise ValueError(msg)
def sha(data): return hashlib.sha256(data).hexdigest()
def parse(data,verify=True):
    u=lambda i:struct.unpack_from('<I',data,i)[0]
    check(len(data)==41943040 and data[:8]==b'ANDROID!' and u(40)==2 and u(1644)==1660,'Wrong boot layout')
    page=u(36); check(page==2048 and u(1632)==0,'Unexpected layout')
    at=page; h=hashlib.sha1(); parts={}
    for name,off in [('kernel',8),('ramdisk',16),('second',24),('recovery_dtbo',1632),('dtb',1648)]:
        n=u(off); x=data[at:at+n]; check(len(x)==n,'Truncated '+name)
        parts[name]={'offset':at,'size':n,'sha256':sha(x)}
        h.update(x); h.update(struct.pack('<I',n)); at+=(n+page-1)//page*page
    check(not any(data[at:]),'Unexpected footer or trailing data')
    ident=h.digest()+bytes(12)
    if verify: check(data[576:608]==ident,'Bad Android v2 image ID')
    return parts,ident
def extract(data,p):
    return data[p['offset']:p['offset']+p['size']]
def compare(stock,new):
    check(sha(stock)==STOCK,'Wrong original boot partition')
    a,_=parse(stock); b,ident=parse(new)
    k=a['kernel']; i=k['offset']; j=i+k['size']
    check(new[:576]==stock[:576] and new[608:i]==stock[608:i] and new[j:]==stock[j:],'Non-kernel bytes differ')
    check(all(a[n]==b[n] for n in a if n!='kernel'),'Auxiliary payload changed')
    code=extract(new,b['kernel'])
    check(code[:64]==stock[i:i+64] and code[56:60]==b'ARM\x64','Wrong ARM64 header')
    check(b'Linux version 5.10.66 (rock5b-go-test@radxa-lab)' in code,'Wrong experimental kernel')
    return {'original_sha256':STOCK,'experimental_sha256':sha(new),'bytes':len(new),'android_id':ident[:20].hex(),'parts':b,'unchanged_except_kernel_and_id':True}
def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('original',type=P); ap.add_argument('candidate',type=P)
    ap.add_argument('--build-from-image',type=P,help='Create a new local file from an ARM64 Image. Without this flag only verify.')
    args=ap.parse_args()
    for p in [args.original,args.candidate,args.build_from_image]:
        if p is not None and p.exists(): check(p.is_file(),'Only ordinary files are supported')
    stock=args.original.read_bytes()
    check(sha(stock)==STOCK,'Wrong original')
    if args.build_from_image:
        parts,_=parse(stock); k=parts['kernel']; i=k['offset']; code=args.build_from_image.read_bytes()
        check(len(code)==k['size'],'Refusing changed layout')
        new=bytearray(stock); new[i:i+len(code)]=code; new[576:608]=parse(new,False)[1]
        compare(stock,new)
        with args.candidate.open('xb') as f: f.write(new)
    print(json.dumps(compare(stock,args.candidate.read_bytes()),indent=2))
if __name__=='__main__': main()
