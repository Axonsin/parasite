/* API 4 realtime broker. Included by rdoc_control.c so the tested protocol
 * parser is shared. No shell work runs in this event loop. The only child is
 * the persistent socket controller. Journal files are root-owned and retained
 * across restarts: a submitted capture is never replayed.
 */
#include <ctype.h>
#include <math.h>

static int safe_id(const char *s) {
  return *s && strlen(s) < 100 &&
         strspn(s, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456"
                   "789-") == strlen(s);
}
static int regular_read(const char *path, char *buf, size_t capacity) {
  int f = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
  struct stat st;
  if (f < 0)
    return 0;
  if (fstat(f, &st) || !S_ISREG(st.st_mode) ||
      (size_t)st.st_size >= capacity) {
    close(f);
    return 0;
  }
  ssize_t n = read(f, buf, capacity - 1);
  close(f);
  if (n < 0)
    return 0;
  buf[n] = 0;
  return 1;
}
static void strip_line(char *s) { s[strcspn(s, "\r\n")] = 0; }
static void uuid_value(char *value, size_t size) {
  if (!regular_read("/proc/sys/kernel/random/uuid", value, size))
    snprintf(value, size, "%u-%.0f", (unsigned)getpid(), boot_ms());
  strip_line(value);
}
static int atomic_text(const char *path, const char *body,
                       const char *owner_file) {
  char tmp[8192];
  snprintf(tmp, sizeof(tmp), "%s.tmp.%u", path, (unsigned)getpid());
  int fd =
      open(tmp, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0600);
  if (fd < 0)
    return 0;
  if (owner_file) {
    struct stat st;
    char context[1024];
    if (!stat(owner_file, &st))
      fchown(fd, st.st_uid, st.st_gid);
    ssize_t n =
        getxattr(owner_file, "security.selinux", context, sizeof(context));
    if (n > 0)
      fsetxattr(fd, "security.selinux", context, (size_t)n, 0);
  }
  size_t length = strlen(body), at = 0;
  while (at < length) {
    ssize_t n = write(fd, body + at, length - at);
    if (n < 0 && errno == EINTR)
      continue;
    if (n <= 0)
      break;
    at += (size_t)n;
  }
  int good = at == length;
  if (close(fd))
    good = 0;
  if (good && !rename(tmp, path))
    return 1;
  unlink(tmp);
  return 0;
}
static char *json_message(int code, const char *msg, const char *instance) {
  char *result = NULL;
  size_t len = 0;
  FILE *f = open_memstream(&result, &len);
  if (!f)
    return NULL;
  fprintf(f, "{\"code\":%d,\"instance\":", code);
  json_string(f, instance);
  fprintf(f, ",\"message\":");
  json_string(f, msg);
  fprintf(f, "}\n");
  fclose(f);
  return result;
}
static time_t log_clock(void) {
  const char *path = getenv("RDOC_LOG_CLOCK_FILE");
  char value[64];
  if (path && regular_read(path, value, sizeof(value))) {
    char *end;
    long long epoch = strtoll(value, &end, 10);
    if (epoch > 0 && (*end == '\n' || *end == 0))
      return (time_t)epoch;
  }
  return time(NULL);
}
/* Daily logs live in the console app's media tree so the app and file managers
 * can read them without root (mirrors LOG_DIR in rdoc-logs.sh). RDOC_LOG_DIR
 * overrides the location for the regression harness. */
#define RDOC_LOG_DIR_DEFAULT \
  "/data/media/0/Android/media/com.rdcparasite.console/files/logs"
