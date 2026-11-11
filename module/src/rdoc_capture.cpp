#include "renderdoc/api/replay/renderdoc_replay.h"
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <algorithm>
#include <string>
#include <vector>

REPLAY_PROGRAM_MARKER();

static bool write_file(const char *path, const void *data, size_t size)
{
  FILE *f = fopen(path, "wb");
  if(!f) return false;
  bool ok = fwrite(data, 1, size, f) == size;
  if(fflush(f) || fsync(fileno(f))) ok = false;
  if(fclose(f)) ok = false;
  return ok;
}

static int check_layer(const char *path)
{
  FILE *f = fopen(path, "rb");
  if(!f) return 1;
  struct stat info = {};
  if(fstat(fileno(f), &info)) { fclose(f); perror("stat layer"); return 1; }
  if(info.st_size < (off_t)sizeof(Elf64_Ehdr) || info.st_size > 1024LL * 1024 * 1024)
  { fclose(f); fprintf(stderr, "invalid ELF size\n"); return 1; }
  std::vector<unsigned char> bytes((size_t)info.st_size);
  bool read = fread(bytes.data(), 1, bytes.size(), f) == bytes.size();
  fclose(f);
  if(!read) return 1;
  Elf64_Ehdr header = {};
  memcpy(&header, bytes.data(), sizeof(header));
  if(memcmp(header.e_ident, ELFMAG, SELFMAG) || header.e_ident[EI_CLASS] != ELFCLASS64 ||
     header.e_ident[EI_DATA] != ELFDATA2LSB || header.e_type != ET_DYN || header.e_machine != EM_AARCH64 ||
     header.e_shentsize != sizeof(Elf64_Shdr) || header.e_shnum == 0 ||
     header.e_shoff > bytes.size() || uint64_t(header.e_shnum) * sizeof(Elf64_Shdr) > bytes.size() - header.e_shoff)
  { fprintf(stderr, "expected ELF64 little-endian AArch64 shared library\n"); return 1; }
  auto section = [&](size_t i) {
    Elf64_Shdr s = {}; memcpy(&s, bytes.data() + header.e_shoff + i * sizeof(s), sizeof(s)); return s;
  };
  bool instance = false, device = false;
  for(size_t i = 0; i < header.e_shnum; ++i)
  {
    Elf64_Shdr symbols = section(i);
    if(symbols.sh_type != SHT_DYNSYM) continue;
    if(symbols.sh_link >= header.e_shnum || symbols.sh_entsize != sizeof(Elf64_Sym)) return 1;
    Elf64_Shdr strings = section(symbols.sh_link);
    if(symbols.sh_offset > bytes.size() || symbols.sh_size > bytes.size() - symbols.sh_offset ||
       strings.sh_offset > bytes.size() || strings.sh_size > bytes.size() - strings.sh_offset) return 1;
    for(size_t j = 0; j + sizeof(Elf64_Sym) <= symbols.sh_size; j += sizeof(Elf64_Sym))
    {
      Elf64_Sym sym = {}; memcpy(&sym, bytes.data() + symbols.sh_offset + j, sizeof(sym));
      if(sym.st_shndx == SHN_UNDEF || sym.st_name >= strings.sh_size) continue;
      const char *name = (const char *)bytes.data() + strings.sh_offset + sym.st_name;
      if(!memchr(name, 0, strings.sh_size - sym.st_name)) return 1;
      instance |= !strcmp(name, "VK_LAYER_RENDERDOC_CaptureGetInstanceProcAddr");
      device |= !strcmp(name, "VK_LAYER_RENDERDOC_CaptureGetDeviceProcAddr");
    }
  }
  if(!instance || !device) { fprintf(stderr, "missing RenderDoc layer entrypoints\n"); return 1; }
  printf("ELF_LAYER_OK\n"); return 0;
}

