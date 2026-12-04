"""Build a minimal presenting Vulkan target with installed Android SDK/NDK only."""
import os,subprocess,zipfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1];SDK=Path(os.environ.get('ANDROID_HOME',str(Path.home()/'AppData/Local/Android/Sdk')))
TOOLS=SDK/'build-tools/36.1.0';JAR=SDK/'platforms/android-35/android.jar';SRC=ROOT/'scripts/fixtures/vulkan';OUT=ROOT/'local/layer-v0.9.0/vulkan-fixture'
def run(args):subprocess.run(list(map(str,args)),check=True)
def main():
 OUT.mkdir(parents=True,exist_ok=True);classes=OUT/'classes';classes.mkdir(exist_ok=True);dex=OUT/'dex';dex.mkdir(exist_ok=True)
 run(['javac','--release','8','-cp',JAR,'-d',classes,SRC/'MainActivity.java'])
 run([TOOLS/'d8.bat','--lib',JAR,'--output',dex,*classes.rglob('*.class')])
 run([TOOLS/'aapt.exe','package','-f','-M',SRC/'AndroidManifest.xml','-I',JAR,'-F',OUT/'unsigned.apk'])
 ndk=os.environ.get('ANDROID_NDK_R16B') or os.environ.get('HOME')+'/android-ndk-r16b';run(['wsl',ndk+'/toolchains/llvm/prebuilt/linux-x86_64/bin/clang','--target=aarch64-none-linux-android','--gcc-toolchain='+ndk+'/toolchains/aarch64-linux-android-4.9/prebuilt/linux-x86_64','--sysroot='+ndk+'/platforms/android-26/arch-arm64','-isystem',ndk+'/sysroot/usr/include','-isystem',ndk+'/sysroot/usr/include/aarch64-linux-android','-D__ANDROID_API__=26','-shared','-fPIC','-O2','/mnt/d/Projects/rdc_parasite/scripts/fixtures/vulkan/render.c','-lvulkan','-landroid','-llog','-o','/mnt/d/Projects/rdc_parasite/local/layer-v0.9.0/vulkan-fixture/libfixture.so'])
 with zipfile.ZipFile(OUT/'unsigned.apk','a') as z:z.write(dex/'classes.dex','classes.dex');z.write(OUT/'libfixture.so','lib/arm64-v8a/libfixture.so')
 run([TOOLS/'zipalign.exe','-f','4',OUT/'unsigned.apk',OUT/'aligned.apk'])
 run([TOOLS/'apksigner.bat','sign','--ks',Path.home()/'.android/debug.keystore','--ks-pass','pass:android','--key-pass','pass:android','--out',OUT/'fixture.apk',OUT/'aligned.apk'])
 print(OUT/'fixture.apk')
if __name__=='__main__':main()