static void resolve_logdir(char *out, size_t size) {
  const char *override = getenv("RDOC_LOG_DIR");
  snprintf(out, size, "%s",
           override && *override ? override : RDOC_LOG_DIR_DEFAULT);
}
static void daily_line(const char *data, const char *kind, const char *line) {
  char dir[4096], path[8192], day[32], stamp[64];
  time_t current = log_clock();
  struct tm local;
  localtime_r(&current, &local);
  strftime(day, sizeof(day), "%Y-%m-%d", &local);
  strftime(stamp, sizeof(stamp), "%Y-%m-%d %H:%M:%S", &local);
  resolve_logdir(dir, sizeof(dir));
  if (mkdir(dir, 0755) == 0)
    chmod(dir, 0755); /* su sessions can run umask 0027 under the setgid media parent */
  snprintf(path, sizeof(path), "%s/%s-%s.log", dir, kind, day);
  int fd =
      open(path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0644);
  if (fd >= 0)
    fchmod(fd, 0644);
  if (fd < 0) {
    /* Storage-window fallback: keep the record in the legacy root-only dir
     * instead of dropping it. */
    snprintf(dir, sizeof(dir), "%s/logs", data);
    mkdir(dir, 0700);
    snprintf(path, sizeof(path), "%s/%s-%s.log", dir, kind, day);
    fd = open(path, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW | O_CLOEXEC,
              0600);
  }
  if (fd < 0)
    return;
  // A single O_APPEND write keeps concurrent records intact. Credentials never
  // enter this API.
  emit(fd, "[%s] %s\n", stamp, line);
  close(fd);
}
static int runtime_log_main(int argc, char **argv) {
  if (argc != 3)
    return 2;
  char lockpath[4096];
  snprintf(lockpath, sizeof(lockpath), "%s/runtime-log.lock", argv[2]);
  int lock = open(lockpath, O_WRONLY | O_CREAT | O_CLOEXEC, 0600);
  if (lock < 0 || flock(lock, LOCK_EX | LOCK_NB))
    return 1;
  char *line = NULL;
  size_t size = 0;
  ssize_t n;
  while ((n = getline(&line, &size, stdin)) > 0) {
    strip_line(line);
    if (strstr(line, "ParasiteOverlay") &&
        (strstr(line, "button=") || strstr(line, "panel bounds=") ||
         strstr(line, "touch action=")))
      continue;
    if (strstr(line, "RenderDoc") || strstr(line, "rdoc") ||
        strstr(line, "Parasite") || strstr(line, "VKINJECT") ||
        strstr(line, "HANDLE-GUARD")) {
      if (!strstr(line, "parasite_token") && !strstr(line, "@token") &&
          !strstr(line, "Authorization"))
        daily_line(argv[2], "runtime", line);
    }
  }
  free(line);
  close(lock);
  return 0;
}
static void config_value(const char *data, const char *key, char *value,
                         size_t size) {
  char path[4096], line[4096];
  snprintf(path, sizeof(path), "%s/config.sh", data);
  FILE *f = fopen(path, "r");
  if (!f)
    return;
  while (fgets(line, sizeof(line), f)) {
    size_t length = strlen(key);
    if (strncmp(line, key, length) || line[length] != '=')
      continue;
    char *s = line + length + 1;
    strip_line(s);
    if (*s == '\'' || *s == '"') {
      char quote = *s++;
      char *end = strrchr(s, quote);
      if (end)
        *end = 0;
    }
    snprintf(value, size, "%s", s);
  }
  fclose(f);
}
static void selected_package(const char *data, char *pkg, size_t size) {
  pkg[0] = 0;
  config_value(data, "active_target", pkg, size);
  if (!*pkg) {
    config_value(data, "targets", pkg, size);
    char *space = strchr(pkg, ' ');
    if (space)
      *space = 0;
  }
}
struct socket_owner {
  unsigned port;
  unsigned long inode;
};
static int owns_socket(unsigned pid, unsigned long inode) {
  char folder[80], path[512], link[128], expected[128];
  snprintf(folder, sizeof(folder), "/proc/%u/fd", pid);
  snprintf(expected, sizeof(expected), "socket:[%lu]", inode);
  DIR *d = opendir(folder);
  if (!d)
    return 0;
  struct dirent *e;
  int found = 0;
  while ((e = readdir(d))) {
    if (e->d_name[0] == '.')
      continue;
    snprintf(path, sizeof(path), "%s/%s", folder, e->d_name);
    ssize_t n = readlink(path, link, sizeof(link) - 1);
    if (n < 0)
      continue;
    link[n] = 0;
    if (!strcmp(link, expected)) {
      found = 1;
      break;
    }
  }
  closedir(d);
  return found;
}
static char *realtime_candidates(const char *data, unsigned check_pid,
                                 unsigned long long check_start,
                                 unsigned check_port, int *verified) {
  struct socket_owner sockets[8];
  size_t count = 0;
  char line[1024], pkg[512];
  selected_package(data, pkg, sizeof(pkg));
  *verified = 0;
  FILE *table = fopen("/proc/net/unix", "r");
  if (table) {
    while (fgets(line, sizeof(line), table)) {
      unsigned flags, type, state, port;
      unsigned long inode;
      char name[256];
      if (sscanf(line, "%*s %*s %*s %x %x %x %lu %255s", &flags, &type, &state,
                 &inode, name) != 5)
        continue;
      if (flags == 0x10000 && type == 1 &&
          sscanf(name, "@renderdoc_%u", &port) == 1 && port >= 38920 &&
          port <= 38927 && count < 8)
        sockets[count++] = (struct socket_owner){port, inode};
    }
    fclose(table);
  }
  char *result = NULL;
  size_t length = 0;
  FILE *out = open_memstream(&result, &length);
  if (!out)
    return NULL;
  fprintf(out, "{\"candidates\":[");
  int comma = 0;
  DIR *proc = opendir("/proc");
  struct dirent *e;
  if (proc && *pkg && count)
    while ((e = readdir(proc))) {
      char *end;
      unsigned long pid = strtoul(e->d_name, &end, 10);
      if (!pid || *end)
        continue;
      unsigned long long start = proc_start((unsigned)pid);
      if (!identity((unsigned)pid, start, pkg))
        continue;
      char path[80], name[4096] = {0};
      snprintf(path, sizeof(path), "/proc/%lu/cmdline", pid);
      int fd = open(path, O_RDONLY | O_CLOEXEC);
      if (fd < 0)
        continue;
      ssize_t n = read(fd, name, sizeof(name) - 1);
      close(fd);
      if (n <= 0)
        continue;
      for (size_t i = 0; i < count; i++) {
        if (!owns_socket((unsigned)pid, sockets[i].inode) ||
            proc_start((unsigned)pid) != start)
          continue;
        if (check_pid == pid && check_start == start &&
            check_port == sockets[i].port)
          *verified = 1;
        fprintf(
            out,
            "%s{\"pid\":%lu,\"start_time\":\"%llu\",\"port\":%u,\"process\":",
            comma ? "," : "", pid, start, sockets[i].port);
        json_string(out, name);
        fprintf(out, ",\"package\":");
        json_string(out, pkg);
        fprintf(out, ",\"frozen\":%s", target_frozen((unsigned)pid) ? "true" : "false");
        fputc('}', out);
        comma = 1;
      }
    }
  if (proc)
    closedir(proc);
  fprintf(out, "]}\n");
  fclose(out);
  return result;
}
static int recorded_worker_alive(const char *target) {
  // Test builds have a different executable path. Validate the actual
  // executable as well as start time.
  char path[4096], record[128], command[4096], self[4096], exe[4096];
  unsigned pid = 0;
  unsigned long long start = 0;
  snprintf(path, sizeof(path), "%s/worker.pid", target);
  if (!regular_read(path, record, sizeof(record)))
    return 0;
  if (sscanf(record, "%u %llu", &pid, &start) != 2 || proc_start(pid) != start)
    return 0;
  snprintf(path, sizeof(path), "/proc/%u/exe", pid);
  ssize_t n = readlink(path, exe, sizeof(exe) - 1),
          m = readlink("/proc/self/exe", self, sizeof(self) - 1);
  if (n < 0 || m < 0)
    return 0;
  exe[n] = 0;
  self[m] = 0;
  snprintf(path, sizeof(path), "/proc/%u/cmdline", pid);
  int fd = open(path, O_RDONLY);
  if (fd < 0)
    return 0;
  n = read(fd, command, sizeof(command) - 1);
  close(fd);
  return n > 0 && !strcmp(exe, self) && proc_start(pid) == start;
}
struct realtime_job {
  int used, connect, sent, release, transient;
  char id[128], token[256], folder[4096], owner[4096];
  double end;
};
struct realtime_server {
  const char *data, *module, *app;
  char target[4096], journal[4096], root[4096], instance[128];
  char last_connection[1024];
  struct realtime_job jobs[64];
  pid_t child;
  pid_t log_child;
  int log_pipe;
};
static void control_log(struct realtime_server *b, const char *line) {
  if (b->log_pipe < 0)
    return;
  char event[2048];
  int n = snprintf(event, sizeof(event), "%.2000s\n", line);
  (void)write(b->log_pipe, event, (size_t)n);
}
static void journal_path(struct realtime_server *b, const char *id,
                         const char *suffix, char *path, size_t size) {
  snprintf(path, size, "%s/%s.%s", b->journal, id, suffix);
}
static void rt_finish(struct realtime_server *b, struct realtime_job *job,
                      int code, const char *body) {
  char *reply = NULL;
  size_t length = 0;
  FILE *out = open_memstream(&reply, &length);
  if (!out)
    return;
  fprintf(out, "%s\n@protocol=4\n@request=%s\n%d\n%s", job->token, job->id,
          code, body);
  fclose(out);
  char path[8192];
  journal_path(b, job->id, "res", path, sizeof(path));
  // Keep the pending journal on write failure; restart returns unknown instead
  // of executing twice.
  if (job->transient || atomic_text(path, reply, NULL)) {
    snprintf(path, sizeof(path), "%s/%s.res", job->folder, job->id);
    atomic_text(path, reply, job->owner);
    job->used = 0;
  }
  if (!job->transient) {
    char event[2048];
    snprintf(event, sizeof(event), "request=%s result=%d %.1800s", job->id,
             code, body);
    strip_line(event);
    control_log(b, event);
  }
  free(reply);
}
static void rt_error(struct realtime_server *b, struct realtime_job *job,
                     int code, const char *msg) {
  char *body = json_message(code, msg, b->instance);
  if (body) {
    rt_finish(b, job, code, body);
    free(body);
  }
}
static char *rt_snapshot(struct realtime_server *b) {
  char path[8192];
  snprintf(path, sizeof(path), "%s/status.json", b->target);
  char *body = calloc(1, 65536);
  if (!body)
    return NULL;
  if (regular_read(path, body, 65536)) {
    if (recorded_worker_alive(b->target) ||
        strstr(body, "\"state\":\"busy\"") ||
        strstr(body, "\"state\":\"disconnected\"")) {
      char *pid_field = strstr(body, "\"pid\":");
      unsigned pid = pid_field ? (unsigned)strtoul(pid_field + 6, NULL, 10) : 0;
      char *end = strrchr(body, '}');
      if (end && end - body < 65480)
        snprintf(end, 65536 - (size_t)(end - body), ",\"target_frozen\":%s}\n", pid && target_frozen(pid) ? "true" : "false");
      return body;
    }
  }
  snprintf(body, 65536,
           "{\"state\":\"disconnected\",\"session\":\"\",\"capturing\":false,"
           "\"apis\":[],\"windows\":null,\"instance\":\"%s\",\"message\":"
           "\"控制器未运行，请重新连接\"}\n",
           b->instance);
  return body;
}
static char *tail_runtime(const char *data, int lines) {
  char dir[4096], path[8192], day[32];
  time_t now = log_clock();
  struct tm local;
  localtime_r(&now, &local);
  strftime(day, sizeof(day), "%Y-%m-%d", &local);
  resolve_logdir(dir, sizeof(dir));
  snprintf(path, sizeof(path), "%s/runtime-%s.log", dir, day);
  int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
  if (fd < 0) {
    /* Storage-window fallback: same file in the legacy root-only dir. */
    snprintf(path, sizeof(path), "%s/logs/runtime-%s.log", data, day);
    fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
  }
  char *body = calloc(1, 262145);
  if (!body)
    return NULL;
  if (fd < 0)
    return body;
  off_t size = lseek(fd, 0, SEEK_END),
        offset = size > 262144 ? size - 262144 : 0;
  lseek(fd, offset, SEEK_SET);
  ssize_t n = read(fd, body, 262144);
  close(fd);
  if (n < 0) {
    body[0] = 0;
    return body;
  }
  body[n] = 0;
  int found = 0;
  ssize_t start = n;
  while (start > 0) {
    --start;
    if (body[start] == '\n' && start < n - 1 && ++found >= lines) {
      ++start;
      break;
    }
  }
  if (offset && start == 0) {
    char *newline = strchr(body, '\n');
    if (newline)
      start = newline - body + 1;
  }
  memmove(body, body + start, (size_t)(n - start) + 1);
  return body;
}
static int realtime_admission(struct realtime_server *b) {
  char path[4096];
  snprintf(path, sizeof(path), "%s/stopping", b->data);
  if (!access(path, F_OK))
    return -1;
  snprintf(path, sizeof(path), "%s/operation.lock", b->data);
  int fd = open(path, O_WRONLY | O_CREAT | O_CLOEXEC, 0600);
  if (fd < 0)
    return -1;
  if (flock(fd, LOCK_EX | LOCK_NB)) {
    close(fd);
    return -1;
  }
  return fd;
}
static void rt_request(struct realtime_server *b, const char *folder,
                       const char *name, const char *auth) {
  // scan_requests() only filters the .req suffix; this bound must precede the
  // memcpy because safe_id() runs after the bytes are already inside id[128].
  size_t n = strlen(name);
  if (n < 5 || strcmp(name + n - 4, ".req") || n - 4 >= 100)
    return;
  char id[128] = {0}, path[8192], data[8192], want[256];
  memcpy(id, name, n - 4);
  if (!safe_id(id))
    return;
  snprintf(path, sizeof(path), "%s/%s", folder, name);
  if (!regular_read(path, data, sizeof(data)))
    return;
  if (!regular_read(auth, want, sizeof(want)))
    return;
  strip_line(want);
  char *save = NULL, *token = strtok_r(data, "\n", &save),
       *protocol = strtok_r(NULL, "\n", &save),
       *request = strtok_r(NULL, "\n", &save),
       *expiry = strtok_r(NULL, "\n", &save),
       *instance = strtok_r(NULL, "\n", &save);
  if (!token || !*want || strcmp(token, want) || !protocol ||
      strcmp(protocol, "@protocol=4") || !request ||
      strncmp(request, "@request=", 9) || strcmp(request + 9, id) || !expiry ||
      strncmp(expiry, "@deadline=", 10) || !instance ||
      strncmp(instance, "@instance=", 10)) {
    unlink(path);
    return;
  }
  double deadline = strtod(expiry + 10, NULL);
  char expected[128];
  snprintf(expected, sizeof(expected), "%s", instance + 10);
  struct realtime_job value = {0};
  value.used = 1;
  snprintf(value.id, sizeof(value.id), "%s", id);
  snprintf(value.token, sizeof(value.token), "%s", token);
  snprintf(value.folder, sizeof(value.folder), "%s", folder);
  snprintf(value.owner, sizeof(value.owner), "%s", auth);
  char *args[10] = {0};
  int argc = 0;
  while (argc < 10 && (args[argc] = strtok_r(NULL, "\n", &save)))
    argc++;
  char cached[8192];
  journal_path(b, id, "res", cached, sizeof(cached));
  int read_only =
      !strcmp(args[0] ? args[0] : "", "status") ||
      !strcmp(args[0] ? args[0] : "", "log") ||
      (argc > 1 && !strcmp(args[0], "target") &&
       (!strcmp(args[1], "status") || !strcmp(args[1], "list") ||
        !strcmp(args[1], "query"))) ||
      (argc > 1 && !strcmp(args[0], "capture") &&
       (!strcmp(args[1], "index") || !strcmp(args[1], "sync-status")));
  value.transient = read_only;
  char *record = malloc(4 * 1024 * 1024);
  if (!record)
    return;
  if (!read_only && regular_read(cached, record, 4 * 1024 * 1024)) {
    snprintf(path, sizeof(path), "%s/%s.res", folder, id);
    atomic_text(path, record, auth);
    free(record);
    snprintf(path, sizeof(path), "%s/%s", folder, name);
    unlink(path);
    return;
  }
  free(record);
  journal_path(b, id, "pending", cached, sizeof(cached));
  if (!read_only && !access(cached, F_OK)) {
    for (size_t i = 0; i < 64; i++)
      if (b->jobs[i].used && !strcmp(b->jobs[i].id, id)) {
        unlink(path);
        return;
      }
    char finished[8192], body[65536];
    snprintf(finished, sizeof(finished), "%s/%s.reply", b->target, id);
    if (regular_read(finished, body, sizeof(body)))
      rt_finish(b, &value, strstr(body, "\"code\":0,") ? 0 : 1, body);
    else
      rt_error(b, &value, 1,
               "服务曾接受此请求，结果未确认；请查询状态，未重发操作");
    unlink(path);
    return;
  }
  if (!isfinite(deadline) || deadline < boot_ms() ||
      deadline > boot_ms() + 60000 || strcmp(expected, b->instance)) {
    rt_error(b, &value, 1, "请求已过期或控制服务已重启，未执行操作");
    unlink(path);
    return;
  }
  if (!argc) {
    rt_error(b, &value, 1, "缺少实时命令");
    unlink(path);
    return;
  }
  // Durable admission record precedes every side effect.
  if (!read_only && !atomic_text(cached, b->instance, NULL)) {
    rt_error(b, &value, 1, "无法登记请求，未执行操作");
    unlink(path);
    return;
  }
  unlink(path);
  if (!strcmp(args[0], "status")) {
    char *body = malloc(4 * 1024 * 1024);
    snprintf(path, sizeof(path), "%s/status-cache.json", b->data);
    if (body && regular_read(path, body, 4 * 1024 * 1024)) {
      struct stat snapshot_file;
      char *end = strrchr(body, '}');
      if (end && !stat(path, &snapshot_file)) {
        *end = 0;
        char *fresh = NULL;
        if (asprintf(&fresh,
                     "%s,\"snapshot_updated_at\":%lld,\"snapshot_age_seconds\":"
                     "%lld}\n",
                     body, (long long)snapshot_file.st_mtime,
                     (long long)(time(NULL) > snapshot_file.st_mtime
                                     ? time(NULL) - snapshot_file.st_mtime
                                     : 0)) >= 0) {
          rt_finish(b, &value, 0, fresh);
          free(fresh);
        } else
          rt_error(b, &value, 3, "无法读取快照新鲜度");
      } else
        rt_error(b, &value, 3, "完整快照格式无效");
    } else
      rt_error(b, &value, 3, "完整快照正在初始化，请稍后刷新");
    free(body);
    return;
  }
  if (!strcmp(args[0], "capture") && argc > 1 &&
      !strcmp(args[1], "sync-start")) {
    char state_path[8192], state[2048];
    snprintf(state_path, sizeof(state_path), "%s/sync-state.json", b->data);
    if (regular_read(state_path, state, sizeof(state)) &&
        (strstr(state, "\"state\":\"queued\"") ||
         strstr(state, "\"state\":\"running\""))) {
      rt_finish(b, &value, 0, state);
      return;
    }
    snprintf(state, sizeof(state),
             "{\"state\":\"queued\",\"request_id\":\"%s\"}\n", id);
    atomic_text(state_path, state, NULL);
    snprintf(path, sizeof(path), "%s/sync-request", b->data);
    atomic_text(path, id, NULL);
    rt_finish(b, &value, 0, state);
    return;
  }
  if (!strcmp(args[0], "capture") && argc > 1 &&
      !strcmp(args[1], "sync-status")) {
    char body[2048];
    if (argc > 2) {
      if (!safe_id(args[2])) { rt_error(b, &value, 1, "无效同步请求 ID"); return; }
      snprintf(path, sizeof(path), "%s/sync-results/%s.json", b->data, args[2]);
      if (regular_read(path, body, sizeof(body))) { rt_finish(b, &value, 0, body); return; }
    }
    snprintf(path, sizeof(path), "%s/sync-state.json", b->data);
    if (regular_read(path, body, sizeof(body))) {
      if (argc > 2) {
        char expected_id[160];snprintf(expected_id, sizeof(expected_id), "\"request_id\":\"%s\"", args[2]);
        if (!strstr(body, expected_id)) { rt_error(b, &value, 2, "此同步任务结果未确认，请保留原请求 ID"); return; }
      }
      char progress[512], combined[3072];
      snprintf(path, sizeof(path), "%s/scan-progress.json", b->data);
      if (regular_read(path, progress, sizeof(progress))) {
        char *end = strrchr(body, '}');
        if (end)
          *end = 0;
        snprintf(combined, sizeof(combined), "%s,\"progress\":%s}\n", body,
                 progress);
        rt_finish(b, &value, 0, combined);
      } else
        rt_finish(b, &value, 0, body);
    } else
      rt_error(b, &value, 0, "尚未开始同步");
    return;
  }
  if (argc > 1 && !strcmp(args[0], "capture") && !strcmp(args[1], "index")) {
    char *body = malloc(4 * 1024 * 1024);
    snprintf(path, sizeof(path), "%s/captures-cache.json", b->data);
    if (body && regular_read(path, body, 4 * 1024 * 1024))
      rt_finish(b, &value, 0, body);
    else
      rt_error(b, &value, 3, "产物索引正在初始化");
    free(body);
    return;
  }
  if (!strcmp(args[0], "log")) {
    int lines = argc > 1 ? atoi(args[1]) : 300;
    if (lines < 1)
      lines = 1;
    if (lines > 2000)
      lines = 2000;
    char *body = tail_runtime(b->data, lines);
    if (body) {
      rt_finish(b, &value, 0, body);
      free(body);
    }
    return;
  }
  if (strcmp(args[0], "target") || argc < 2) {
    rt_error(b, &value, 1, "不支持的实时命令");
    return;
  }
  if (!strcmp(args[1], "status")) {
    char *body = rt_snapshot(b);
    if (body) {
      rt_finish(b, &value, 0, body);
      free(body);
    }
    return;
  }
  if (!strcmp(args[1], "query") && argc == 3 && safe_id(args[2])) {
    char *body = malloc(4 * 1024 * 1024);
    journal_path(b, args[2], "res", path, sizeof(path));
    if (body && regular_read(path, body, 4 * 1024 * 1024)) {
      char *p = body;
      for (int i = 0; i < 3 && p; i++) {
        p = strchr(p, '\n');
        if (p)
          p++;
      }
      if (p) {
        int code = atoi(p);
        p = strchr(p, '\n');
        if (p)
          rt_finish(b, &value, code, p + 1);
        else
          rt_error(b, &value, 1, "查询结果格式无效");
      } else
        rt_error(b, &value, 1, "查询结果格式无效");
    } else {
      snprintf(path, sizeof(path), "%s/%s.reply", b->target, args[2]);
      char reply[65536];
      if (regular_read(path, reply, sizeof(reply)))
        rt_finish(b, &value, strstr(reply, "\"code\":0,") ? 0 : 1, reply);
      else
        rt_error(b, &value, 2, "此请求仍未取得最终结果；未重发");
    }
    free(body);
    return;
  }
  if (!strcmp(args[1], "list")) {
    int verified = 0;
    char *body = realtime_candidates(b->data, 0, 0, 0, &verified);
    if (body) {
      rt_finish(b, &value, 0, body);
      free(body);
    }
    return;
  }
  struct realtime_job *job = NULL;
  for (size_t i = 0; i < 64; i++)
    if (!b->jobs[i].used) {
      job = &b->jobs[i];
      break;
    }
  if (!job) {
    rt_error(b, &value, 1, "实时请求过多，请稍后重新操作");
    return;
  }
  int admission = realtime_admission(b);
  if (admission < 0) {
    rt_error(b, &value, 1, "模块正在部署或整理产物，请稍后重新操作");
    return;
  }
  if (!strcmp(args[1], "connect") && argc >= 5) {
    unsigned pid = (unsigned)strtoul(args[2], NULL, 10),
             port = (unsigned)strtoul(args[4], NULL, 10);
    unsigned long long start = strtoull(args[3], NULL, 10);
    int verified = 0;
    char *list = realtime_candidates(b->data, pid, start, port, &verified);
    free(list);
    const char *owner = argc > 5 ? args[5] : "manual",
               *force = argc > 6 ? args[6] : "0";
    if (!verified || !safe_id(owner) ||
        (strcmp(force, "0") && strcmp(force, "1"))) {
      close(admission);
      rt_error(b, &value, 1, "进程或 socket 身份已变化，请重新选择");
      return;
    }
    if (target_frozen(pid)) {
      close(admission);
      rt_error(b, &value, 1, "目标进程被系统冻结，请先恢复目标前台");
      return;
    }
    if (recorded_worker_alive(b->target)) {
      close(admission);
      rt_error(b, &value, 1, "模块已有连接，请先断开；截帧期间不能切换");
      return;
    }
    // Do not launch until a previously reaped child is gone (worker.pid can
    // disappear just before exit).
    if (b->child > 0) {
      int status;
      if (waitpid(b->child, &status, WNOHANG) == 0) {
        close(admission);
        rt_error(b, &value, 1, "旧连接正在释放，请稍后重试");
        return;
      }
      b->child = 0;
    }
    char session[128], pkg[512], lease[4096], binary[4096];
    uuid_value(session, sizeof(session));
    selected_package(b->data, pkg, sizeof(pkg));
    lease[0] = 0;
    if (strcmp(owner, "manual"))
      snprintf(lease, sizeof(lease), "%s/parasite_target_lease", b->app);
    snprintf(binary, sizeof(binary), "%s/bin/rdoc-control", b->module);
    snprintf(path, sizeof(path), "%s/status.json", b->target);
    unlink(path);
    pid_t child = fork();
    if (child == 0) {
      close(admission);
      execl(binary, binary, b->target, args[4], args[2], args[3], pkg, session,
            force, lease, owner, (char *)NULL);
      _exit(127);
    }
    close(admission);
    if (child < 0) {
      rt_error(b, &value, 1, "无法启动控制器");
      return;
    }
    b->child = child;
    value.connect = 1;
    value.release = !strcmp(args[1], "release");
    value.end = boot_ms() + 35000;
    *job = value;
  } else if (argc >= 3 &&
             (!strcmp(args[1], "trigger") || !strcmp(args[1], "cycle") ||
              !strcmp(args[1], "release"))) {
    if (!safe_id(args[2]) || !recorded_worker_alive(b->target)) {
      close(admission);
      rt_error(b, &value, 1, "没有有效连接，请重新连接");
      return;
    }
    int frames = argc > 3 ? atoi(args[3]) : 1;
    char wait[32] = "90";
    config_value(b->data, "trigger_wait", wait, sizeof(wait));
    int budget = atoi(wait);
    if (budget < 1 || budget > 600)
      budget = 90;
    if (!strcmp(args[1], "trigger") && (frames < 1 || frames > 10)) {
      close(admission);
      rt_error(b, &value, 1, "截帧数量必须为 1..10");
      return;
    }
    char line[1024];
    snprintf(line, sizeof(line), "%s %s %s %d %d %.0f\n", id, args[2], args[1],
             frames, budget, deadline);
    snprintf(path, sizeof(path), "%s/%s.request", b->target, id);
    int submitted = atomic_text(path, line, NULL);
    close(admission);
    if (!submitted) {
      rt_error(b, &value, 1, "无法提交控制请求");
      return;
    }
    value.release = !strcmp(args[1], "release");
    value.end = boot_ms() + ((!strcmp(args[1], "trigger") || value.release)
                                 ? (budget + 5) * 1000
                                 : 5000);
    *job = value;
  } else {
    close(admission);
    rt_error(b, &value, 1, "无效实时控制请求");
    return;
  }
  char *accepted = json_message(0, "请求已受理", b->instance);
  if (accepted) {
    snprintf(path, sizeof(path), "%s/%s.accepted", folder, id);
    atomic_text(path, accepted, auth);
    free(accepted);
  }
}
static void scan_requests(struct realtime_server *b, const char *folder,
                          const char *auth) {
  DIR *d = opendir(folder);
  if (!d)
    return;
  struct dirent *entry;
  // Bound the work per cycle so a flood of status requests cannot starve socket
  // replies.
  unsigned count = 0;
  while ((entry = readdir(d))) {
    size_t length = strlen(entry->d_name);
    if (length < 5 || strcmp(entry->d_name + length - 4, ".req"))
      continue;
    rt_request(b, folder, entry->d_name, auth);
    if (++count >= 128)
      break;
  }
  closedir(d);
}
static void rt_poll_jobs(struct realtime_server *b) {
  for (size_t i = 0; i < 64; i++) {
    struct realtime_job *job = &b->jobs[i];
    if (!job->used)
      continue;
    char path[8192], body[65536];
    if (!job->sent && !job->connect) {
      snprintf(path, sizeof(path), "%s/%s.sent", b->target, job->id);
      if (regular_read(path, body, sizeof(body))) {
        snprintf(path, sizeof(path), "%s/%s.sent", job->folder, job->id);
        atomic_text(path, body, job->owner);
        job->sent = 1;
        char line[256];
        snprintf(line, sizeof(line), "request=%s command sent", job->id);
        control_log(b, line);
      }
    }
    if (job->connect) {
      snprintf(path, sizeof(path), "%s/status.json", b->target);
      if (regular_read(path, body, sizeof(body))) {
        if (strstr(body, "\"state\":\"connected\"")) {
          rt_finish(b, job, 0, body);
          continue;
        }
        if (strstr(body, "\"state\":\"busy\"") ||
            strstr(body, "\"state\":\"disconnected\"")) {
          rt_finish(b, job, 1, body);
          continue;
        }
      }
    } else {
      snprintf(path, sizeof(path), "%s/%s.reply", b->target, job->id);
      if (regular_read(path, body, sizeof(body))) {
        if (job->release && boot_ms() < job->end &&
            recorded_worker_alive(b->target))
          continue;
        rt_finish(b, job, strstr(body, "\"code\":0,") ? 0 : 1, body);
        continue;
      }
    }
    if (boot_ms() > job->end)
      rt_error(b, job, 1, "操作结果未确认，请按原请求 ID 查询，未自动重发");
  }
}
static void rt_marker(struct realtime_server *b, const char *token) {
  char path[8192], body[1024];
  snprintf(path, sizeof(path), "%s/parasite_realtime_ready", b->app);
  snprintf(
      body, sizeof(body),
      "{\"api\":4,\"instance\":\"%s\",\"elapsed_ms\":%.0f,\"capabilities\":{"
      "\"realtime_control\":true,\"live_target_control\":true}}\n",
      b->instance, boot_ms());
  atomic_text(path, body, token);
  snprintf(path, sizeof(path), "%s/ready", b->root);
  atomic_text(path, body, NULL);
}
static int realtime_main(int argc, char **argv) {
  if (argc != 5)
    return 2;
  struct realtime_server b = {0};
  b.data = argv[2];
  b.module = argv[3];
  b.app = argv[4];
  b.log_pipe = -1;
  uuid_value(b.instance, sizeof(b.instance));
  mkdir(b.data, 0700);
  snprintf(b.target, sizeof(b.target), "%s/target-control", b.data);
  mkdir(b.target, 0700);
  snprintf(b.journal, sizeof(b.journal), "%s/realtime-journal", b.data);
  mkdir(b.journal, 0700);
  snprintf(b.root, sizeof(b.root), "%s/realtime-root", b.data);
  mkdir(b.root, 0700);
  char path[8192], token[4096], requests[4096], root_token[8192];
  snprintf(path, sizeof(path), "%s/realtime.lock", b.data);
  int lock = open(path, O_WRONLY | O_CREAT | O_CLOEXEC, 0600);
  if (lock < 0 || flock(lock, LOCK_EX | LOCK_NB))
    return 1;
  snprintf(path, sizeof(path), "%s/realtime.pid", b.data);
  char record[128];
  snprintf(record, sizeof(record), "%u %llu\n", (unsigned)getpid(),
           proc_start((unsigned)getpid()));
  if (!atomic_text(path, record, NULL))
    return 1;
  int log_fds[2];
  if (!pipe(log_fds)) {
    fcntl(log_fds[0], F_SETFD, FD_CLOEXEC);
    fcntl(log_fds[1], F_SETFD, FD_CLOEXEC);
    b.log_child = fork();
    if (!b.log_child) {
      close(log_fds[1]);
      close(lock);
      FILE *input = fdopen(log_fds[0], "r");
      char line[2048];
      if (input) {
        while (fgets(line, sizeof(line), input)) {
          strip_line(line);
          daily_line(b.data, "control", line);
        }
        fclose(input);
      }
      _exit(0);
    }
    close(log_fds[0]);
    if (b.log_child > 0) {
      b.log_pipe = log_fds[1];
      fcntl(b.log_pipe, F_SETFL, O_NONBLOCK);
    } else
      close(log_fds[1]);
  }
  snprintf(root_token, sizeof(root_token), "%s/token", b.root);
  char secret[128];
  uuid_value(secret, sizeof(secret));
  atomic_text(root_token, secret, NULL);
  snprintf(token, sizeof(token), "%s/parasite_token", b.app);
  snprintf(requests, sizeof(requests), "%s/parasite_realtime", b.app);
  signal(SIGTERM, stop_signal);
  signal(SIGINT, stop_signal);
  signal(SIGPIPE, SIG_IGN);
  int events = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
  if (events < 0)
    return 1;
  inotify_add_watch(events, b.root, IN_MOVED_TO | IN_CLOSE_WRITE);
  inotify_add_watch(events, b.target, IN_MOVED_TO | IN_CLOSE_WRITE);
  int app_watch = -1;
  double last_marker = 0;
  while (!stopping) {
    if (app_watch < 0)
      app_watch = inotify_add_watch(
          events, requests, IN_MOVED_TO | IN_CLOSE_WRITE | IN_DELETE_SELF);
    if (boot_ms() - last_marker >= 1000) {
      rt_marker(&b, token);
      char *snapshot_body = rt_snapshot(&b);
      if (snapshot_body) {
        char state[80] = {0}, message[512] = {0}, session[160] = {0};
        const char *keys[] = {"\"state\":\"", "\"message\":\"",
                              "\"session\":\""};
        char *outputs[] = {state, message, session};
        size_t capacities[] = {sizeof(state), sizeof(message), sizeof(session)};
        for (int k = 0; k < 3; k++) {
          char *v = strstr(snapshot_body, keys[k]);
          if (v) {
            v += strlen(keys[k]);
            char *end = strchr(v, '"');
            if (end) {
              size_t n = (size_t)(end - v);
              if (n >= capacities[k])
                n = capacities[k] - 1;
              memcpy(outputs[k], v, n);
            }
          }
        }
        char event[1024];
        snprintf(event, sizeof(event), "session=%s state=%s reason=%s", session,
                 state, message);
        if (strcmp(event, b.last_connection)) {
          control_log(&b, event);
          snprintf(b.last_connection, sizeof(b.last_connection), "%s", event);
        }
        free(snapshot_body);
      }
      last_marker = boot_ms();
    }
    scan_requests(&b, requests, token);
    scan_requests(&b, b.root, root_token);
    rt_poll_jobs(&b);
    int status;
    if (b.child > 0 && waitpid(b.child, &status, WNOHANG) == b.child)
      b.child = 0;
    struct pollfd p = {events, POLLIN, 0};
    poll(&p, 1, 20);
    char changes[8192];
    while (read(events, changes, sizeof(changes)) > 0) {
    }
  }
  if (b.child > 0) {
    kill(b.child, SIGTERM);
    waitpid(b.child, NULL, 0);
  }
  for (size_t i = 0; i < 64; i++)
    if (b.jobs[i].used)
      rt_error(&b, &b.jobs[i], 1, "控制服务已停止，结果未确认；未重发");
  snprintf(path, sizeof(path), "%s/realtime.pid", b.data);
  unlink(path);
  snprintf(path, sizeof(path), "%s/parasite_realtime_ready", b.app);
  unlink(path);
  snprintf(path, sizeof(path), "%s/ready", b.root);
  unlink(path);
  close(events);
  close(lock);
  if (b.log_pipe >= 0)
    close(b.log_pipe);
  if (b.log_child > 0)
    waitpid(b.log_child, NULL, 0);
  return 0;
}
static int realtime_call(int argc, char **argv) {
  if (argc < 4)
    return 2;
  char folder[4096], path[8192], marker[2048], token[256], id[128],
      instance[128] = {0};
  snprintf(folder, sizeof(folder), "%s/realtime-root", argv[2]);
  snprintf(path, sizeof(path), "%s/ready", folder);
  if (!regular_read(path, marker, sizeof(marker)))
    return 1;
  char *at = strstr(marker, "\"instance\":\"");
  if (!at)
    return 1;
  at += 12;
  char *end = strchr(at, '"');
  if (!end || (size_t)(end - at) >= sizeof(instance))
    return 1;
  memcpy(instance, at, (size_t)(end - at));
  snprintf(path, sizeof(path), "%s/token", folder);
  if (!regular_read(path, token, sizeof(token)))
    return 1;
  strip_line(token);
  const char *provided = getenv("RDOC_REQUEST_ID");
  if (provided && safe_id(provided))
    snprintf(id, sizeof(id), "%s", provided);
  else
    uuid_value(id, sizeof(id));
  char *body = NULL;
  size_t length = 0;
  FILE *out = open_memstream(&body, &length);
  if (!out)
    return 1;
  fprintf(out, "%s\n@protocol=4\n@request=%s\n@deadline=%.0f\n@instance=%s\n",
          token, id, boot_ms() + 5000, instance);
  for (int i = 3; i < argc; i++) {
    if (strchr(argv[i], '\n')) {
      fclose(out);
      free(body);
      return 1;
    }
    fprintf(out, "%s\n", argv[i]);
  }
  fclose(out);
  snprintf(path, sizeof(path), "%s/%s.req", folder, id);
  int submitted = atomic_text(path, body, NULL);
  free(body);
  if (!submitted)
    return 1;
  double deadline = boot_ms() + 650000;
  char *reply = malloc(524288);
  if (!reply)
    return 1;
  snprintf(path, sizeof(path), "%s/%s.res", folder, id);
  while (boot_ms() < deadline) {
    if (regular_read(path, reply, 524288)) {
      char *p = reply;
      for (int i = 0; i < 3; i++) {
        p = strchr(p, '\n');
        if (!p) {
          free(reply);
          return 1;
        }
        p++;
      }
      int code = atoi(p);
      p = strchr(p, '\n');
      if (p)
        fputs(p + 1, stdout);
      free(reply);
      return code;
    }
    struct timespec pause = {0, 10000000};
    nanosleep(&pause, NULL);
  }
  free(reply);
  fputs("实时操作结果未确认，未重发\n", stderr);
  return 1;
}
