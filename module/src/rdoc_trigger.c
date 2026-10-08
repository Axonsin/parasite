// RenderDoc 1.46 target control, protocol 9. Streaming chunks align to 64 bytes.
// The same standalone binary provides flock(fd) for ROMs without the shell utility.
#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#define LIMIT (16u * 1024u * 1024u)
#define PATH_LIMIT 4096
static void emit(int fd, const char *fmt, ...) {
  char line[PATH_LIMIT + 256]; va_list ap; va_start(ap,fmt);
  int n=vsnprintf(line,sizeof(line),fmt,ap); va_end(ap);
  if(n>0) write(fd,line,(size_t)n<sizeof(line)?(size_t)n:sizeof(line)-1);
}
static double now_ms(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return t.tv_sec*1000.0+t.tv_nsec/1000000.0; }
static uint32_t u32(const unsigned char *p) { return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24; }
static uint64_t u64(const unsigned char *p) { return (uint64_t)u32(p)|((uint64_t)u32(p+4)<<32); }
static void put32(unsigned char *p,uint32_t n) { for(int i=0;i<4;i++) p[i]=(unsigned char)(n>>(8*i)); }
static size_t align64(size_t n) { return (n+63)&~(size_t)63; }
static int string_end(const unsigned char *p,size_t n,size_t *at,size_t *start,size_t *len) {
  if(*at+4>n) return 0;
  size_t z=u32(p+*at); if(z>LIMIT) return -1;
  if(*at+4+z>n) return 0;
  if(start) *start=*at+4;
  if(len) *len=z;
  *at+=4+z; return 1;
}
struct api_status { unsigned driver; int presenting, supported; char message[4096]; };
struct stream { unsigned char *data; size_t len,cap; uint32_t *known; size_t count; int handshake, busy, windows_known, noop; unsigned pid, windows; struct api_status apis[32]; size_t api_count; char client[4096]; double activity, last_packet; uint64_t capture_time, capture_bytes; };
static int consume(struct stream *s,int historical,char *capture) {
  while(s->len>=8) {
    unsigned char *p=s->data; uint32_t type=u32(p),declared=u32(p+4),id=0;
    size_t at=8,path_start=0,path_len=0; uint64_t bytes=0; int r;
    if(type==3) {
      at=12; if(s->len<12) return 0;
      r=string_end(p,s->len,&at,NULL,NULL); if(r<=0) return r;
      r=string_end(p,s->len,&at,&path_start,&path_len); if(r<=0) return r;
    } else
    if(type==2) {
      if(s->len<12) return 0;
      if(u32(p+8)!=9) { emit(2,"unsupported RenderDoc protocol\n"); return -1; }
      at=12; r=string_end(p,s->len,&at,NULL,NULL); if(r<=0) return r;
      at+=4;
    } else if(type==4) {
      if(s->len<20) return 0;
      id=u32(p+8); at=20; r=string_end(p,s->len,&at,&path_start,&path_len); if(r<=0) return r;
      if(path_len==0||path_len>=PATH_LIMIT||p[path_start]!='/'||memchr(p+path_start,0,path_len)) return -1;
      if(at+8>s->len) return 0;
      uint64_t thumbnail=u64(p+at); if(thumbnail>LIMIT) return -1;
      at=align64(at+8)+(size_t)thumbnail;
      if(at+16>s->len) return 0;
      bytes=u64(p+at+8); at+=16; r=string_end(p,s->len,&at,NULL,NULL); if(r<=0) return r;
    } else if(type==5) {
      at=14; if(at>s->len) return 0;
      r=string_end(p,s->len,&at,NULL,NULL); if(r<=0) return r;
    } else if(type==10) at=16;
    else if(type==11||type==13) at=12;
    else if(type!=1&&type!=14) { emit(2,"unsupported packet %u\n",type); return -1; }
    if(type==2 && at<=s->len) s->pid=u32(p+at-4);
    if(declared) { if(declared>LIMIT||at>8+declared) return -1; at=8+declared; }
    size_t end=align64(at); if(end>s->len) return 0;
    s->last_packet=now_ms();
    if(type==2) { s->handshake=1; }
    if(type==3) { s->busy=1; size_t z=path_len<sizeof(s->client)-1?path_len:sizeof(s->client)-1; memcpy(s->client,p+path_start,z); s->client[z]=0; }
    if(type==13) { s->windows_known=1; s->windows=u32(p+8); }
    if(type==1) s->noop=1; else s->activity=now_ms();
    if(type==5) {
      unsigned driver=u32(p+8); size_t i=0;
      for(;i<s->api_count;i++) if(s->apis[i].driver==driver) break;
      if(i==s->api_count) { if(i>=32) return -1; s->api_count++; }
      struct api_status *a=&s->apis[i]; a->driver=driver; a->presenting=p[12]!=0; a->supported=p[13]!=0;
      size_t z=u32(p+14); if(z>=sizeof(a->message)) z=sizeof(a->message)-1;
      memcpy(a->message,p+18,z); a->message[z]=0;
    }
    if(type==4) {
      int old=0; for(size_t i=0;i<s->count;i++) if(s->known[i]==id) { old=1; break; }
      if(!old) {
        if(s->count>=262144) return -1;
        uint32_t *next=realloc(s->known,(s->count+1)*sizeof(uint32_t)); if(!next) return -1;
        s->known=next; s->known[s->count++]=id;
      }
      if(!historical&&!old) {
        s->capture_time=u64(p+12); s->capture_bytes=bytes;
        memcpy(capture,p+path_start,path_len); capture[path_len]=0;
      }
    }
    memmove(s->data,s->data+end,s->len-end); s->len-=end;
    if(s->busy) { emit(1,"BUSY\n"); return -1; }
    if(capture[0]) return 1;
  }
  return 0;
}
static int receive(int fd,struct stream *s,int historical,char *path,int timeout) {
  int buffered=consume(s,historical,path); if(buffered!=0) return buffered;
  struct pollfd p={fd,POLLIN,0}; int ready;
  ready=poll(&p,1,timeout);
  if(ready<0&&errno==EINTR) return 0;
  if(ready<=0) return ready;
  if(s->len+8192>LIMIT+8192) return -1;
  if(s->len+8192>s->cap) { size_t cap=s->len+8192; void *q=realloc(s->data,cap); if(!q) return -1; s->data=q; s->cap=cap; }
  ssize_t n; do { n=read(fd,s->data+s->len,8192); } while(n<0&&errno==EINTR);
  if(n<=0) { emit(2,"target disconnected\n"); return -1; }
  s->len+=(size_t)n;
  int result=consume(s,historical,path); if(result<0) return -1;
  return 1;
}
static int send_block(int fd,unsigned type,unsigned value) {
  unsigned char b[64]={0}; put32(b,type); put32(b+8,value);
  if(type==2) { put32(b+12,4); memcpy(b+16,"ksu!",4); b[20]=0; }
  size_t sent=0; while(sent<64) {
    ssize_t n=write(fd,b+sent,64-sent); if(n<0&&errno==EINTR) continue;
    if(n<=0) { emit(2,"target write failed: %s\n",strerror(errno)); return -1; } sent+=(size_t)n;
  }
  return 0;
}
#ifndef RDOC_CONTROL
int main(int argc,char **argv) {
  if(argc==3&&!strcmp(argv[1],"--lock-fd")) return flock(atoi(argv[2]),LOCK_EX|LOCK_NB)==0?0:1;
  signal(SIGPIPE,SIG_IGN);
  unsigned port=38920,frames=1; double wait=60000,handshake=5000; int c;
  while((c=getopt(argc,argv,"p:n:w:t:h"))!=-1) {
    if(c=='p') port=(unsigned)strtoul(optarg,NULL,10);
    else if(c=='n') frames=(unsigned)strtoul(optarg,NULL,10);
    else if(c=='w') wait=strtod(optarg,NULL)*1000;
    else if(c=='t') handshake=strtod(optarg,NULL)*1000;
    else { emit(2,"usage: rdoc-trigger [-p port] [-n 1..10] [-w seconds] [-t handshake_seconds]\n"); return 2; }
  }
  if(!frames||frames>10||wait<=0||wait>600000||handshake<=0||handshake>30000) return 2;
  int fd=socket(AF_UNIX,SOCK_STREAM,0); if(fd<0) return 1;
  struct sockaddr_un address={0}; address.sun_family=AF_UNIX;
  char name[64]; snprintf(name,sizeof(name),"renderdoc_%u",port); memcpy(address.sun_path+1,name,strlen(name));
  if(connect(fd,(struct sockaddr*)&address,(socklen_t)(offsetof(struct sockaddr_un,sun_path)+1+strlen(name)))) {
    emit(1,"CONNECT_FAILED %u\n",port); close(fd); return 1;
  }
  struct stream s={0}; char path[PATH_LIMIT]={0}; int result=1;
  double total_end=now_ms()+handshake+5000+wait;
  if(send_block(fd,2,9)) goto done;
  double start=now_ms();
  while(!s.handshake&&now_ms()-start<handshake) if(receive(fd,&s,1,path,100)<0) goto done;
  if(!s.handshake) { emit(1,"NO_HANDSHAKE\n"); goto done; }
  emit(1,"TARGET_CONNECTED\n");
  start=now_ms(); double quiet=start;
  while(now_ms()-quiet<700) {
    if(now_ms()-start>=5000||now_ms()>=total_end) { emit(1,"INITIAL_MESSAGES_TIMEOUT\n"); goto done; }
    int r=receive(fd,&s,1,path,100); if(r<0) goto done; if(r>0) quiet=now_ms();
  }
  // A partial historical message must complete before a trigger can safely be sent.
  if(s.len) { emit(1,"INCOMPLETE_INITIAL_MESSAGE\n"); goto done; }
  if(send_block(fd,6,frames)) goto done;
  start=now_ms();
  while(now_ms()-start<wait&&now_ms()<total_end) {
    if(receive(fd,&s,0,path,100)<0) goto done;
    if(path[0]) { emit(1,"CAPTURE %s\n",path); result=0; goto done; }
  }
  emit(1,"NO_CAPTURE\n");
done:
  free(s.data); free(s.known); close(fd); return result;
}
#endif
