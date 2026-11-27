import argparse,configparser,pathlib,zipfile,hashlib
p=pathlib.Path(__file__).resolve().parents[1];a=argparse.ArgumentParser();a.add_argument('--output',type=pathlib.Path,required=True);out=a.parse_args().output;out.mkdir(parents=True,exist_ok=True);folder=p/'mod'
c=configparser.ConfigParser(interpolation=None);c.read(folder/'mod.ini',encoding='utf-8-sig');mid=c['mod']['id'];name=mid+'-'+c['mod']['version']+'.zip';dest=out/name
if dest.exists():raise RuntimeError('Refusing to overwrite '+name)
with zipfile.ZipFile(dest,'w',zipfile.ZIP_DEFLATED,compresslevel=9)as z:
 for f in sorted(folder.rglob('*')):
  if f.is_file():
   if f.suffix.lower()not in {'.lua','.ini','.md'}and f.name!='LICENSE':raise RuntimeError('Unexpected payload '+str(f))
   z.write(f,mid+'/'+f.relative_to(folder).as_posix())
(out/'SHA256SUMS.txt').write_text(hashlib.sha256(dest.read_bytes()).hexdigest()+'  '+name+'\n',encoding='ascii')
