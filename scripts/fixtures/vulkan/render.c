#define VK_USE_PLATFORM_ANDROID_KHR
#include <vulkan/vulkan.h>
#include <jni.h>
#include <android/native_window_jni.h>
#include <android/log.h>
#include <stdlib.h>
#include <unistd.h>
#define CHECK(call) do { VkResult result=(call);if(result!=VK_SUCCESS) { __android_log_print(ANDROID_LOG_ERROR,"ParasiteVulkan","%s: %d",#call,result);return; } } while(0)
JNIEXPORT void JNICALL Java_com_rdcparasite_fixture_vulkan_MainActivity_render(JNIEnv *env,jclass cls,jobject object) {
 (void)cls;ANativeWindow *window=ANativeWindow_fromSurface(env,object);if(!window)return;
 const char *extensions[]={VK_KHR_SURFACE_EXTENSION_NAME,VK_KHR_ANDROID_SURFACE_EXTENSION_NAME};
 VkApplicationInfo app={.sType=VK_STRUCTURE_TYPE_APPLICATION_INFO,.pApplicationName="Parasite Vulkan Fixture",.apiVersion=VK_API_VERSION_1_0};
 VkInstanceCreateInfo instanceInfo={.sType=VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,.pApplicationInfo=&app,.enabledExtensionCount=2,.ppEnabledExtensionNames=extensions};
 VkInstance instance;CHECK(vkCreateInstance(&instanceInfo,0,&instance));
 VkAndroidSurfaceCreateInfoKHR surfaceInfo={.sType=VK_STRUCTURE_TYPE_ANDROID_SURFACE_CREATE_INFO_KHR,.window=window};
 VkSurfaceKHR surface;CHECK(vkCreateAndroidSurfaceKHR(instance,&surfaceInfo,0,&surface));
 uint32_t count=0;CHECK(vkEnumeratePhysicalDevices(instance,&count,0));if(!count)return;
 VkPhysicalDevice *devices=calloc(count,sizeof(*devices));CHECK(vkEnumeratePhysicalDevices(instance,&count,devices));VkPhysicalDevice gpu=devices[0];free(devices);
 vkGetPhysicalDeviceQueueFamilyProperties(gpu,&count,0);VkQueueFamilyProperties *families=calloc(count,sizeof(*families));vkGetPhysicalDeviceQueueFamilyProperties(gpu,&count,families);
 uint32_t family=count;for(uint32_t i=0;i<count;i++) {VkBool32 present=0;CHECK(vkGetPhysicalDeviceSurfaceSupportKHR(gpu,i,surface,&present));if(present&&(families[i].queueFlags&VK_QUEUE_GRAPHICS_BIT)){family=i;break;}}free(families);if(family==count)return;
 float priority=1;VkDeviceQueueCreateInfo queueInfo={.sType=VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,.queueFamilyIndex=family,.queueCount=1,.pQueuePriorities=&priority};
 const char *deviceExtensions[]={VK_KHR_SWAPCHAIN_EXTENSION_NAME};VkDeviceCreateInfo deviceInfo={.sType=VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,.queueCreateInfoCount=1,.pQueueCreateInfos=&queueInfo,.enabledExtensionCount=1,.ppEnabledExtensionNames=deviceExtensions};
 VkDevice device;CHECK(vkCreateDevice(gpu,&deviceInfo,0,&device));VkQueue queue;vkGetDeviceQueue(device,family,0,&queue);
 VkSurfaceCapabilitiesKHR caps;CHECK(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(gpu,surface,&caps));CHECK(vkGetPhysicalDeviceSurfaceFormatsKHR(gpu,surface,&count,0));if(!count)return;
 VkSurfaceFormatKHR *formats=calloc(count,sizeof(*formats));CHECK(vkGetPhysicalDeviceSurfaceFormatsKHR(gpu,surface,&count,formats));VkSurfaceFormatKHR format=formats[0];free(formats);
 VkExtent2D extent=caps.currentExtent;if(extent.width==UINT32_MAX){extent.width=ANativeWindow_getWidth(window);extent.height=ANativeWindow_getHeight(window);}
 uint32_t images=caps.minImageCount+1;if(caps.maxImageCount&&images>caps.maxImageCount)images=caps.maxImageCount;
 VkCompositeAlphaFlagBitsKHR alpha=VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;for(uint32_t bit=1;bit<=8;bit<<=1)if(caps.supportedCompositeAlpha&bit){alpha=bit;break;}
 VkSwapchainCreateInfoKHR swapInfo={.sType=VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,.surface=surface,.minImageCount=images,.imageFormat=format.format,.imageColorSpace=format.colorSpace,.imageExtent=extent,.imageArrayLayers=1,.imageUsage=VK_IMAGE_USAGE_TRANSFER_DST_BIT,.imageSharingMode=VK_SHARING_MODE_EXCLUSIVE,.preTransform=caps.currentTransform,.compositeAlpha=alpha,.presentMode=VK_PRESENT_MODE_FIFO_KHR,.clipped=VK_TRUE};
 VkSwapchainKHR swapchain;CHECK(vkCreateSwapchainKHR(device,&swapInfo,0,&swapchain));CHECK(vkGetSwapchainImagesKHR(device,swapchain,&count,0));VkImage *targets=calloc(count,sizeof(*targets));CHECK(vkGetSwapchainImagesKHR(device,swapchain,&count,targets));
 VkCommandPoolCreateInfo poolInfo={.sType=VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,.flags=VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,.queueFamilyIndex=family};VkCommandPool pool;CHECK(vkCreateCommandPool(device,&poolInfo,0,&pool));
 VkCommandBufferAllocateInfo alloc={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,.commandPool=pool,.level=VK_COMMAND_BUFFER_LEVEL_PRIMARY,.commandBufferCount=1};VkCommandBuffer command;CHECK(vkAllocateCommandBuffers(device,&alloc,&command));
 VkSemaphoreCreateInfo semaphoreInfo={.sType=VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};VkSemaphore acquired,complete;CHECK(vkCreateSemaphore(device,&semaphoreInfo,0,&acquired));CHECK(vkCreateSemaphore(device,&semaphoreInfo,0,&complete));
 for(unsigned frame=0;;frame++) {
  uint32_t index;CHECK(vkAcquireNextImageKHR(device,swapchain,UINT64_MAX,acquired,VK_NULL_HANDLE,&index));CHECK(vkResetCommandBuffer(command,0));
  VkCommandBufferBeginInfo begin={.sType=VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};CHECK(vkBeginCommandBuffer(command,&begin));
  VkImageSubresourceRange range={VK_IMAGE_ASPECT_COLOR_BIT,0,1,0,1};
  VkImageMemoryBarrier barrier={.sType=VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,.dstAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT,.oldLayout=VK_IMAGE_LAYOUT_UNDEFINED,.newLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,.srcQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,.dstQueueFamilyIndex=VK_QUEUE_FAMILY_IGNORED,.image=targets[index],.subresourceRange=range};
  vkCmdPipelineBarrier(command,VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,VK_PIPELINE_STAGE_TRANSFER_BIT,0,0,0,0,0,1,&barrier);
  VkClearColorValue color={{0.05f,(frame%120)/120.0f,0.8f,1.0f}};vkCmdClearColorImage(command,targets[index],VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,&color,1,&range);
  barrier.srcAccessMask=VK_ACCESS_TRANSFER_WRITE_BIT;barrier.dstAccessMask=0;barrier.oldLayout=VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;barrier.newLayout=VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;
  vkCmdPipelineBarrier(command,VK_PIPELINE_STAGE_TRANSFER_BIT,VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,0,0,0,0,0,1,&barrier);CHECK(vkEndCommandBuffer(command));
  VkPipelineStageFlags stage=VK_PIPELINE_STAGE_TRANSFER_BIT;VkSubmitInfo submit={.sType=VK_STRUCTURE_TYPE_SUBMIT_INFO,.waitSemaphoreCount=1,.pWaitSemaphores=&acquired,.pWaitDstStageMask=&stage,.commandBufferCount=1,.pCommandBuffers=&command,.signalSemaphoreCount=1,.pSignalSemaphores=&complete};CHECK(vkQueueSubmit(queue,1,&submit,VK_NULL_HANDLE));
  VkPresentInfoKHR present={.sType=VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,.waitSemaphoreCount=1,.pWaitSemaphores=&complete,.swapchainCount=1,.pSwapchains=&swapchain,.pImageIndices=&index};CHECK(vkQueuePresentKHR(queue,&present));CHECK(vkQueueWaitIdle(queue));usleep(16000);
 }
}
