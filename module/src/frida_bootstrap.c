// Parasite Frida bootstrap layer (ARM64).
//
// The arm pipeline drops this next to the capture layer in the target's native
// lib dir and lists it in gpu_debug_layers / gpu_debug_layers_gles, so the OS
// loaders dlopen it at the first vkCreateInstance / EGL context creation. Every
// entrypoint is a pure pass-through: the layer exists only so its constructor
// can dlopen the Florida frida-gadget living in the same directory, after which
// a watcher thread clears the traces Frida leaves inside the process.
#include <dirent.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <vulkan/vk_layer.h>
#include <vulkan/vulkan.h>

#include <android/log.h>

#define LAYER_NAME "VK_LAYER_ParasiteFrida"
#define LAYER_DESC "Parasite Frida bootstrap (pass-through)"
#define GADGET_SONAME "libfrida_gadget.so"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "ParasiteFrida", __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "ParasiteFrida", __VA_ARGS__)

// ---- gadget bootstrap -------------------------------------------------------

// parasite-frida.conf as rdoc.sh writes it at arm time. A key the CLI did not write keeps
// its default, so a record left by an older module version still loads.
#define FRIDA_CONF_NAME "parasite-frida.conf"

typedef struct parasite_frida_config {
  char preload[129];
  int rename;          // keep Frida's thread names out of /proc/self/task
  int unhook_seconds;  // seconds to keep Frida's startup hooks out of libc.so / linker64
} parasite_frida_config;

static void load_config(const char *directory, parasite_frida_config *config) {
  char path[4096];
  char line[256];

  config->preload[0] = '\0';
  config->rename = 1;
  config->unhook_seconds = 0;

  int n = snprintf(path, sizeof(path), "%s" FRIDA_CONF_NAME, directory);
  if (n < 0 || (size_t)n >= sizeof(path)) return;
  FILE *file = fopen(path, "r");
  if (file == NULL) return;  // No record: defaults apply.

  while (fgets(line, sizeof(line), file) != NULL) {
    if (strncmp(line, "preload=", 8) == 0) {
      snprintf(config->preload, sizeof(config->preload), "%s", line + 8);
    } else if (strncmp(line, "rename=", 7) == 0) {
      config->rename = atoi(line + 7) != 0;
    } else if (strncmp(line, "unhook=", 7) == 0) {
      config->unhook_seconds = atoi(line + 7);
    }
  }
  fclose(file);

  size_t length = strlen(config->preload);
  while (length > 0 && (config->preload[length - 1] == '\n' || config->preload[length - 1] == '\r')) {
    config->preload[--length] = '\0';
  }
  if (config->unhook_seconds < 0 || config->unhook_seconds > 600) config->unhook_seconds = 0;
}

// Some protected apps inspect the linker while their own libraries construct.
// Frida adds another linker64 mapping, so those libraries must finish first.
// The per-target frida_preload compatibility setting names one such library.
static int load_configured_preload(const parasite_frida_config *config, const char *directory) {
  const char *name = config->preload;
  if (name[0] == '\0') return 1;  // No preload requested for this target.
  if (strchr(name, '/') != NULL || strlen(name) > 128) {
    LOGE("invalid frida preload library name");
    return 0;
  }

  char library_path[4096];
  int n = snprintf(library_path, sizeof(library_path), "%s%s", directory, name);
  if (n < 0 || (size_t)n >= sizeof(library_path)) return 0;
  void *handle = dlopen(library_path, RTLD_NOW | RTLD_LOCAL);
  if (handle == NULL) {
    LOGE("frida preload %s failed: %s", name, dlerror());
    return 0;
  }
  LOGI("preloaded %s before gadget", name);
  return 1;
}

// ---- traces Frida leaves inside the process ---------------------------------

