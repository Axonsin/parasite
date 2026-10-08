"""Build the two-surface / two-process acceptance fixture with installed SDK tools only."""
import subprocess,zipfile,shutil,os
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
SDK=Path(os.environ.get('ANDROID_HOME',str(Path.home()/'AppData/Local/Android/Sdk')))
TOOLS=SDK/'build-tools/36.1.0';JAR=SDK/'platforms/android-35/android.jar'
SRC=ROOT/'scripts/fixtures/multiwindow';OUT=ROOT/'local/live-v0.8.0/fixture';OUT.mkdir(parents=True,exist_ok=True)
classes=OUT/'classes';classes.mkdir(exist_ok=True);dex=OUT/'dex';dex.mkdir(exist_ok=True)
def run(args):subprocess.run(list(map(str,args)),check=True)
run(['javac','--release','8','-cp',JAR,'-d',classes,*SRC.glob('*.java')])
run([TOOLS/'d8.bat','--lib',JAR,'--output',dex,*classes.rglob('*.class')])
run([TOOLS/'aapt.exe','package','-f','-M',SRC/'AndroidManifest.xml','-I',JAR,'-F',OUT/'unsigned.apk'])
run(['wsl','/home/danny/android-ndk-r16b/toolchains/aarch64-linux-android-4.9/prebuilt/linux-x86_64/bin/aarch64-linux-android-gcc','--sysroot=/home/danny/android-ndk-r16b/platforms/android-23/arch-arm64','-shared','-fPIC','/mnt/d/Projects/rdc_parasite/scripts/fixtures/multiwindow/abi.c','-o','/mnt/d/Projects/rdc_parasite/local/live-v0.8.0/fixture/libfixture.so'])
with zipfile.ZipFile(OUT/'unsigned.apk','a') as z:
 z.write(dex/'classes.dex','classes.dex');z.write(OUT/'libfixture.so','lib/arm64-v8a/libfixture.so')
run([TOOLS/'zipalign.exe','-f','4',OUT/'unsigned.apk',OUT/'aligned.apk'])
run([TOOLS/'apksigner.bat','sign','--ks',Path.home()/'.android/debug.keystore','--ks-pass','pass:android','--key-pass','pass:android','--out',OUT/'fixture.apk',OUT/'aligned.apk'])
print(OUT/'fixture.apk')
