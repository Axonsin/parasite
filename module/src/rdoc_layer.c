// Independent ARM64 layer inspection and exact APK entry extraction. Never dlopen input.
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <zlib.h>
#define MAX_SIZE (512u*1024u*1024u)
static const char *entry="lib/arm64-v8a/libVkLayer_GLES_RenderDoc.so";
static uint16_t r16(const unsigned char *p) { return p[0]|p[1]<<8; }
static uint32_t r32(const unsigned char *p) { return (uint32_t)r16(p)|(uint32_t)r16(p+2)<<16; }
static int range(size_t at,size_t count,size_t n) { return at<=n && count<=n-at; }
static int fail(const char *why) { fprintf(stderr,"%s\n",why); return 1; }
static uint32_t rr(uint32_t x,int n) { return x>>n|x<<(32-n); }
static void sha256(const unsigned char *p,size_t n,char out[65]) {
  static const uint32_t k[64]={0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
  uint32_t h[8]={0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19};
  size_t padded=((n+9+63)/64)*64;
  for(size_t at=0;at<padded;at+=64) {
    unsigned char block[64]={0};uint32_t w[64];
    for(size_t j=0;j<64;j++) { size_t index=at+j;if(index<n) block[j]=p[index];else if(index==n) block[j]=0x80; }
    if(at+64==padded) { uint64_t bits=(uint64_t)n*8;for(int j=0;j<8;j++) block[63-j]=bits>>(8*j); }
    for(int j=0;j<16;j++) w[j]=(uint32_t)block[j*4]<<24|(uint32_t)block[j*4+1]<<16|(uint32_t)block[j*4+2]<<8|block[j*4+3];
    for(int j=16;j<64;j++) w[j]=w[j-16]+(rr(w[j-15],7)^rr(w[j-15],18)^(w[j-15]>>3))+w[j-7]+(rr(w[j-2],17)^rr(w[j-2],19)^(w[j-2]>>10));
    uint32_t a=h[0],b=h[1],c=h[2],d=h[3],e=h[4],f=h[5],g=h[6],v=h[7];
    for(int j=0;j<64;j++) { uint32_t t1=v+(rr(e,6)^rr(e,11)^rr(e,25))+((e&f)^((~e)&g))+k[j]+w[j];uint32_t t2=(rr(a,2)^rr(a,13)^rr(a,22))+((a&b)^(a&c)^(b&c));v=g;g=f;f=e;e=d+t1;d=c;c=b;b=a;a=t1+t2; }
    h[0]+=a;h[1]+=b;h[2]+=c;h[3]+=d;h[4]+=e;h[5]+=f;h[6]+=g;h[7]+=v;
  }
  for(int i=0;i<8;i++) sprintf(out+i*8,"%08x",h[i]);
  out[64]=0;
}
static int elf(const unsigned char *p,size_t n) {
  Elf64_Ehdr h; if(n<sizeof(h)) return fail("ELF header truncated"); memcpy(&h,p,sizeof(h));
  if(memcmp(h.e_ident,ELFMAG,4)||h.e_ident[EI_CLASS]!=ELFCLASS64||h.e_ident[EI_DATA]!=ELFDATA2LSB||h.e_type!=ET_DYN||h.e_machine!=EM_AARCH64)
    return fail("expected ELF64 AArch64 shared library");
  if(h.e_shentsize!=sizeof(Elf64_Shdr)||!h.e_shnum||!range(h.e_shoff,(size_t)h.e_shnum*sizeof(Elf64_Shdr),n)) return fail("invalid ELF sections");
  unsigned found=0;
  for(size_t i=0;i<h.e_shnum;i++) {
    Elf64_Shdr s,t; memcpy(&s,p+h.e_shoff+i*sizeof(s),sizeof(s));
    if(s.sh_type!=SHT_DYNSYM) continue;
    if(s.sh_link>=h.e_shnum||s.sh_entsize!=sizeof(Elf64_Sym)||s.sh_size%sizeof(Elf64_Sym)||!range(s.sh_offset,s.sh_size,n)) return fail("invalid symbol table");
    memcpy(&t,p+h.e_shoff+s.sh_link*sizeof(t),sizeof(t)); if(!range(t.sh_offset,t.sh_size,n)) return fail("invalid string table");
    for(size_t j=0;j<s.sh_size;j+=sizeof(Elf64_Sym)) {
      Elf64_Sym symbol; memcpy(&symbol,p+s.sh_offset+j,sizeof(symbol));
      if(symbol.st_shndx==SHN_UNDEF||symbol.st_name>=t.sh_size||ELF64_ST_BIND(symbol.st_info)==STB_LOCAL||(symbol.st_other&3)==STV_HIDDEN) continue;
      const char *name=(const char *)p+t.sh_offset+symbol.st_name;
      if(!memchr(name,0,t.sh_size-symbol.st_name)) return fail("unterminated ELF symbol");
      if(!strcmp(name,"VK_LAYER_RENDERDOC_CaptureGetInstanceProcAddr")) found|=1;
      if(!strcmp(name,"VK_LAYER_RENDERDOC_CaptureGetDeviceProcAddr")) found|=2;
      if(!strcmp(name,"AndroidGLESLayer_Initialize")) found|=4;
      if(!strcmp(name,"AndroidGLESLayer_GetProcAddress")) found|=8;
    }
  }
  return found==15?0:fail("missing RenderDoc Vulkan / Android GLES entrypoints");
}
static int apk(unsigned char *p,size_t n,unsigned char **out,size_t *size) {
  if(n<22) return fail("APK truncated");
  size_t e=n-22,minimum=n>65557?n-65557:0;
  // e starts at n-22 and only decreases, so reading e..e+22 never passes the end.
  for(;;e--) { if(r32(p+e)==0x06054b50 && e+22+r16(p+e+20)==n) break; if(e==minimum) return fail("APK directory missing"); }
  if(r16(p+e+4)||r16(p+e+6)||r16(p+e+8)!=r16(p+e+10)||r16(p+e+10)==65535) return fail("unsupported APK directory");
  size_t at=r32(p+e+16),length=r32(p+e+12),end=at+length; if(!range(at,length,n)||end>e) return fail("APK directory bounds");
  int matches=0; size_t payload=0,compressed=0,plain=0; unsigned method=0; uint32_t crc=0;
  for(unsigned i=0;i<r16(p+e+10);i++) {
    if(!range(at,46,end)||r32(p+at)!=0x02014b50) return fail("invalid APK directory entry");
    size_t name=r16(p+at+28),extra=r16(p+at+30),comment=r16(p+at+32);
    if(!range(at+46,name+extra+comment,end)) return fail("APK entry bounds");
    if(name==strlen(entry)&&!memcmp(p+at+46,entry,name)) {
      if(++matches>1) return fail("duplicate APK layer entry");
      if(r16(p+at+8)&1) return fail("encrypted APK entry");
      method=r16(p+at+10);crc=r32(p+at+16);compressed=r32(p+at+20);plain=r32(p+at+24);
      size_t local=r32(p+at+42);
      if(!range(local,30,n)||r32(p+local)!=0x04034b50||r16(p+local+8)!=method||r16(p+local+6)&1) return fail("invalid APK local entry");
      size_t localname=r16(p+local+26);payload=local+30+localname+r16(p+local+28);
      if(localname!=name||!range(local+30,localname,n)||memcmp(p+local+30,entry,name)||!range(payload,compressed,n)||payload+compressed>r32(p+e+16)||!plain||plain>MAX_SIZE) return fail("APK layer bounds");
    }
    at+=46+name+extra+comment;
  }
  if(!matches) return fail("APK has no ARM64 RenderDoc layer");
  unsigned char *result=malloc(plain); if(!result) return fail("out of memory");
  int ok=0;
  if(method==0 && compressed==plain) { memcpy(result,p+payload,plain);ok=1; }
  if(method==8) {
    z_stream z={0};z.next_in=p+payload;z.avail_in=compressed;z.next_out=result;z.avail_out=plain;
    if(inflateInit2(&z,-MAX_WBITS)==Z_OK) { int code=inflate(&z,Z_FINISH);ok=code==Z_STREAM_END&&z.total_in==compressed&&z.total_out==plain;inflateEnd(&z); }
  }
  if(!ok||crc32(0,result,plain)!=crc) { free(result);return fail("APK layer decompression / CRC failed"); }
  *out=result;*size=plain;return 0;
}
int main(int argc,char **argv) {
  if(argc<3||argc>4||(strcmp(argv[1],"inspect")&&strcmp(argv[1],"prepare"))||(!strcmp(argv[1],"prepare")&&argc!=4)||(!strcmp(argv[1],"inspect")&&argc!=3)) return fail("usage: rdoc-layer inspect INPUT | prepare INPUT OUTPUT");
  FILE *f=fopen(argv[2],"rb");if(!f) { perror("open source");return 1; }
  struct stat s;if(fstat(fileno(f),&s)||s.st_size<4||s.st_size>MAX_SIZE) { fclose(f);return fail("invalid source size"); }
  size_t n=s.st_size;unsigned char *p=malloc(n);if(!p) { fclose(f);return fail("out of memory"); }
  int ok=fread(p,1,n,f)==n;fclose(f);if(!ok) { free(p);return fail("source read failed"); }
  unsigned char *layer=p;size_t size=n;
  if(memcmp(p,ELFMAG,4)) { if(apk(p,n,&layer,&size)) { free(p);return 1; } }
  int code=elf(layer,size);
  if(!code && argc==4) {
    int fd=open(argv[3],O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0600);
    if(fd<0) { perror("open output");code=1; }
    else {
      size_t at=0;while(at<size) { ssize_t wrote=write(fd,layer+at,size-at);if(wrote<0&&errno==EINTR) continue;if(wrote<=0) { code=1;break; }at+=wrote; }
      if(fsync(fd)) code=1;
      if(close(fd)) code=1;
      if(code) { unlink(argv[3]);fail("layer output write failed"); }
    }
  }
  if(!code) { char hash[65];sha256(layer,size,hash);printf("{\"valid\":true,\"size\":%zu,\"sha256\":\"%s\",\"vulkan\":true,\"gles\":true}\n",size,hash); }
  if(layer!=p) free(layer);
  free(p);return code;
}
