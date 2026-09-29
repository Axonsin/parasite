// rdoc-trigger - ask the RenderDoc capture layer inside a running Android app for a capture.
//
// Why this exists: renderdoc's target control is reachable from a PC through
//   adb forward tcp:<port> localabstract:renderdoc_<port>
// On Android the layer does NOT listen on TCP - android_network.cpp uses an abstract unix socket
// named "renderdoc_<port>" (the port the layer logs as "Listening for target control on N").
// That leaves nothing on the device to talk to it (no python, and nc cannot open an abstract
// socket), so this is the on-device half of the PC's capture_nte.py.
//
// Wire format (renderdoc's stream serialiser, streaming mode):
//   u32 chunkID | u32 length (unused/0 while streaming) | payload...
//   handshake:      u32 protocol version (9 for renderdoc 1.46), u32 nameLen + name, u8 kick
//   triggercapture: u32 numFrames
// Two rules that are easy to get wrong, and the reason this file is commented this heavily:
//   1. EndChunk() aligns the stream to a 64 byte boundary (ChunkAlignment) on both sides, so every
//      chunk has to start at a multiple of 64 bytes from the connection start - pad each chunk.
//   2. The layer's handshake reader reads *everything* already buffered in the socket
//      opportunistically, and that buffer dies with the reader. Sending the trigger in the same
//      write as the handshake therefore loses it - the handshake reply has to be read first.
// The reply is a stream of 64 byte blocks: 2 handshake, 3 busy, 4 newcapture, 5 apiuse,
// 11 capture progress, 13 capturable window count, 1 noop.
//
// build (NDK r16b): cmake -S module/src -B <builddir> -DCMAKE_TOOLCHAIN_FILE=$ANDROID_NDK/build/cmake/android.toolchain.cmake
//                   -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-23 && cmake --build <builddir>
// The built binary is checked in at bin/rdoc-trigger so installing the module needs no build.
//
// usage: rdoc-trigger [-p port] [-n frames] [-w seconds]
//        prints "CAPTURE <path>" and exits 0 once a capture lands, 1 on failure.

#include <errno.h>
#include <poll.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

enum
{
  PKT_NOOP = 1,
  PKT_HANDSHAKE = 2,
  PKT_BUSY = 3,
  PKT_NEWCAPTURE = 4,
  PKT_TRIGGER = 6
};
static const unsigned PROTOCOL_VERSION = 9;
static const unsigned CHUNK_ALIGNMENT = 64;   // renderdoc's ChunkAlignment
static const char CLIENT_NAME[] = "ksu!";     // any non-empty name; the PC shows it as the client

// static bionic in this NDK does not export the stdout/stderr FILE globals, so go through write()
static void emit(int fd, const char *fmt, ...)
{
  char line[1024];
  va_list args;
  int n;

  va_start(args, fmt);
  n = vsnprintf(line, sizeof(line), fmt, args);
  va_end(args);

  if(n > 0)
    write(fd, line, (size_t)(n < (int)sizeof(line) ? n : (int)sizeof(line) - 1));
}
#define outf(...) emit(1, __VA_ARGS__)
#define errf(...) emit(2, __VA_ARGS__)

static double now_ms(void)
{
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1000.0 + ts.tv_nsec / 1000000.0;
}

static void put_u32(unsigned char *p, unsigned v)
{
  p[0] = (unsigned char)(v & 0xff);
  p[1] = (unsigned char)((v >> 8) & 0xff);
  p[2] = (unsigned char)((v >> 16) & 0xff);
  p[3] = (unsigned char)((v >> 24) & 0xff);
}

static unsigned get_u32(const unsigned char *p)
{
  return (unsigned)p[0] | ((unsigned)p[1] << 8) | ((unsigned)p[2] << 16) | ((unsigned)p[3] << 24);
}