// Security SDKs that recognise Frida by its thread names read /proc/self/task/*/comm a few
// seconds after launch and exit the app. Frida names a thread once, when it creates it, and a
// client session creates more, so a poll closes the gap without installing any hook.
static const char *const FRIDA_THREAD_MARKERS[] = {
    "frida", "gum-js", "gmain", "gdbus", "ggbond", "pool-g", "linjector"};

static int name_exposes_frida(const char *name) {
  char lowered[32];
  size_t i;
  for (i = 0; i < sizeof(lowered) - 1 && name[i] != '\0'; i++) {
    char c = name[i];
    lowered[i] = (c >= 'A' && c <= 'Z') ? (char)(c - 'A' + 'a') : c;
  }
  lowered[i] = '\0';
  for (size_t m = 0; m < sizeof(FRIDA_THREAD_MARKERS) / sizeof(FRIDA_THREAD_MARKERS[0]); m++) {
    if (strstr(lowered, FRIDA_THREAD_MARKERS[m]) != NULL) return 1;
  }
  return 0;
}

static int rename_exposed_threads(void) {
  DIR *task = opendir("/proc/self/task");
  if (task == NULL) return 0;
  const int pid = getpid();
  int renamed = 0;
  struct dirent *entry;
  while ((entry = readdir(task)) != NULL) {
    char *end_of_digits;
    long tid = strtol(entry->d_name, &end_of_digits, 10);
    if (tid <= 0 || *end_of_digits != '\0') continue;

    char path[64];
    snprintf(path, sizeof(path), "/proc/self/task/%ld/comm", tid);
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) continue;  // The thread exited between readdir and open.
    char name[32];
    ssize_t n = read(fd, name, sizeof(name) - 1);
    close(fd);
    if (n <= 0) continue;
    name[n] = '\0';
    name[strcspn(name, "\n")] = '\0';
    if (!name_exposes_frida(name)) continue;

    fd = open(path, O_WRONLY | O_CLOEXEC);
    if (fd < 0) continue;
    // The binder driver names its threads Binder:<pid>_<n>; comm holds 15 characters.
    char disguise[32];
    int length = snprintf(disguise, sizeof(disguise), "Binder:%d_%ld", pid, tid % 100);
    ssize_t written = write(fd, disguise, (size_t)(length > 15 ? 15 : length));
    close(fd);
    if (written <= 0) continue;
    renamed++;
    if (renamed <= 8) LOGI("renamed thread %ld (%s)", tid, name);
  }
  closedir(task);
  return renamed;
}

// Frida's agent patches a handful of libc.so and linker64 functions when it starts and
// leaves those code pages writable. Protected apps compare that text with the file on disk
// once the account login completes and take the app down as hooked. The gadget installs the
// hooks once, during its own startup, so restoring the pages from the file for a while after
// load removes them. The functions keep their original code, which costs only Frida's signal
// and module-load notifications. Anything else that patches those files before the window
// closes is removed as well, Frida's own Interceptor hooks included.
static const char *const UNHOOK_FILES[] = {"libc.so", "linker64"};

