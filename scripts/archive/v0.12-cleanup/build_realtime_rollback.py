"""Keep the backed-up APK code/assets intact, raise only versionCode, and use the original signer."""
import hashlib,json,os,struct,subprocess,tempfile,zipfile
from pathlib import Path
from release_spec import ROOT,release_spec
WORK=ROOT/'local/realtime-v0.10.0'
SDK=Path(os.environ.get('LOCALAPPDATA',Path.home()/'AppData/Local'))/'Android/Sdk/build-tools/36.0.0'
JAVA=Path('C:/Program Files/Android/Android Studio/jbr/bin/java.exe')

def patch_version(blob,version):
    data=bytearray(blob);kind,header,total=struct.unpack_from('<HHI',data)
    assert kind==3 and total==len(data)
    resources=[];offset=header;changed=[]
    while offset<total:
        kind,size,length=struct.unpack_from('<HHI',data,offset)
        assert length>=size>=8 and offset+length<=total
        if kind==0x180:resources=list(struct.unpack_from('<'+'I'*((length-size)//4),data,offset+size))
        if kind==0x102:
            extension=offset+size;start,step,count=struct.unpack_from('<HHH',data,extension+8)
            for index in range(count):
                attribute=extension+start+step*index;name=struct.unpack_from('<I',data,attribute+4)[0]
                if name<len(resources) and resources[name]==0x0101021b:
                    assert step>=20 and data[attribute+15] in (0x10,0x11)
                    assert struct.unpack_from('<I',data,attribute+8)[0]==0xffffffff
                    old=struct.unpack_from('<I',data,attribute+16)[0]
                    struct.pack_into('<I',data,attribute+16,version);changed.append((attribute+16,old))
        offset+=length
    assert len(changed)==1
    offset,old=changed[0]
    assert all(a==b for i,(a,b) in enumerate(zip(blob,data)) if not offset<=i<offset+4)
    return bytes(data),old,offset

def main():
    target=WORK/'rollback-compatible.apk';version=release_spec()['app_version_code']
    with tempfile.TemporaryDirectory(prefix='parasite-rollback-') as directory:
        temp=Path(directory);unsigned=temp/'unsigned.apk';aligned=temp/'aligned.apk'
        with zipfile.ZipFile(WORK/'rollback.apk') as original,zipfile.ZipFile(unsigned,'w') as output:
            for info in original.infolist():
                if info.filename.startswith('META-INF/'):continue
                value=original.read(info)
                if info.filename=='AndroidManifest.xml':value,old,offset=patch_version(value,version)
                output.writestr(info,value)
        subprocess.run([str(SDK/'zipalign.exe'),'-P','16','-f','4',str(unsigned),str(aligned)],check=True)
        properties=dict(line.split('=',1) for line in (ROOT/'app/android/key.properties').read_text().splitlines() if '=' in line and not line.startswith('#'))
        for name,key in [('store-pass','storePassword'),('key-pass','keyPassword')]: (temp/name).write_text(properties[key].strip(),encoding='utf8')
        signer=[str(JAVA),'-jar',str(SDK/'lib/apksigner.jar')]
        subprocess.run(signer+['sign','--ks',str(ROOT/'app/android/keystore/rdoc-release.jks'),'--ks-key-alias',properties['keyAlias'].strip(),'--ks-pass','file:'+str(temp/'store-pass'),'--key-pass','file:'+str(temp/'key-pass'),'--out',str(target),str(aligned)],check=True,capture_output=True)
        verified=subprocess.run(signer+['verify','--print-certs',str(target)],check=True,capture_output=True,text=True).stdout
        assert '4e9573fa9d77174b0323766604497f60582360768242117eea2ef864526850fc' in verified
        badging=subprocess.run([str(SDK/'aapt2.exe'),'dump','badging',str(target)],check=True,capture_output=True,text=True).stdout.splitlines()[0]
        assert f"versionCode='{version}'" in badging and "versionName='0.5.0'" in badging
        with zipfile.ZipFile(WORK/'rollback.apk') as original,zipfile.ZipFile(target) as compatible:
            entries={name:hashlib.sha256(original.read(name)).hexdigest() for name in original.namelist() if name!='AndroidManifest.xml' and not name.startswith('META-INF/')}
            assert all(hashlib.sha256(compatible.read(name)).hexdigest()==digest for name,digest in entries.items())
        audit={'original_version_code':old,'compatible_version_code':version,'manifest_value_offset':offset,'only_manifest_version_and_signature_changed':True,'original_entry_hashes':entries,'signature':verified,'badging':badging}
        (WORK/'rollback-apk-audit.json').write_text(json.dumps(audit,indent=2),encoding='utf8')
    manifest=json.loads((WORK/'rollback-manifest.json').read_text(encoding='utf8'))
    for name in ('rollback-compatible.apk','rollback-apk-audit.json'):manifest['files'][name]=hashlib.sha256((WORK/name).read_bytes()).hexdigest()
    (WORK/'rollback-manifest.json').write_text(json.dumps(manifest,indent=2),encoding='utf8')
    print('COMPATIBLE ROLLBACK PASS: original APK payload hashes preserved; versionCode='+str(version),flush=True)
if __name__=='__main__':main()