static int connect_abstract(unsigned port)
{
  struct sockaddr_un addr;
  char name[64];
  int fd;

  snprintf(name, sizeof(name), "renderdoc_%u", port);

  fd = socket(AF_UNIX, SOCK_STREAM, 0);
  if(fd < 0)
    return -1;

  memset(&addr, 0, sizeof(addr));
  addr.sun_family = AF_UNIX;
  // abstract namespace: sun_path[0] stays NUL, the name follows
  memcpy(addr.sun_path + 1, name, strlen(name));

  socklen_t len = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + strlen(name));

  if(connect(fd, (struct sockaddr *)&addr, len) != 0)
  {
    errf("connect %s failed: %s\n", name, strerror(errno));
    close(fd);
    return -1;
  }

  return fd;
}

// A fresh target control connection is told about every capture the app already has, as a burst of
// NewCapture packets - so any ".rdc" seen before the trigger belongs to an earlier run and must not
// be reported as this trigger's result. Paths seen before the trigger are remembered here.
#define MAX_KNOWN 1024
#define MAX_PATH 512
static char known[MAX_KNOWN][MAX_PATH];
static int known_count = 0;

static int is_known(const char *p)
{
  int i;
  for(i = 0; i < known_count; i++)
    if(strcmp(known[i], p) == 0)
      return 1;
  return 0;
}

static void remember(const char *p)
{
  if(known_count >= MAX_KNOWN)
    return;
  snprintf(known[known_count], MAX_PATH, "%s", p);
  known_count++;
}

// the reply is a stream of chunks; a capture path is a raw string inside one of them, so it can be
// picked out of the byte stream directly without decoding every packet
static void scan_rdc(const unsigned char *buf, size_t len, char *out, size_t outsize,
                     int only_new)
{
  size_t i;

  for(i = 0; i + 4 <= len; i++)
  {
    const unsigned char *dot, *s;
    char path[MAX_PATH];
    size_t n;

    if(buf[i] != '.' || memcmp(buf + i, ".rdc", 4) != 0)
      continue;

    dot = buf + i;
    s = dot;
    while(s > buf && s[-1] >= 0x20 && s[-1] < 0x7f)
      s--;

    if(s == dot || *s != '/')
    {
      i += 3;
      continue;
    }

    n = (size_t)(dot + 4 - s);
    if(n < sizeof(path))
    {
      memcpy(path, s, n);
      path[n] = 0;

      if(only_new)
      {
        if(!is_known(path) && out && outsize > n)
        {
          memcpy(out, path, n + 1);
          return;
        }
      }
      else
      {
        remember(path);
      }
    }

    i += 3;
  }

  if(out && outsize > 0)
    out[0] = 0;
}

