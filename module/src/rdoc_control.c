// Persistent controller for the installed RenderDoc 1.46 protocol. No capture SO linkage.
#define RDOC_CONTROL
#include "rdoc_trigger.c"
#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/inotify.h>
#include <sys/wait.h>
#include <sys/xattr.h>
static double boot_ms(void) { struct timespec t; clock_gettime(CLOCK_BOOTTIME,&t); return t.tv_sec*1000.0+t.tv_nsec/1000000.0; }
static unsigned long long status_version;
static char controller_instance[128];
static double command_sent_ms,completed_ms;
static double command_sent_unix_ms,completed_unix_ms;
struct completed_capture { char path[PATH_LIMIT]; struct stat info; };
static struct completed_capture completed_captures[10];
static unsigned completed_count;
static const char *completed_package;
static double unix_ms(void) { struct timespec t; clock_gettime(CLOCK_REALTIME,&t); return t.tv_sec*1000.0+t.tv_nsec/1000000.0; }
static volatile sig_atomic_t stopping;
static unsigned selected_port;
static int target_frozen(unsigned pid) {
  char path[4096],line[4096];
  snprintf(path,sizeof(path),"/proc/%u/cgroup",pid);
  FILE *f=fopen(path,"r");
  if(f) {
    while(fgets(line,sizeof(line),f)) {
      if(strncmp(line,"0::/",4))continue;
      line[strcspn(line,"\r\n")]=0;
      if(strstr(line+3,"/../"))continue;
      snprintf(path,sizeof(path),"/sys/fs/cgroup%.*s/cgroup.events",4000,line+3);
      FILE *events=fopen(path,"r");
      if(events) {
        char state[128];
        while(fgets(state,sizeof(state),events))if(!strncmp(state,"frozen 1",8)){fclose(events);fclose(f);return 1;}
        fclose(events);
      }
    }
    fclose(f);
  }
  snprintf(path,sizeof(path),"/proc/%u/wchan",pid);
  f=fopen(path,"r");if(!f)return 0;
  line[0]=0;fgets(line,sizeof(line),f);fclose(f);
  return strstr(line,"freezer")!=NULL;
}
static void stop_signal(int sig) { (void)sig; stopping=1; }
static void json_string(FILE *f,const char *s) {
  fputc('"',f); for(;*s;s++) { unsigned char c=(unsigned char)*s;
    if(c=='"'||c=='\\') fprintf(f,"\\%c",c);
    else if(c<32) fprintf(f,"\\u%04x",c); else fputc(c,f);
  } fputc('"',f);
}
static unsigned long long proc_start(unsigned pid) {
  char path[80],buf[4096]; snprintf(path,sizeof(path),"/proc/%u/stat",pid);
  FILE *f=fopen(path,"r"); if(!f) return 0;
  char *r=fgets(buf,sizeof(buf),f); fclose(f); if(!r) return 0;
  char *p=strrchr(buf,')'); if(!p) return 0; p+=2;
  for(int i=0;i<19;i++) { p=strchr(p,' '); if(!p) return 0; p++; }
  return strtoull(p,NULL,10);
}
static int identity(unsigned pid,unsigned long long start,const char *pkg) {
  if(!start||proc_start(pid)!=start) return 0;
  char path[80],buf[4096]={0}; snprintf(path,sizeof(path),"/proc/%u/cmdline",pid);
  int fd=open(path,O_RDONLY); if(fd<0) return 0; ssize_t n=read(fd,buf,sizeof(buf)-1); close(fd);
  size_t z=strlen(pkg);
  return n>0&&!strncmp(buf,pkg,z)&&(buf[z]==0||buf[z]==':')&&proc_start(pid)==start;
}
static const char *api_name(unsigned n) {
  switch(n) { case 2:return "OpenGL"; case 9:return "OpenGLES"; case 8:return "Vulkan"; default:return "Unknown"; }
}
static void response(const char *dir,const char *id,int code,const char *msg,const char *capture) {
  char path[4096],temp[4096]; snprintf(path,sizeof(path),"%s/%s.reply",dir,id);
  snprintf(temp,sizeof(temp),"%s/%s.tmp",dir,id); FILE *f=fopen(temp,"w"); if(!f) return;
  fprintf(f,"{\"code\":%d,\"message\":",code);json_string(f,msg);
  fprintf(f,",\"capture\":");json_string(f,capture);
  fprintf(f,",\"request_id\":");json_string(f,id);
  if(code==0 && capture[0]) {
    fprintf(f,",\"captures\":[");
    for(unsigned i=0;i<completed_count;i++) {
      struct completed_capture *c=&completed_captures[i];
      const char *name=strrchr(c->path,'/');name=name?name+1:c->path;
      if(i)fputc(',',f);
      fprintf(f,"{\"path\":");json_string(f,c->path);
      fprintf(f,",\"name\":");json_string(f,name);
      fprintf(f,",\"package\":");json_string(f,completed_package);
      fprintf(f,",\"origin\":");json_string(f,strstr(c->path,"/Android/data/")?"data":"media");
      fprintf(f,",\"size\":%lld,\"mtime\":%lld}",(long long)c->info.st_size,(long long)c->info.st_mtime);
    }
    fputc(']',f);
  }
  fprintf(f,",\"status_version\":%llu,\"sent_elapsed_ms\":%.3f,\"completed_elapsed_ms\":%.3f,\"sent_unix_ms\":%.3f,\"completed_unix_ms\":%.3f}\n",status_version,command_sent_ms,completed_ms,command_sent_unix_ms,completed_unix_ms);fclose(f);rename(temp,path);
}
static int snapshot(const char *dir,const char *state,const char *session,const char *pkg,
 unsigned pid,unsigned long long start,struct stream *s,int capturing,const char *message,const char *owner) {
  char path[4096],temp[4096];snprintf(path,sizeof(path),"%s/status.json",dir);snprintf(temp,sizeof(temp),"%s/status.tmp",dir);
  FILE *f=fopen(temp,"w");if(!f)return 0;
  fprintf(f,"{\"state\":");json_string(f,state);fprintf(f,",\"session\":");json_string(f,session);
  fprintf(f,",\"package\":");json_string(f,pkg);fprintf(f,",\"pid\":%u,\"start_time\":\"%llu\",\"owner\":",pid,start);json_string(f,owner);
  fprintf(f,",\"port\":%u",selected_port);
  fprintf(f,",\"instance\":");json_string(f,controller_instance);
  fprintf(f,",\"version\":%llu,\"updated_elapsed_ms\":%.0f",++status_version,boot_ms());
  fprintf(f,",\"updated_at\":%lld,\"capturing\":%s,\"client\":",(long long)time(NULL),capturing?"true":"false");json_string(f,s->client);
  fprintf(f,",\"message\":");json_string(f,message);fprintf(f,",\"windows\":");
  if(s->windows_known)fprintf(f,"%u",s->windows);else fprintf(f,"null");
  fprintf(f,",\"apis\":[");for(size_t i=0;i<s->api_count;i++) {
    struct api_status *a=&s->apis[i];if(i)fputc(',',f);
    fprintf(f,"{\"driver\":%u,\"name\":",a->driver);json_string(f,api_name(a->driver));
    fprintf(f,",\"presenting\":%s,\"supported\":%s,\"supportMessage\":",a->presenting?"true":"false",a->supported?"true":"false");json_string(f,a->message);fputc('}',f);
  } fprintf(f,"]}\n");int failed=ferror(f);if(fclose(f))failed=1;return !failed&&!rename(temp,path);
}
static int lease_alive(const char *file,const char *session) {
  FILE *f=fopen(file,"r");if(!f)return 0;char value[128]={0};fgets(value,sizeof(value),f);double renewed=0;int monotonic=fscanf(f,"%lf",&renewed)==1;fclose(f);
  value[strcspn(value,"\r\n")]=0;struct stat st;
  if(monotonic) return !strcmp(value,session)&&boot_ms()>=renewed&&boot_ms()-renewed<15000;
  // Compatibility with old API 4 clients; new clients always include BOOTTIME.
  return !strcmp(value,session)&&!stat(file,&st)&&time(NULL)-st.st_mtime<15&&time(NULL)>=st.st_mtime;
}
static int connection_main(int argc,char **argv) {
  if(argc!=10) return 2;
  const char *dir=argv[1],*pkg=argv[5],*session=argv[6],*lease=argv[8];
  unsigned port=(unsigned)strtoul(argv[2],NULL,10),pid=(unsigned)strtoul(argv[3],NULL,10);
  selected_port=port;
  unsigned long long start=strtoull(argv[4],NULL,10); int force=atoi(argv[7]);
  if(!identity(pid,start,pkg))return 1;
  signal(SIGPIPE,SIG_IGN);signal(SIGTERM,stop_signal);signal(SIGINT,stop_signal);
  char file[4096];snprintf(file,sizeof(file),"%s/lifetime.lock",dir);
  int lock=open(file,O_CREAT|O_WRONLY,0600);if(lock<0||flock(lock,LOCK_EX|LOCK_NB))return 1;
  snprintf(file,sizeof(file),"%s/worker.pid.tmp",dir);FILE *pf=fopen(file,"w");if(!pf)return 1;
  int written=fprintf(pf,"%u %llu\n",(unsigned)getpid(),proc_start((unsigned)getpid()));
  if(fclose(pf)||written<=0)return 1;
  char pid_path[4096];snprintf(pid_path,sizeof(pid_path),"%s/worker.pid",dir);if(rename(file,pid_path))return 1;
  struct stream s={0};char path[PATH_LIMIT]={0};unsigned remaining_frames=0; uint64_t capture_after=0; int fd=-1,capturing=0,release=0,lease_seen=0;char pending[128]={0};
  const char *state="connecting",*message="正在连接",*release_reason=NULL;double deadline=now_ms()+30000,last_publish=0,capture_end=0;
  const char *owner=*lease?"overlay":"manual";
  snprintf(controller_instance,sizeof(controller_instance),"%u-%llu",(unsigned)getpid(),proc_start((unsigned)getpid()));
  int events=inotify_init1(IN_NONBLOCK|IN_CLOEXEC);
  if(events>=0)inotify_add_watch(events,dir,IN_MOVED_TO|IN_CLOSE_WRITE);
  if(!snapshot(dir,state,session,pkg,pid,start,&s,0,message,owner)){message="无法发布连接状态";goto done;}
  fd=socket(AF_UNIX,SOCK_STREAM,0);struct sockaddr_un addr={0};addr.sun_family=AF_UNIX;
  snprintf(addr.sun_path+1,sizeof(addr.sun_path)-1,"renderdoc_%u",port);
  if(fd<0){message="无法创建 socket";goto done;}
  int flags=fcntl(fd,F_GETFL,0);if(flags<0||fcntl(fd,F_SETFL,flags|O_NONBLOCK)){message="无法设置连接超时";goto done;}
  int connected=connect(fd,(struct sockaddr*)&addr,(socklen_t)(offsetof(struct sockaddr_un,sun_path)+1+strlen(addr.sun_path+1)));
  if(connected && errno!=EINPROGRESS){message="连接失败或服务器队列已满";goto done;}
  if(connected) {
    double connect_end=now_ms()+5000;int ready=0;struct pollfd out={fd,POLLOUT,0};
    while(!stopping&&now_ms()<connect_end){ready=poll(&out,1,100);if(ready>0)break;if(ready<0&&errno!=EINTR)break;}
    int error=0;socklen_t length=sizeof(error);
    if(stopping||ready<=0||getsockopt(fd,SOL_SOCKET,SO_ERROR,&error,&length)||error){message="连接超时或失败";goto done;}
  }
  if(fcntl(fd,F_SETFL,flags)){message="无法恢复 socket 模式";goto done;}
  struct timeval send_timeout={2,0};setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&send_timeout,sizeof(send_timeout));
  unsigned char hello[64]={0};put32(hello,2);put32(hello+8,9);put32(hello+12,8);memcpy(hello+16,"Parasite",8);hello[24]=(unsigned char)force;
  size_t sent=0;while(sent<64) {ssize_t n=write(fd,hello+sent,64-sent);if(n<0&&errno==EINTR)continue;if(n<=0){message="握手发送失败";goto done;}sent+=(size_t)n;}
  while(!stopping) {
    if(!identity(pid,start,pkg)){message="目标进程已退出或身份变化";break;}
    if(s.handshake&&s.pid!=pid){message="握手 PID 不匹配";break;}
    int initial=strcmp(state,"connected")!=0;
    struct pollfd watches[2]={{fd,POLLIN,0},{events,POLLIN,0}};
    if(!s.len)poll(watches,events>=0?2:1,50);
    if(events>=0){char changes[4096];while(read(events,changes,sizeof(changes))>0){}}
    int r=receive(fd,&s,initial||!capturing,path,0);
    if(r<0){message=s.busy?"连接被其他客户端占用":"连接断开或协议消息无效";break;}
    if(!initial&&!capturing&&now_ms()-s.last_packet>10000){message=target_frozen(pid)?"目标进程被系统冻结，恢复前台后将重新连接":"目标控制连接无心跳，请重新连接";break;}
    if(initial) {
      if(now_ms()>deadline){message="初始同步超时";break;}
      if(s.handshake&&s.noop&&!s.len&&now_ms()-s.activity>750){state="connected";message="已连接";}
    }
    if(capturing&&path[0]) {
      struct stat captured_file;
      int validated=s.capture_time>=capture_after&&!stat(path,&captured_file)&&S_ISREG(captured_file.st_mode)&&captured_file.st_size>0&&(uint64_t)captured_file.st_size==s.capture_bytes;
      if(s.capture_time>=capture_after && !validated) {
        response(dir,pending,1,"捕获产物缺失、为空或大小不匹配","");capturing=0;pending[0]=0;release=1;message="捕获文件校验失败";
      } else if(s.capture_time>=capture_after) {
        if(completed_count<10) {
          snprintf(completed_captures[completed_count].path,PATH_LIMIT,"%s",path);
          completed_captures[completed_count++].info=captured_file;
        }
        if(--remaining_frames==0) {
        completed_ms=boot_ms();completed_unix_ms=unix_ms();
        capturing=0;message="捕获完成";
        // Publish completion before the final receipt. A new status read must never regress to busy.
        snapshot(dir,state,session,pkg,pid,start,&s,0,message,owner);last_publish=now_ms();
        response(dir,pending,0,"捕获完成",path);pending[0]=0;
        }
      }
      if(validated&&!strchr(path,'\n')) {
        char queue[4096],event[8192];snprintf(queue,sizeof(queue),"%s/../capture-events",dir);mkdir(queue,0700);
        snprintf(event,sizeof(event),"%s/%.0f-%u.event",queue,boot_ms(),remaining_frames);FILE *notify=fopen(event,"w");
        if(notify){fprintf(notify,"%s\n%s\n",pkg,path);fclose(notify);}
      }
      path[0]=0;
    }
    if(capturing&&now_ms()>=capture_end){response(dir,pending,1,"捕获超时，未重发，请检查状态","");capturing=0;pending[0]=0;message="捕获超时";release=1;}
    // Overlay lease renewal is independent of the serialized shell agent and capture wait.
    if(*lease) { if(lease_alive(lease,argv[9])) lease_seen=1; else if(lease_seen||now_ms()>deadline-15000) { release=1; if(!release_reason)release_reason="悬浮窗租约失效，连接已释放"; } }
    snprintf(file,sizeof(file),"%s/request",dir);FILE *q=fopen(file,"r");
    if(!q){DIR *requests=opendir(dir);struct dirent *entry;
      if(requests){while((entry=readdir(requests))) {size_t length=strlen(entry->d_name);
        if(length>8&&!strcmp(entry->d_name+length-8,".request")){snprintf(file,sizeof(file),"%s/%s",dir,entry->d_name);q=fopen(file,"r");if(q)break;}}
        closedir(requests);}}
    if(q){char id[128]={0},expected[128]={0},op[32]={0};unsigned value=0,budget=0;
      double submit_deadline=0;int fields=fscanf(q,"%127s %127s %31s %u %u %lf",id,expected,op,&value,&budget,&submit_deadline);fclose(q);unlink(file);
      if(fields>=3&&strspn(id,"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")==strlen(id)) {
        char existing[4096];snprintf(existing,sizeof(existing),"%s/%s.reply",dir,id);
        if(!access(existing,F_OK)||!strcmp(pending,id)) { /* idempotent: never resend */ }
        else if(fields==6&&boot_ms()>submit_deadline)response(dir,id,1,"提交已过期，未执行操作","");
        else if(strcmp(expected,session))response(dir,id,1,"会话已变化，请刷新状态","");
        else if(!strcmp(op,"release")){release=1;release_reason="主动断开，连接已释放";response(dir,id,0,capturing?"捕获完成后释放":"连接已释放","");}
        else if(capturing)response(dir,id,1,"捕获进行中，不能切换或重复截帧","");
        else if(target_frozen(pid))response(dir,id,1,"目标进程被系统冻结，请先恢复目标前台","");
        else if(initial)response(dir,id,1,"尚未完成连接同步","");
        else if(!strcmp(op,"cycle")) {
          if(!s.windows_known||s.windows<2)response(dir,id,1,"没有多个可轮换窗口","");
          else if(send_block(fd,12,0)){message="切换发送失败";break;}
          else {message="切换命令已发送";response(dir,id,0,message,"");}
        } else if(!strcmp(op,"trigger")&&s.len)response(dir,id,1,"仍在同步捕获通知，请稍后操作","");
        else if(!strcmp(op,"trigger")&&fields>=5&&value>=1&&value<=10&&budget>=1&&budget<=600) {
          int supported=0;for(size_t i=0;i<s.api_count;i++)if(s.apis[i].supported&&s.apis[i].presenting)supported=1;
          if(!s.windows_known||!s.windows||!supported)response(dir,id,1,"等待可捕获窗口和受支持的 Presenting API","");
          else if(send_block(fd,6,value)){message="捕获命令发送失败";break;}
          else {command_sent_ms=boot_ms();command_sent_unix_ms=unix_ms();completed_ms=0;completed_unix_ms=0;completed_count=0;completed_package=pkg;capturing=1;last_publish=0;remaining_frames=value;capture_after=(uint64_t)time(NULL);snprintf(pending,sizeof(pending),"%s",id);capture_end=now_ms()+budget*1000;message="正在截帧";
            char receipt[4096];snprintf(receipt,sizeof(receipt),"%s/%s.sent",dir,id);FILE *f=fopen(receipt,"w");
            if(f){fprintf(f,"{\"request_id\":\"%s\",\"sent_elapsed_ms\":%.3f,\"message\":\"命令已发送\"}\n",id,command_sent_ms);fclose(f);}}
        } else response(dir,id,1,"无效控制请求","");
      }
    }
    if(now_ms()-last_publish>50){if(!snapshot(dir,state,session,pkg,pid,start,&s,capturing,message,owner)&&!capturing){message="无法发布连接状态";break;}last_publish=now_ms();}
    if(release&&!capturing){if(release_reason)message=release_reason;break;}
  }
done:
  if(stopping)message="控制服务已停止";
  if(pending[0])response(dir,pending,1,"连接中断，捕获结果未确认；未重发","");
  if(fd>=0)close(fd);
  state=s.busy?"busy":"disconnected";s.api_count=0;s.windows_known=0;
  snapshot(dir,state,session,pkg,pid,start,&s,0,message,owner);
  if(events>=0)close(events);
  free(s.data);free(s.known);snprintf(file,sizeof(file),"%s/worker.pid",dir);unlink(file);close(lock);return 0;
}
#include "rdoc_realtime.c"
int main(int argc,char **argv) {
  if(argc>1&&!strcmp(argv[1],"--serve"))return realtime_main(argc,argv);
  if(argc>1&&!strcmp(argv[1],"--call"))return realtime_call(argc,argv);
  if(argc>1&&!strcmp(argv[1],"--log-stream"))return runtime_log_main(argc,argv);
  return connection_main(argc,argv);
}