static int copy_capture(const char *source, const char *dest, const char *progress, const char *cancel,
                        bool exclusive)
{
  FILE *in = fopen(source, "rb");
  if(!in) return 1;
  FILE *out = nullptr;
  if(exclusive)
  {
    int fd = open(dest, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
    if(fd < 0) { fclose(in); return 3; }
    struct stat info = {};
    if(fstat(fd, &info) || !S_ISREG(info.st_mode))
    {
      close(fd);
      fclose(in);
      unlink(dest);
      return 3;
    }
    out = fdopen(fd, "wb");
    if(!out)
    {
      int error = errno;
      close(fd);
      unlink(dest);
      fclose(in);
      errno = error;
      return 1;
    }
  }
  else out = fopen(dest, "wb");
  if(!out) { fclose(in); return 1; }
  struct stat st = {};
  if(fstat(fileno(in), &st) || st.st_size < 0) { fclose(in); fclose(out); perror("stat source"); return 1; }
  unsigned long long copied = 0;
  std::vector<unsigned char> buffer(1024 * 1024);
  int result = 0;
  while(true)
  {
    if(access(cancel, F_OK) == 0) { result = 2; break; }
    size_t n = fread(buffer.data(), 1, buffer.size(), in);
    if(n == 0) { if(ferror(in)) result = 1; break; }
    if(fwrite(buffer.data(), 1, n, out) != n) { perror("write capture"); result = 1; break; }
    copied += n;
    char json[256];
    int size = snprintf(json, sizeof(json), "{\"state\":\"copying\",\"bytes\":%llu,\"total\":%llu}\n", copied, (unsigned long long)st.st_size);
    std::string temp = std::string(progress) + ".tmp";
    if(!write_file(temp.c_str(), json, size) || rename(temp.c_str(), progress))
    { perror("publish progress"); result = 1; break; }
  }
  if(fflush(out) || fsync(fileno(out))) result = 1;
  if(fclose(in)) result = 1; if(fclose(out)) result = 1;
  if(copied != (unsigned long long)st.st_size && result == 0) result = 1;
  return result;
}

static void draws(const rdcarray<ActionDescription> &actions, std::vector<const ActionDescription *> &events)
{
  for(const auto &a : actions)
  {
    if((a.flags & ActionFlags::Drawcall) != ActionFlags::NoFlags) events.push_back(&a);
    draws(a.children, events);
  }
}

static int replay_operation(const char *mode, const char *source, const char *output)
{
  RENDERDOC_InitialiseReplay(GlobalEnvironment(), {});
  ICaptureFile *file = RENDERDOC_OpenCaptureFile();
  ResultDetails opened = file->OpenFile(source, "rdc", nullptr);
  if(!opened.OK())
  { fprintf(stderr, "OpenFile: code=%d %s\n", int(opened.code), opened.internal_msg ? opened.internal_msg->c_str() : ""); file->Shutdown(); RENDERDOC_ShutdownReplay(); return 1; }
  int result = 0;
  if(!strcmp(mode, "thumbnail"))
  {
    Thumbnail image = file->GetThumbnail(FileType::JPG, 320);
    if(image.data.empty() || !write_file(output, image.data.data(), image.data.size())) result = 1;
    else printf("THUMBNAIL_OK %u %u %zu\n", image.width, image.height, image.data.size());
  }
  else
  {
    auto capture = file->OpenCapture(ReplayOptions(), nullptr);
    if(!capture.first.OK()) { fprintf(stderr, "OpenCapture: code=%d %s\n", int(capture.first.code), capture.first.internal_msg ? capture.first.internal_msg->c_str() : ""); result = 2; }
    else
    {
      IReplayController *controller = capture.second;
      const auto &actions = controller->GetRootActions();
      std::vector<const ActionDescription *> events; draws(actions, events);
      if(events.empty()) { fprintf(stderr, "no draw actions\n"); result = 3; }
      else
      {
        for(size_t i : {size_t(0), events.size() / 2, events.size() - 1})
        { controller->SetFrameEvent(events[i]->eventId, true); printf("REPLAY_EVENT %u\n", events[i]->eventId); fflush(stdout); }
        bool saved = false;
        for(const auto &target : events.back()->outputs)
        {
          if(target == ResourceId()) continue;
          bytebuf bytes = controller->GetTextureData(target, Subresource());
          if(bytes.empty()) continue;
          TextureSave save; save.resourceId = target; save.destType = FileType::PNG;
          auto written = controller->SaveTexture(save, output);
          if(written.OK()) { printf("REPLAY_TEXTURE %zu bytes\n", bytes.size()); saved = true; break; }
          fprintf(stderr, "SaveTexture: code=%d\n", int(written.code));
        }
        if(!saved) { fprintf(stderr, "no readable final color output\n"); result = 4; }
        else printf("REPLAY_VERIFIED draws=%zu output=%s\n", events.size(), output);
      }
      controller->Shutdown();
    }
  }
  file->Shutdown(); RENDERDOC_ShutdownReplay(); return result;
}

int main(int argc, char **argv)
{
  if(argc == 3 && !strcmp(argv[1], "check-layer")) return check_layer(argv[2]);
  if(argc == 6 && (!strcmp(argv[1], "copy") || !strcmp(argv[1], "copy-exclusive")))
    return copy_capture(argv[2], argv[3], argv[4], argv[5], !strcmp(argv[1], "copy-exclusive"));
  if(argc == 4 && (!strcmp(argv[1], "thumbnail") || !strcmp(argv[1], "verify")))
    return replay_operation(argv[1], argv[2], argv[3]);
  fprintf(stderr, "rdoc-capture check-layer SO | thumbnail RDC JPG | verify RDC PNG | copy SRC DST PROGRESS CANCEL | copy-exclusive SRC DST PROGRESS CANCEL\n");
  return 1;
}