int main(int argc, char **argv)
{
  unsigned port = 38920, frames = 1;
  double wait_ms = 60000.0, handshake_ms = 5000.0;
  unsigned char block[CHUNK_ALIGNMENT];
  unsigned char buf[8192];
  char path[1024];
  int fd, have_path = 0, saw_handshake = 0;
  unsigned char *pending = NULL;
  size_t pending_len = 0, pending_cap = 0;
  double start;
  int c;

  while((c = getopt(argc, argv, "p:n:w:t:h")) != -1)
  {
    switch(c)
    {
      case 'p': port = (unsigned)strtoul(optarg, NULL, 0); break;
      case 'n': frames = (unsigned)strtoul(optarg, NULL, 0); break;
      case 'w': wait_ms = strtod(optarg, NULL) * 1000.0; break;
      case 't': handshake_ms = strtod(optarg, NULL) * 1000.0; break;
      default:
        errf("usage: %s [-p port] [-n frames] [-w seconds]\n"
             "  port defaults to 38920, frames to 1, wait to 60s\n",
             argv[0]);
        return 2;
    }
  }

  fd = connect_abstract(port);
  if(fd < 0)
  {
    outf("CONNECT_FAILED %u\n", port);
    return 1;
  }

  // ---- handshake, as one full 64 byte block ----
  memset(block, 0, sizeof(block));
  put_u32(block + 0, PKT_HANDSHAKE);
  put_u32(block + 4, 0);
  put_u32(block + 8, PROTOCOL_VERSION);
  put_u32(block + 12, (unsigned)strlen(CLIENT_NAME));
  memcpy(block + 16, CLIENT_NAME, strlen(CLIENT_NAME));
  block[16 + strlen(CLIENT_NAME)] = 1;   // kick: take over any already-connected client

  if(write(fd, block, CHUNK_ALIGNMENT) != (ssize_t)CHUNK_ALIGNMENT)
  {
    errf("handshake write failed: %s\n", strerror(errno));
    close(fd);
    return 1;
  }

  // ---- read the handshake reply before sending anything else (see the note at the top) ----
  // anything that arrives here is the pre-existing capture list, so it is only remembered
  start = now_ms();
  while(now_ms() - start < handshake_ms && !saw_handshake)
  {
    struct pollfd p = {fd, POLLIN, 0};
    ssize_t n;

    if(poll(&p, 1, 200) <= 0)
      continue;

    n = read(fd, buf, sizeof(buf));
    if(n <= 0)
      break;

    if(pending_len + (size_t)n > pending_cap)
    {
      pending_cap = (pending_len + (size_t)n) * 2 + 256;
      pending = (unsigned char *)realloc(pending, pending_cap);
      if(!pending)
        break;
    }
    memcpy(pending + pending_len, buf, (size_t)n);
    pending_len += (size_t)n;

    if(pending_len >= 16)
    {
      unsigned id = get_u32(pending);
      if(id == PKT_HANDSHAKE)
      {
        unsigned tlen = get_u32(pending + 12);
        saw_handshake = 1;
        if(tlen > 0 && tlen < 256 && 16 + tlen <= pending_len)
        {
          char target[260];
          memcpy(target, pending + 16, tlen);
          target[tlen] = 0;
          outf("TARGET %s\n", target);
        }
      }
      else if(id == PKT_BUSY)
      {
        outf("BUSY\n");
        close(fd);
        return 1;
      }
    }
  }

  if(!saw_handshake)
  {
    outf("NO_HANDSHAKE\n");
    close(fd);
    return 1;
  }

  // let the initial NewCapture burst finish (it is what the layer replays for existing captures)
  {
    double quiet = now_ms();
    while(now_ms() - quiet < 700)
    {
      struct pollfd p = {fd, POLLIN, 0};
      ssize_t n;

      if(poll(&p, 1, 200) <= 0)
        continue;

      n = read(fd, buf, sizeof(buf));
      if(n <= 0)
        break;
      quiet = now_ms();
      scan_rdc(buf, (size_t)n, NULL, 0, 0);
    }
  }

  // ---- trigger capture, as its own 64 byte block ----
  memset(block, 0, sizeof(block));
  put_u32(block + 0, PKT_TRIGGER);
  put_u32(block + 4, 0);
  put_u32(block + 8, frames);

  if(write(fd, block, CHUNK_ALIGNMENT) != (ssize_t)CHUNK_ALIGNMENT)
  {
    errf("trigger write failed: %s\n", strerror(errno));
    close(fd);
    return 1;
  }

  // ---- wait for the capture to land ----
  start = now_ms();
  while(now_ms() - start < wait_ms)
  {
    struct pollfd p = {fd, POLLIN, 0};
    ssize_t n;

    if(poll(&p, 1, 500) <= 0)
      continue;

    n = read(fd, buf, sizeof(buf));
    if(n <= 0)
      break;

    path[0] = 0;
    scan_rdc(buf, (size_t)n, path, sizeof(path), 1);
    if(path[0])
    {
      have_path = 1;
      break;
    }
  }

  close(fd);
  free(pending);

  if(have_path)
  {
    outf("CAPTURE %s\n", path);
    return 0;
  }

  outf("NO_CAPTURE\n");
  return 1;
}
