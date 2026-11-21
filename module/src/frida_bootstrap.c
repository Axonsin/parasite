// Parasite Frida bootstrap layer (ARM64).
//
// The arm pipeline drops this next to the capture layer in the target's native
// lib dir and lists it in gpu_debug_layers / gpu_debug_layers_gles, so the OS
// loaders dlopen it at the first vkCreateInstance / EGL context creation. Every
// entrypoint is a pure pass-through: the layer exists only so its constructor
// can dlopen the Florida frida-gadget living in the same directory.
#include <dlfcn.h>
#include <pthread.h>
#include <string.h>
#include <vulkan/vk_layer.h>
#include <vulkan/vulkan.h>

#include <android/log.h>

#define LAYER_NAME "VK_LAYER_ParasiteFrida"
#define LAYER_DESC "Parasite Frida bootstrap (pass-through)"
#define GADGET_SONAME "libfrida_gadget.so"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "ParasiteFrida", __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "ParasiteFrida", __VA_ARGS__)

// ---- gadget bootstrap -------------------------------------------------------

static void load_gadget(void) {
  Dl_info info;
  char path[4096];
  char derived[64];
  const char *base = GADGET_SONAME;  // dev fallback: legacy fixed name
  int base_is_fallback = 1;

  // Absolute path preferred: resolve this layer's own directory via dladdr.
  if (dladdr((void *)&load_gadget, &info) != 0 && info.dli_fname != NULL) {
    size_t n = strlen(info.dli_fname);
    if (n < sizeof(path)) {
      memcpy(path, info.dli_fname, n + 1);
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

  // The gadget starts itself from its constructor; nothing else to do here.
  void *handle = dlopen(base, RTLD_NOW | RTLD_LOCAL);
  if (handle != NULL) {
    LOGI("gadget loaded via %s", base);
  } else {
    // A plain name still resolves when the app lib dir is in the namespace
    // search path; only worth trying after a derived/absolute-path failure.
    if (base_is_fallback) {
      LOGE("dlopen(%s) failed: %s", base, dlerror());
    } else {
      handle = dlopen(GADGET_SONAME, RTLD_NOW | RTLD_LOCAL);
      if (handle != NULL)
        LOGI("gadget loaded via namespace search");
      else
        LOGE("dlopen(%s) failed: %s", GADGET_SONAME, dlerror());
    }
  }
}

__attribute__((constructor)) static void parasite_frida_ctor(void) {
  // The EGL and Vulkan loaders may both reach this library; run once either way.
  static pthread_once_t once = PTHREAD_ONCE_INIT;
  pthread_once(&once, load_gadget);
}

// ---- Vulkan layer interface (pass-through) ----------------------------------

VKAPI_ATTR VkResult VKAPI_CALL vkEnumerateInstanceLayerProperties(uint32_t *pPropertyCount,
                                                                  VkLayerProperties *pProperties) {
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
  if (pProperties == NULL || *pPropertyCount == 0) {
    *pPropertyCount = 0;
    return VK_SUCCESS;
  }
  return VK_INCOMPLETE;
}

// Returning NULL for everything except the enumerations tells the loader this
// layer wraps nothing; it proceeds to the next layer unchanged.
VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetInstanceProcAddr(VkInstance instance, const char *pName) {
  (void)instance;
  if (pName == NULL) return NULL;
  if (strcmp(pName, "vkEnumerateInstanceLayerProperties") == 0)
    return (PFN_vkVoidFunction)vkEnumerateInstanceLayerProperties;
  if (strcmp(pName, "vkEnumerateInstanceExtensionProperties") == 0)
    return (PFN_vkVoidFunction)vkEnumerateInstanceExtensionProperties;
  return NULL;
}

VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL vkGetDeviceProcAddr(VkDevice device, const char *pName) {
  (void)device;
  (void)pName;
  return NULL;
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

static parasite_next_layer_proc_fn g_gles_next;
static void *g_gles_layer_id;

void AndroidGLESLayer_Initialize(void *layer_id, parasite_next_layer_proc_fn next_layer_proc_addr) {
  g_gles_layer_id = layer_id;
  g_gles_next = next_layer_proc_addr;
}

void *AndroidGLESLayer_GetProcAddress(const char *proc_name) {
  if (g_gles_next == NULL) return NULL;
  return g_gles_next(g_gles_layer_id, proc_name);
}