static size_t restore_hooked_pages(const char *basename) {
  FILE *maps = fopen("/proc/self/maps", "r");
  if (maps == NULL) return 0;
  const long page_size = sysconf(_SC_PAGESIZE);
  static unsigned char original[16384];  // Largest page size Android ships.
  char line[4096 + 96];
  unsigned long last_start = 0;
  size_t restored = 0;
  while (fgets(line, sizeof(line), maps) != NULL) {
    unsigned long start, end, offset;
    char perms[5];
    int consumed = 0;
    if (sscanf(line, "%lx-%lx %4s %lx %*s %*s %n", &start, &end, perms, &offset, &consumed) != 4) {
      continue;
    }
    if (perms[1] != 'w' || perms[2] != 'x') continue;  // Only patched code is writable.
    char *path = line + consumed;
    size_t length = strlen(path);
    while (length > 0 && (path[length - 1] == '\n' || path[length - 1] == '\r')) path[--length] = '\0';
    const char *name = strrchr(path, '/');
    if (name == NULL || strcmp(name + 1, basename) != 0) continue;
    if (start == last_start) continue;  // A file mapped through two namespaces is listed twice.
    last_start = start;

    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) continue;
    for (unsigned long at = start; at < end && page_size > 0 && page_size <= (long)sizeof(original);
         at += (unsigned long)page_size) {
      size_t size = end - at < (unsigned long)page_size ? (size_t)(end - at) : (size_t)page_size;
      if (pread(fd, original, size, (off_t)(offset + (at - start))) != (ssize_t)size) break;
      if (memcmp((const void *)at, original, size) == 0) continue;
      if (mprotect((void *)at, size, PROT_READ | PROT_WRITE | PROT_EXEC) != 0) break;
      memcpy((void *)at, original, size);
      __builtin___clear_cache((char *)at, (char *)at + size);
      restored += size;
    }
    close(fd);
    // Writable file-backed code is a signature of its own; text is read + execute.
    mprotect((void *)start, end - start, PROT_READ | PROT_EXEC);
  }
  fclose(maps);
  return restored;
}

static int64_t monotonic_milliseconds(void) {
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static void *parasite_frida_watch(void *argument) {
  parasite_frida_config config = *(const parasite_frida_config *)argument;
  // A new thread inherits its creator's name, which here is one of the app's own threads.
  char name[16];
  snprintf(name, sizeof(name), "Thread-%d", gettid() % 100000);
  pthread_setname_np(pthread_self(), name);

  const int64_t started = monotonic_milliseconds();
  for (;;) {
    int64_t elapsed = monotonic_milliseconds() - started;
    int running = 0;
    if (config.rename) {
      running = 1;
      rename_exposed_threads();
    }
    if (config.unhook_seconds > 0 && elapsed < (int64_t)config.unhook_seconds * 1000) {
      running = 1;
      size_t restored = 0;
      for (size_t i = 0; i < sizeof(UNHOOK_FILES) / sizeof(UNHOOK_FILES[0]); i++) {
        restored += restore_hooked_pages(UNHOOK_FILES[i]);
      }
      if (restored != 0) LOGI("restored %zu bytes of Frida-patched code", restored);
    }
    if (!running) break;
    // New threads show up mostly during startup; afterwards a slow poll is enough.
    struct timespec pause = {0, (elapsed < 30000 ? 200 : 2000) * 1000L * 1000L};
    nanosleep(&pause, NULL);
  }
  return NULL;
}

// The Vulkan loader closes a debug layer once it has enumerated it, and the linker then
// unmaps the library along with anything its constructor left running in it. A watcher that
// outlives the constructor needs the layer to stay.
static int pin_self(const char *path) {
  void *handle = dlopen(path, RTLD_NOW | RTLD_LOCAL | RTLD_NODELETE);
  if (handle == NULL) {
    LOGE("dlopen(%s, RTLD_NODELETE) failed: %s", path, dlerror());
    return 0;
  }
  return 1;
}

static void start_watcher(const parasite_frida_config *config) {
  static parasite_frida_config watched;  // The thread outlives this stack frame.
  watched = *config;
  pthread_t thread;
  if (pthread_create(&thread, NULL, parasite_frida_watch, &watched) == 0) pthread_detach(thread);
}

static void load_gadget(void) {
  Dl_info info;
  char path[4096];
  char derived[64];
  const char *base = GADGET_SONAME;  // dev fallback: legacy fixed name
  char self[4096] = "";  // This layer's own path, for pin_self().
  int base_is_fallback = 1;

  // Absolute path preferred: resolve this layer's own directory via dladdr.
  if (dladdr((void *)&load_gadget, &info) != 0 && info.dli_fname != NULL) {
    size_t n = strlen(info.dli_fname);
    if (n < sizeof(path)) {
      memcpy(path, info.dli_fname, n + 1);
      memcpy(self, info.dli_fname, n + 1);
      char *slash = strrchr(path, '/');
      const char *fname = slash != NULL ? slash + 1 : path;
      size_t fl = strlen(fname);
      if (strncmp(fname, "libVkLayer_P", 12) == 0 && fl > 12 + 3 + 1) {
        // The arm pipeline deploys this layer as libVkLayer_P<hex>.so with the gadget
        // at librs<hex>.so beside it: derive the payload name from our own basename so
        // no fixed name ever appears in the target's directory.
        size_t hex_len = fl - 12 - 3;  // strip "libVkLayer_P" and ".so"
        if (hex_len < sizeof(derived) - sizeof("librs.so")) {
          memcpy(derived, "librs", 5);
          memcpy(derived + 5, fname + 12, hex_len);
          memcpy(derived + 5 + hex_len, ".so", 4);
          if (slash != NULL) {
            slash[1] = '\0';
            strcat(path, derived);
            base = path;
          } else {
            base = derived;
          }
          base_is_fallback = 0;
        }
      } else if (slash != NULL) {
        slash[1] = '\0';
        strcat(path, GADGET_SONAME);
        base = path;
        base_is_fallback = 0;
      }
    }
  }

  parasite_frida_config config;
  load_config("", &config);  // Defaults, unless a deployed directory is known below.
  // Preserve the protected library's constructor order before Frida adds its
  // own linker mapping. A preload failure skips only the gadget, not RenderDoc.
  if (!base_is_fallback) {
    char directory[4096];
    int n = snprintf(directory, sizeof(directory), "%s", base);
    if (n < 0 || (size_t)n >= sizeof(directory)) return;
    char *slash = strrchr(directory, '/');
    if (slash != NULL) {
      slash[1] = '\0';
      load_config(directory, &config);
      if (!load_configured_preload(&config, directory)) return;
    }
  }

  // The gadget starts itself from its constructor; nothing else to do here.
  void *handle = dlopen(base, RTLD_NOW | RTLD_LOCAL);
  int loaded = handle != NULL;
  if (loaded) {
    LOGI("gadget loaded via %s", base);
  } else {
    // A plain name still resolves when the app lib dir is in the namespace
    // search path; only worth trying after a derived/absolute-path failure.
    if (base_is_fallback) {
      LOGE("dlopen(%s) failed: %s", base, dlerror());
    } else {
      handle = dlopen(GADGET_SONAME, RTLD_NOW | RTLD_LOCAL);
      loaded = handle != NULL;
      if (loaded)
        LOGI("gadget loaded via namespace search");
      else
        LOGE("dlopen(%s) failed: %s", GADGET_SONAME, dlerror());
    }
  }
  if (!loaded) return;
  if (!config.rename && config.unhook_seconds <= 0) return;
  // Nothing may run from this layer once the loader has dropped it.
  if (self[0] == '\0' || !pin_self(self)) {
    LOGE("layer not pinned; thread renaming and code restoration stay off");
    return;
  }
  start_watcher(&config);
}

__attribute__((constructor)) static void parasite_frida_ctor(void) {
  // The EGL and Vulkan loaders may both reach this library; run once either way.
  static pthread_once_t once = PTHREAD_ONCE_INIT;
  pthread_once(&once, load_gadget);
}

// ---- Vulkan layer interface (pass-through) ----------------------------------

// Dispatchable Vulkan handles start with the loader's dispatch-table pointer.
// Keying by that pointer also finds the owning instance from a VkPhysicalDevice.
static void *dispatch_key(const void *handle) {
  return handle != NULL ? *(void *const *)handle : NULL;
}

typedef struct parasite_instance_entry {
  void *key;
  VkInstance instance;
  PFN_vkGetInstanceProcAddr next_gipa;
  struct parasite_instance_entry *next;
} parasite_instance_entry;

typedef struct parasite_device_entry {
  void *key;
  VkDevice device;
  PFN_vkGetDeviceProcAddr next_gdpa;
  struct parasite_device_entry *next;
} parasite_device_entry;

static pthread_mutex_t g_dispatch_lock = PTHREAD_MUTEX_INITIALIZER;
static parasite_instance_entry *g_instances;
static parasite_device_entry *g_devices;
static PFN_vkGetInstanceProcAddr g_global_next_gipa;

static parasite_instance_entry *find_instance(const void *handle) {
  void *key = dispatch_key(handle);
  parasite_instance_entry *entry;
  for (entry = g_instances; entry != NULL; entry = entry->next) {
    if (entry->key == key) return entry;
  }
  return NULL;
}

static parasite_device_entry *find_device(const void *handle) {
  void *key = dispatch_key(handle);
  parasite_device_entry *entry;
  for (entry = g_devices; entry != NULL; entry = entry->next) {
    if (entry->key == key) return entry;
  }
  return NULL;
}

static int save_instance(VkInstance instance, PFN_vkGetInstanceProcAddr next_gipa) {
  int ok = 1;
  pthread_mutex_lock(&g_dispatch_lock);
  parasite_instance_entry *entry = find_instance(instance);
  if (entry == NULL) {
    entry = (parasite_instance_entry *)calloc(1, sizeof(*entry));
    if (entry != NULL) {
      entry->key = dispatch_key(instance);
      entry->next = g_instances;
      g_instances = entry;
    } else {
      ok = 0;
    }
  }
  if (entry != NULL) {
    entry->instance = instance;
    entry->next_gipa = next_gipa;
    g_global_next_gipa = next_gipa;
  }
  pthread_mutex_unlock(&g_dispatch_lock);
  return ok;
}

static int save_device(VkDevice device, PFN_vkGetDeviceProcAddr next_gdpa) {
  int ok = 1;
  pthread_mutex_lock(&g_dispatch_lock);
  parasite_device_entry *entry = find_device(device);
  if (entry == NULL) {
    entry = (parasite_device_entry *)calloc(1, sizeof(*entry));
    if (entry != NULL) {
      entry->key = dispatch_key(device);
      entry->next = g_devices;
      g_devices = entry;
    } else {
      ok = 0;
    }
  }
  if (entry != NULL) {
    entry->device = device;
    entry->next_gdpa = next_gdpa;
  }
  pthread_mutex_unlock(&g_dispatch_lock);
  return ok;
}

static void forget_instance(VkInstance instance) {
  void *key = dispatch_key(instance);
  pthread_mutex_lock(&g_dispatch_lock);
  parasite_instance_entry **link = &g_instances;
  while (*link != NULL) {
    if ((*link)->key == key) {
      parasite_instance_entry *dead = *link;
      *link = dead->next;
      free(dead);
      break;
    }
    link = &(*link)->next;
  }
  if (g_instances == NULL) {
    g_global_next_gipa = NULL;
  } else {
    g_global_next_gipa = g_instances->next_gipa;
  }
  pthread_mutex_unlock(&g_dispatch_lock);
}

static void forget_device(VkDevice device) {
  void *key = dispatch_key(device);
  pthread_mutex_lock(&g_dispatch_lock);
  parasite_device_entry **link = &g_devices;
  while (*link != NULL) {
    if ((*link)->key == key) {
      parasite_device_entry *dead = *link;
      *link = dead->next;
      free(dead);
      break;
    }
    link = &(*link)->next;
  }
  pthread_mutex_unlock(&g_dispatch_lock);
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateInstance(const VkInstanceCreateInfo *pCreateInfo,
                                                const VkAllocationCallbacks *pAllocator,
                                                VkInstance *pInstance) {
  if (pCreateInfo == NULL || pInstance == NULL) return VK_ERROR_INITIALIZATION_FAILED;

  VkLayerInstanceCreateInfo *create_info = (VkLayerInstanceCreateInfo *)pCreateInfo->pNext;
  while (create_info != NULL &&
         (create_info->sType != VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO ||
          create_info->function != VK_LAYER_LINK_INFO)) {
    create_info = (VkLayerInstanceCreateInfo *)create_info->pNext;
  }
  if (create_info == NULL || create_info->u.pLayerInfo == NULL) {
    LOGE("vkCreateInstance is missing VK_LAYER_LINK_INFO");
    return VK_ERROR_INITIALIZATION_FAILED;
  }

  PFN_vkGetInstanceProcAddr next_gipa = create_info->u.pLayerInfo->pfnNextGetInstanceProcAddr;
  create_info->u.pLayerInfo = create_info->u.pLayerInfo->pNext;
  if (next_gipa == NULL) return VK_ERROR_INITIALIZATION_FAILED;

  PFN_vkCreateInstance next_create =
      (PFN_vkCreateInstance)next_gipa(VK_NULL_HANDLE, "vkCreateInstance");
  if (next_create == NULL) return VK_ERROR_INITIALIZATION_FAILED;

  VkResult result = next_create(pCreateInfo, pAllocator, pInstance);
  if (result != VK_SUCCESS) return result;
  if (!save_instance(*pInstance, next_gipa)) {
    PFN_vkDestroyInstance next_destroy =
        (PFN_vkDestroyInstance)next_gipa(*pInstance, "vkDestroyInstance");
    if (next_destroy != NULL) next_destroy(*pInstance, pAllocator);
    *pInstance = VK_NULL_HANDLE;
    return VK_ERROR_OUT_OF_HOST_MEMORY;
  }
  return VK_SUCCESS;
}

VKAPI_ATTR VkResult VKAPI_CALL vkCreateDevice(VkPhysicalDevice physicalDevice,
                                              const VkDeviceCreateInfo *pCreateInfo,
                                              const VkAllocationCallbacks *pAllocator,
                                              VkDevice *pDevice) {
  if (pCreateInfo == NULL || pDevice == NULL) return VK_ERROR_INITIALIZATION_FAILED;

  VkLayerDeviceCreateInfo *create_info = (VkLayerDeviceCreateInfo *)pCreateInfo->pNext;
  while (create_info != NULL &&
         (create_info->sType != VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO ||
          create_info->function != VK_LAYER_LINK_INFO)) {
    create_info = (VkLayerDeviceCreateInfo *)create_info->pNext;
  }
  if (create_info == NULL || create_info->u.pLayerInfo == NULL) {
    LOGE("vkCreateDevice is missing VK_LAYER_LINK_INFO");
    return VK_ERROR_INITIALIZATION_FAILED;
  }

  PFN_vkGetInstanceProcAddr next_gipa = create_info->u.pLayerInfo->pfnNextGetInstanceProcAddr;
  PFN_vkGetDeviceProcAddr next_gdpa = create_info->u.pLayerInfo->pfnNextGetDeviceProcAddr;
  create_info->u.pLayerInfo = create_info->u.pLayerInfo->pNext;
  if (next_gipa == NULL || next_gdpa == NULL) return VK_ERROR_INITIALIZATION_FAILED;

  pthread_mutex_lock(&g_dispatch_lock);
  parasite_instance_entry *instance_entry = find_instance(physicalDevice);
  VkInstance instance = instance_entry != NULL ? instance_entry->instance : VK_NULL_HANDLE;
  pthread_mutex_unlock(&g_dispatch_lock);
  if (instance == VK_NULL_HANDLE) {
    LOGE("vkCreateDevice could not resolve the physical device's instance");
    return VK_ERROR_INITIALIZATION_FAILED;
  }

  PFN_vkCreateDevice next_create =
      (PFN_vkCreateDevice)next_gipa(instance, "vkCreateDevice");
  if (next_create == NULL) return VK_ERROR_INITIALIZATION_FAILED;

  VkResult result = next_create(physicalDevice, pCreateInfo, pAllocator, pDevice);
  if (result != VK_SUCCESS) return result;
  if (!save_device(*pDevice, next_gdpa)) {
    PFN_vkDestroyDevice next_destroy = (PFN_vkDestroyDevice)next_gdpa(*pDevice, "vkDestroyDevice");
    if (next_destroy != NULL) next_destroy(*pDevice, pAllocator);
    *pDevice = VK_NULL_HANDLE;
    return VK_ERROR_OUT_OF_HOST_MEMORY;
  }
  return VK_SUCCESS;
}

VKAPI_ATTR void VKAPI_CALL vkDestroyInstance(VkInstance instance,
                                             const VkAllocationCallbacks *pAllocator) {
  if (instance == VK_NULL_HANDLE) return;
  pthread_mutex_lock(&g_dispatch_lock);
  parasite_instance_entry *entry = find_instance(instance);
  PFN_vkGetInstanceProcAddr next_gipa = entry != NULL ? entry->next_gipa : NULL;
  pthread_mutex_unlock(&g_dispatch_lock);
  // Unlink before the downstream call: after next_destroy returns, the handle
  // itself may be freed and must never be dereferenced to recompute its key.
  forget_instance(instance);
  if (next_gipa != NULL) {
    PFN_vkDestroyInstance next_destroy =
        (PFN_vkDestroyInstance)next_gipa(instance, "vkDestroyInstance");
    if (next_destroy != NULL) next_destroy(instance, pAllocator);
  }
}

VKAPI_ATTR void VKAPI_CALL vkDestroyDevice(VkDevice device,
                                           const VkAllocationCallbacks *pAllocator) {
  if (device == VK_NULL_HANDLE) return;
  pthread_mutex_lock(&g_dispatch_lock);
  parasite_device_entry *entry = find_device(device);
  PFN_vkGetDeviceProcAddr next_gdpa = entry != NULL ? entry->next_gdpa : NULL;
  pthread_mutex_unlock(&g_dispatch_lock);
  // As with instances, remove our mapping before the handle becomes invalid.
  forget_device(device);
  if (next_gdpa != NULL) {
    PFN_vkDestroyDevice next_destroy =
        (PFN_vkDestroyDevice)next_gdpa(device, "vkDestroyDevice");
    if (next_destroy != NULL) next_destroy(device, pAllocator);
  }
}

VKAPI_ATTR VkResult VKAPI_CALL vkEnumerateInstanceLayerProperties(uint32_t *pPropertyCount,
                                                                  VkLayerProperties *pProperties) {
  if (pPropertyCount == NULL) return VK_ERROR_INITIALIZATION_FAILED;
  if (pProperties == NULL) {
    *pPropertyCount = 1;
    return VK_SUCCESS;
  }
  if (*pPropertyCount < 1) return VK_INCOMPLETE;
  memset(pProperties, 0, sizeof(*pProperties));
  strncpy(pProperties->layerName, LAYER_NAME, sizeof(pProperties->layerName) - 1);
  strncpy(pProperties->description, LAYER_DESC, sizeof(pProperties->description) - 1);
  pProperties->implementationVersion = 1;
  pProperties->specVersion = VK_MAKE_VERSION(1, 3, 0);
  *pPropertyCount = 1;
  return VK_SUCCESS;
}

VKAPI_ATTR VkResult VKAPI_CALL vkEnumerateInstanceExtensionProperties(const char *pLayerName,
                                                                      uint32_t *pPropertyCount,
                                                                      VkExtensionProperties *pProperties) {
  (void)pLayerName;
  if (pPropertyCount == NULL) return VK_ERROR_INITIALIZATION_FAILED;
  if (pProperties == NULL || *pPropertyCount == 0) {
    *pPropertyCount = 0;
    return VK_SUCCESS;
  }
  return VK_INCOMPLETE;
}

VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetInstanceProcAddr(VkInstance instance,
                                                               const char *pName) {
  if (pName == NULL) return NULL;
  if (strcmp(pName, "vkGetInstanceProcAddr") == 0)
    return (PFN_vkVoidFunction)vkGetInstanceProcAddr;
  if (strcmp(pName, "vkGetDeviceProcAddr") == 0)
    return (PFN_vkVoidFunction)vkGetDeviceProcAddr;
  if (strcmp(pName, "vkCreateInstance") == 0) return (PFN_vkVoidFunction)vkCreateInstance;
  if (strcmp(pName, "vkCreateDevice") == 0) return (PFN_vkVoidFunction)vkCreateDevice;
  if (strcmp(pName, "vkDestroyInstance") == 0) return (PFN_vkVoidFunction)vkDestroyInstance;
  if (strcmp(pName, "vkDestroyDevice") == 0) return (PFN_vkVoidFunction)vkDestroyDevice;
  if (strcmp(pName, "vkEnumerateInstanceLayerProperties") == 0)
    return (PFN_vkVoidFunction)vkEnumerateInstanceLayerProperties;
  if (strcmp(pName, "vkEnumerateInstanceExtensionProperties") == 0)
    return (PFN_vkVoidFunction)vkEnumerateInstanceExtensionProperties;
  if (strcmp(pName, "vkNegotiateLoaderLayerInterfaceVersion") == 0)
    return (PFN_vkVoidFunction)vkNegotiateLoaderLayerInterfaceVersion;

  pthread_mutex_lock(&g_dispatch_lock);
  parasite_instance_entry *entry = find_instance(instance);
  PFN_vkGetInstanceProcAddr next_gipa =
      entry != NULL ? entry->next_gipa : (instance == VK_NULL_HANDLE ? g_global_next_gipa : NULL);
  pthread_mutex_unlock(&g_dispatch_lock);
  return next_gipa != NULL ? next_gipa(instance, pName) : NULL;
}

VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetDeviceProcAddr(VkDevice device, const char *pName) {
  if (pName == NULL) return NULL;
  if (strcmp(pName, "vkGetDeviceProcAddr") == 0) return (PFN_vkVoidFunction)vkGetDeviceProcAddr;
  if (strcmp(pName, "vkDestroyDevice") == 0) return (PFN_vkVoidFunction)vkDestroyDevice;

  pthread_mutex_lock(&g_dispatch_lock);
  parasite_device_entry *entry = find_device(device);
  PFN_vkGetDeviceProcAddr next_gdpa = entry != NULL ? entry->next_gdpa : NULL;
  pthread_mutex_unlock(&g_dispatch_lock);
  return next_gdpa != NULL ? next_gdpa(device, pName) : NULL;
}

VKAPI_ATTR VkResult VKAPI_CALL vkNegotiateLoaderLayerInterfaceVersion(VkNegotiateLayerInterface *pVersionStruct) {
  if (pVersionStruct == NULL) return VK_ERROR_INITIALIZATION_FAILED;
  if (pVersionStruct->loaderLayerInterfaceVersion > 2) pVersionStruct->loaderLayerInterfaceVersion = 2;
  pVersionStruct->pfnGetInstanceProcAddr = vkGetInstanceProcAddr;
  pVersionStruct->pfnGetDeviceProcAddr = vkGetDeviceProcAddr;
  pVersionStruct->pfnGetPhysicalDeviceProcAddr = NULL;
  return VK_SUCCESS;
}

// ---- Android GLES layer interface (pass-through) ----------------------------

typedef void *(*parasite_next_layer_proc_fn)(void *layer_id, const char *proc_name);

void AndroidGLESLayer_Initialize(void *layer_id, parasite_next_layer_proc_fn next_layer_proc_addr) {
  (void)layer_id;
  (void)next_layer_proc_addr;
}

void *AndroidGLESLayer_GetProcAddress(const char *proc_name, void *next) {
  (void)proc_name;
  // Android supplies the next function in the chain. Returning it unchanged is
  // mandatory for a layer that does not intercept this entrypoint.
  return next;
}
