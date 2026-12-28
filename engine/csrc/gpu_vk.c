// Bare-metal Vulkan 1.1 renderer for Wayland.
// Loads libvulkan.so.1 via dlopen, uses precompiled SPIR-V (`vk_shaders.h`), push constants,
// exact swapchain buffer-age tracking, incremental present damage, a 2 MB device-local image
// slab sub-allocator, and a single 256 KB shared host ring buffer for vertices & staging.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dirent.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>

#include "vk_min.h"
#include "vk_shaders.h"
#include "wl.h"

#define FIELDS 28
#define ATLAS 1024
#define RAMPS 64
#define MAX_TARGETS 64
#define MAX_SWAP 8
#define FRAMES 2
#define HOST_SLICE (64u * 1024u)
#define HOST_RING (HOST_SLICE * FRAMES * 2u) // 256 KB: [vbuf0, vbuf1, sbuf0, sbuf1]
#define SLAB_SIZE (2u * 1024u * 1024u)       // 2 MB: matches huge-page BO granularity on Xe/RADV
#define SLAB_MAX_RANGES 128
#define POOL_SETS 64

// Vulkan function pointers resolved via vkGetInstanceProcAddr / vkGetDeviceProcAddr.
static PFN_vkGetInstanceProcAddr p_gipa;
static VkResult (*p_vkCreateInstance)(const VkInstanceCreateInfo *, const void *, VkInstance *);
static void (*p_vkDestroyInstance)(VkInstance, const void *);
static VkResult (*p_vkEnumeratePhysicalDevices)(VkInstance, uint32_t *, VkPhysicalDevice *);
static void (*p_vkGetPhysicalDeviceProperties)(VkPhysicalDevice, VkPhysicalDeviceProperties *);
static void (*p_vkGetPhysicalDeviceProperties2)(VkPhysicalDevice, VkPhysicalDeviceProperties2 *);
static void (*p_vkGetPhysicalDeviceMemoryProperties)(VkPhysicalDevice, VkPhysicalDeviceMemoryProperties *);
static void (*p_vkGetPhysicalDeviceQueueFamilyProperties)(VkPhysicalDevice, uint32_t *, VkQueueFamilyProperties *);
static VkBool32 (*p_vkGetPhysicalDeviceWaylandPresentationSupportKHR)(VkPhysicalDevice, uint32_t, struct wl_display *);
static VkResult (*p_vkEnumerateDeviceExtensionProperties)(VkPhysicalDevice, const char *, uint32_t *, VkExtensionProperties *);
static VkResult (*p_vkCreateDevice)(VkPhysicalDevice, const VkDeviceCreateInfo *, const void *, VkDevice *);
static PFN_vkGetDeviceProcAddr p_gdpa;
static VkResult (*p_vkCreateWaylandSurfaceKHR)(VkInstance, const VkWaylandSurfaceCreateInfoKHR *, const void *, VkSurfaceKHR *);
static void (*p_vkDestroySurfaceKHR)(VkInstance, VkSurfaceKHR, const void *);
static VkResult (*p_vkGetPhysicalDeviceSurfaceSupportKHR)(VkPhysicalDevice, uint32_t, VkSurfaceKHR, VkBool32 *);
static VkResult (*p_vkGetPhysicalDeviceSurfaceCapabilitiesKHR)(VkPhysicalDevice, VkSurfaceKHR, VkSurfaceCapabilitiesKHR *);
static VkResult (*p_vkGetPhysicalDeviceSurfaceFormatsKHR)(VkPhysicalDevice, VkSurfaceKHR, uint32_t *, VkSurfaceFormatKHR *);
static VkResult (*p_vkGetPhysicalDeviceSurfacePresentModesKHR)(VkPhysicalDevice, VkSurfaceKHR, uint32_t *, int32_t *);

static void (*p_vkDestroyDevice)(VkDevice, const void *);
static void (*p_vkGetDeviceQueue)(VkDevice, uint32_t, uint32_t, VkQueue *);
static VkResult (*p_vkDeviceWaitIdle)(VkDevice);
static VkResult (*p_vkQueueWaitIdle)(VkQueue);
static VkResult (*p_vkQueueSubmit)(VkQueue, uint32_t, const VkSubmitInfo *, VkFence);
static VkResult (*p_vkQueuePresentKHR)(VkQueue, const VkPresentInfoKHR *);
static VkResult (*p_vkCreateSwapchainKHR)(VkDevice, const VkSwapchainCreateInfoKHR *, const void *, VkSwapchainKHR *);
static void (*p_vkDestroySwapchainKHR)(VkDevice, VkSwapchainKHR, const void *);
static VkResult (*p_vkGetSwapchainImagesKHR)(VkDevice, VkSwapchainKHR, uint32_t *, VkImage *);
static VkResult (*p_vkAcquireNextImageKHR)(VkDevice, VkSwapchainKHR, uint64_t, VkSemaphore, VkFence, uint32_t *);
static VkResult (*p_vkCreateImage)(VkDevice, const VkImageCreateInfo *, const void *, VkImage *);
static void (*p_vkDestroyImage)(VkDevice, VkImage, const void *);
static void (*p_vkGetImageMemoryRequirements)(VkDevice, VkImage, VkMemoryRequirements *);
static VkResult (*p_vkBindImageMemory)(VkDevice, VkImage, VkDeviceMemory, VkDeviceSize);
static VkResult (*p_vkCreateImageView)(VkDevice, const VkImageViewCreateInfo *, const void *, VkImageView *);
static void (*p_vkDestroyImageView)(VkDevice, VkImageView, const void *);
static VkResult (*p_vkCreateBuffer)(VkDevice, const VkBufferCreateInfo *, const void *, VkBuffer *);
static void (*p_vkDestroyBuffer)(VkDevice, VkBuffer, const void *);
static void (*p_vkGetBufferMemoryRequirements)(VkDevice, VkBuffer, VkMemoryRequirements *);
static VkResult (*p_vkBindBufferMemory)(VkDevice, VkBuffer, VkDeviceMemory, VkDeviceSize);
static VkResult (*p_vkAllocateMemory)(VkDevice, const VkMemoryAllocateInfo *, const void *, VkDeviceMemory *);
static void (*p_vkFreeMemory)(VkDevice, VkDeviceMemory, const void *);
static VkResult (*p_vkMapMemory)(VkDevice, VkDeviceMemory, VkDeviceSize, VkDeviceSize, VkFlags, void **);
static void (*p_vkUnmapMemory)(VkDevice, VkDeviceMemory);
static VkResult (*p_vkCreateSampler)(VkDevice, const VkSamplerCreateInfo *, const void *, VkSampler *);
static void (*p_vkDestroySampler)(VkDevice, VkSampler, const void *);
static VkResult (*p_vkCreateDescriptorSetLayout)(VkDevice, const VkDescriptorSetLayoutCreateInfo *, const void *, VkDescriptorSetLayout *);
static void (*p_vkDestroyDescriptorSetLayout)(VkDevice, VkDescriptorSetLayout, const void *);
static VkResult (*p_vkCreateDescriptorPool)(VkDevice, const VkDescriptorPoolCreateInfo *, const void *, VkDescriptorPool *);
static void (*p_vkDestroyDescriptorPool)(VkDevice, VkDescriptorPool, const void *);
static VkResult (*p_vkAllocateDescriptorSets)(VkDevice, const VkDescriptorSetAllocateInfo *, VkDescriptorSet *);
static VkResult (*p_vkFreeDescriptorSets)(VkDevice, VkDescriptorPool, uint32_t, const VkDescriptorSet *);
static void (*p_vkUpdateDescriptorSets)(VkDevice, uint32_t, const VkWriteDescriptorSet *, uint32_t, const void *);
static VkResult (*p_vkCreatePipelineLayout)(VkDevice, const VkPipelineLayoutCreateInfo *, const void *, VkPipelineLayout *);
static void (*p_vkDestroyPipelineLayout)(VkDevice, VkPipelineLayout, const void *);
static VkResult (*p_vkCreateRenderPass)(VkDevice, const VkRenderPassCreateInfo *, const void *, VkRenderPass *);
static void (*p_vkDestroyRenderPass)(VkDevice, VkRenderPass, const void *);
static VkResult (*p_vkCreateShaderModule)(VkDevice, const VkShaderModuleCreateInfo *, const void *, VkShaderModule *);
static void (*p_vkDestroyShaderModule)(VkDevice, VkShaderModule, const void *);
static VkResult (*p_vkCreateGraphicsPipelines)(VkDevice, VkPipelineCache, uint32_t, const VkGraphicsPipelineCreateInfo *, const void *, VkPipeline *);
static void (*p_vkDestroyPipeline)(VkDevice, VkPipeline, const void *);
static VkResult (*p_vkCreateFramebuffer)(VkDevice, const VkFramebufferCreateInfo *, const void *, VkFramebuffer *);
static void (*p_vkDestroyFramebuffer)(VkDevice, VkFramebuffer, const void *);
static VkResult (*p_vkCreateCommandPool)(VkDevice, const VkCommandPoolCreateInfo *, const void *, VkCommandPool *);
static void (*p_vkDestroyCommandPool)(VkDevice, VkCommandPool, const void *);
static VkResult (*p_vkAllocateCommandBuffers)(VkDevice, const VkCommandBufferAllocateInfo *, VkCommandBuffer *);
static VkResult (*p_vkResetCommandBuffer)(VkCommandBuffer, VkFlags);
static VkResult (*p_vkBeginCommandBuffer)(VkCommandBuffer, const VkCommandBufferBeginInfo *);
static VkResult (*p_vkEndCommandBuffer)(VkCommandBuffer);
static VkResult (*p_vkCreateFence)(VkDevice, const VkFenceCreateInfo *, const void *, VkFence *);
static void (*p_vkDestroyFence)(VkDevice, VkFence, const void *);
static VkResult (*p_vkWaitForFences)(VkDevice, uint32_t, const VkFence *, VkBool32, uint64_t);
static VkResult (*p_vkResetFences)(VkDevice, uint32_t, const VkFence *);
static VkResult (*p_vkGetFenceStatus)(VkDevice, VkFence);
static VkResult (*p_vkCreateSemaphore)(VkDevice, const VkSemaphoreCreateInfo *, const void *, VkSemaphore *);
static void (*p_vkDestroySemaphore)(VkDevice, VkSemaphore, const void *);
static void (*p_vkCmdPipelineBarrier)(VkCommandBuffer, VkFlags, VkFlags, VkFlags, uint32_t, const void *, uint32_t, const void *, uint32_t, const VkImageMemoryBarrier *);
static void (*p_vkCmdCopyBufferToImage)(VkCommandBuffer, VkBuffer, VkImage, int32_t, uint32_t, const VkBufferImageCopy *);
static void (*p_vkCmdBeginRenderPass)(VkCommandBuffer, const VkRenderPassBeginInfo *, int32_t);
static void (*p_vkCmdEndRenderPass)(VkCommandBuffer);
static void (*p_vkCmdSetViewport)(VkCommandBuffer, uint32_t, uint32_t, const VkViewport *);
static void (*p_vkCmdSetScissor)(VkCommandBuffer, uint32_t, uint32_t, const VkRect2D *);
static void (*p_vkCmdBindPipeline)(VkCommandBuffer, int32_t, VkPipeline);
static void (*p_vkCmdBindDescriptorSets)(VkCommandBuffer, int32_t, VkPipelineLayout, uint32_t, uint32_t, const VkDescriptorSet *, uint32_t, const uint32_t *);
static void (*p_vkCmdBindVertexBuffers)(VkCommandBuffer, uint32_t, uint32_t, const VkBuffer *, const VkDeviceSize *);
static void (*p_vkCmdPushConstants)(VkCommandBuffer, VkPipelineLayout, VkFlags, uint32_t, uint32_t, const void *);
static void (*p_vkCmdClearAttachments)(VkCommandBuffer, uint32_t, const VkClearAttachment *, uint32_t, const VkClearRect *);
static void (*p_vkCmdDraw)(VkCommandBuffer, uint32_t, uint32_t, uint32_t, uint32_t);

typedef struct { VkDeviceSize off, len; } FreeRange;

typedef struct {
    VkDeviceMemory mem;
    uint32_t mem_type;
    uint32_t live;
    int pinned;
    uint32_t nfree;
    FreeRange free_list[SLAB_MAX_RANGES];
} ImgSlab;

typedef struct {
    int32_t slab; // >= 0: sub-allocated from slabs[slab]; -1: dedicated `mem`
    VkDeviceMemory mem;
    VkDeviceSize off, size;
} ImgMem;

typedef struct {
    VkImage image;
    VkImageView view;
    ImgMem mem;
    VkDescriptorPool pool;
    VkDescriptorSet set;
    int32_t w, h;
    int alive;
    int initialized;
} Tex;

typedef struct {
    VkImage image;
    VkImageView view;
    ImgMem mem;
    VkDescriptorPool pool;
    VkDescriptorSet set;
    uint64_t retire_seq;
} Trash;

typedef struct {
    VkDescriptorPool pool;
    uint32_t used;
} PoolNode;

typedef struct {
    VkSurfaceKHR surface;
    VkSwapchainKHR swapchain;
    int32_t w, h;
    int32_t format;
    uint32_t img_count;
    VkImage imgs[MAX_SWAP];
    VkImageView views[MAX_SWAP];
    VkFramebuffer fbs[MAX_SWAP];
    uint64_t img_frame[MAX_SWAP];
    VkSemaphore render_sem[MAX_SWAP];
    uint64_t frame_seq;
    uint32_t cur_img;
    int recreate;
} VkTarget;

typedef struct {
    VkCommandBuffer cmd;
    VkFence fence;
    VkSemaphore acquire_sem;
    // Transient overflow buffers used only if a single frame exceeds HOST_SLICE (64 KB).
    VkBuffer vbuf_big;
    VkDeviceMemory vmem_big;
    void *vmap_big;
    size_t vcap_big;
    VkBuffer sbuf_big;
    VkDeviceMemory smem_big;
    void *smap_big;
    size_t scap_big;
    uint64_t seq;
} FrameSlot;

enum { OP_CLEAR = 1, OP_DRAW = 2, OP_SPLIT_UPLOAD = 3 };
enum { UP_IMAGE = 1, UP_ATLAS = 2, UP_RAMP = 3 };

typedef struct {
    int kind;
    uint32_t image_id; // 1-based for UP_IMAGE
    int32_t x, y, w, h;
    size_t off, len;
    int in_order; // 1 if cannot be hoisted before the first render pass
} Upload;

typedef struct {
    float mold[4];
    float size[2];
    float mold_radius;
    float _pad;
} Push;

typedef struct {
    int kind;
    union {
        struct { int32_t x, y, w, h; } clear;
        struct { uint32_t first, count, image; float mold[4]; float mold_radius; } draw;
        struct { size_t up_index; } split;
    };
} Op;

static void *vk_lib;
static VkInstance instance;
static VkPhysicalDevice phys;
static VkDevice device;
static VkQueue queue;
static uint32_t queue_family;
static VkPhysicalDeviceMemoryProperties mem_props;
static int has_incremental;
static char drm_node[64];

static VkSampler sampler;
static VkDescriptorSetLayout set0_layout, set1_layout;
static VkDescriptorPool set0_pool;
static VkDescriptorSet set0;
static VkPipelineLayout pipe_layout;
static VkRenderPass render_pass;
static VkPipeline pipeline;
static int32_t pipe_format;
static VkCommandPool cmd_pool;

// Single shared 256 KB host-visible ring buffer for vertices & staging.
static VkBuffer host_buf;
static VkDeviceMemory host_mem;
static uint8_t *host_map;

// 2 MB device-local slabs shared by atlas, ramps, dummy, and dynamic images.
static ImgSlab *slabs;
static size_t slabs_len, slabs_cap;

static VkImage atlas_img, ramps_img, dummy_img;
static VkImageView atlas_view, ramps_view, dummy_view;
static ImgMem atlas_mem, ramps_mem, dummy_mem;
static int atlas_init, ramps_init, dummy_init;
static VkDescriptorPool dummy_pool;
static VkDescriptorSet dummy_set;

static FrameSlot frames[FRAMES];
static uint32_t frame_cursor;
static uint64_t submit_seq;
static int cur_slot = -1;
static int32_t cur_target = -1;

static VkTarget targets[MAX_TARGETS];

static Tex *images;
static size_t images_len, images_cap;
static PoolNode *pools;
static size_t pools_len, pools_cap;
static Trash *trash;
static size_t trash_len, trash_cap;

// Per-frame recorded state (CPU-side, tiny).
static Op *ops;
static size_t ops_len, ops_cap;
static float *vdata;
static size_t vdata_len, vdata_cap;
static Upload *uploads;
static size_t uploads_len, uploads_cap;
static uint8_t *up_bytes;
static size_t up_bytes_len, up_bytes_cap;
static float cur_mold[4];
static float cur_mold_radius;
static int has_draw_op;
static int32_t frame_atlas_y;
static uint64_t frame_ramp_mask;

static int say(uint8_t *out, size_t n, const char *text) {
    size_t len = strlen(text);
    if (len > n) len = n;
    memcpy(out, text, len);
    return (int)len;
}

static uint32_t find_mem(uint32_t bits, VkFlags want, VkFlags fallback) {
    for (uint32_t i = 0; i < mem_props.memoryTypeCount; i++) {
        if ((bits & (1u << i)) && (mem_props.memoryTypes[i].propertyFlags & want) == want) return i;
    }
    for (uint32_t i = 0; i < mem_props.memoryTypeCount; i++) {
        if ((bits & (1u << i)) && (mem_props.memoryTypes[i].propertyFlags & fallback) == fallback) return i;
    }
    return UINT32_MAX;
}

static int make_buffer(size_t size, VkFlags usage, VkFlags mem_want, VkFlags mem_fb,
                       VkBuffer *buf, VkDeviceMemory *mem, void **map) {
    VkBufferCreateInfo bci = {
        .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
        .size = size, .usage = usage, .sharingMode = VK_SHARING_MODE_EXCLUSIVE,
    };
    if (p_vkCreateBuffer(device, &bci, NULL, buf) != VK_SUCCESS) return -1;
    VkMemoryRequirements req;
    p_vkGetBufferMemoryRequirements(device, *buf, &req);
    uint32_t mt = find_mem(req.memoryTypeBits, mem_want, mem_fb);
    if (mt == UINT32_MAX) { p_vkDestroyBuffer(device, *buf, NULL); *buf = 0; return -1; }
    VkMemoryAllocateInfo mai = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
        .allocationSize = req.size, .memoryTypeIndex = mt,
    };
    if (p_vkAllocateMemory(device, &mai, NULL, mem) != VK_SUCCESS) {
        p_vkDestroyBuffer(device, *buf, NULL); *buf = 0; return -1;
    }
    if (p_vkBindBufferMemory(device, *buf, *mem, 0) != VK_SUCCESS ||
        p_vkMapMemory(device, *mem, 0, size, 0, map) != VK_SUCCESS) {
        p_vkFreeMemory(device, *mem, NULL); *mem = 0;
        p_vkDestroyBuffer(device, *buf, NULL); *buf = 0;
        return -1;
    }
    return 0;
}

static void free_buffer(VkBuffer *buf, VkDeviceMemory *mem, void **map, size_t *cap) {
    if (*map) { p_vkUnmapMemory(device, *mem); *map = NULL; }
    if (*buf) { p_vkDestroyBuffer(device, *buf, NULL); *buf = 0; }
    if (*mem) { p_vkFreeMemory(device, *mem, NULL); *mem = 0; }
    *cap = 0;
}

static int slab_carve(ImgSlab *s, VkDeviceSize size, VkDeviceSize align, VkDeviceSize *out_off) {
    if (!align) align = 1;
    for (uint32_t i = 0; i < s->nfree; i++) {
        VkDeviceSize start = (s->free_list[i].off + align - 1) & ~(align - 1);
        VkDeviceSize end = s->free_list[i].off + s->free_list[i].len;
        if (start + size > end) continue;
        VkDeviceSize lead = start - s->free_list[i].off;
        VkDeviceSize tail = end - (start + size);
        if (lead && tail && s->nfree >= SLAB_MAX_RANGES) continue;
        if (lead && tail) {
            memmove(&s->free_list[i + 2], &s->free_list[i + 1], (s->nfree - i - 1) * sizeof(FreeRange));
            s->free_list[i] = (FreeRange){s->free_list[i].off, lead};
            s->free_list[i + 1] = (FreeRange){start + size, tail};
            s->nfree++;
        } else if (lead) {
            s->free_list[i].len = lead;
        } else if (tail) {
            s->free_list[i] = (FreeRange){start + size, tail};
        } else {
            memmove(&s->free_list[i], &s->free_list[i + 1], (s->nfree - i - 1) * sizeof(FreeRange));
            s->nfree--;
        }
        s->live++;
        *out_off = start;
        return 0;
    }
    return -1;
}

static int img_mem_alloc(VkMemoryRequirements req, int pinned, ImgMem *out) {
    if (req.size <= SLAB_SIZE / 2) {
        for (size_t i = 0; i < slabs_len; i++) {
            if (!slabs[i].mem || !(req.memoryTypeBits & (1u << slabs[i].mem_type))) continue;
            VkDeviceSize off = 0;
            if (slab_carve(&slabs[i], req.size, req.alignment, &off) == 0) {
                if (pinned) slabs[i].pinned = 1;
                *out = (ImgMem){.slab = (int32_t)i, .mem = slabs[i].mem, .off = off, .size = req.size};
                return 0;
            }
        }
        uint32_t mt = find_mem(req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, 0);
        if (mt == UINT32_MAX) return -1;
        VkMemoryAllocateInfo mai = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = SLAB_SIZE, .memoryTypeIndex = mt};
        VkDeviceMemory mem = 0;
        if (p_vkAllocateMemory(device, &mai, NULL, &mem) != VK_SUCCESS) return -1;
        size_t idx = SIZE_MAX;
        for (size_t i = 0; i < slabs_len; i++) if (!slabs[i].mem) { idx = i; break; }
        if (idx == SIZE_MAX) {
            if (slabs_len == slabs_cap) {
                size_t nc = slabs_cap ? slabs_cap * 2 : 4;
                ImgSlab *ns = realloc(slabs, nc * sizeof *ns);
                if (!ns) { p_vkFreeMemory(device, mem, NULL); return -1; }
                slabs = ns; slabs_cap = nc;
            }
            idx = slabs_len++;
        }
        slabs[idx] = (ImgSlab){.mem = mem, .mem_type = mt, .live = 0, .pinned = pinned, .nfree = 1};
        slabs[idx].free_list[0] = (FreeRange){0, SLAB_SIZE};
        VkDeviceSize off = 0;
        slab_carve(&slabs[idx], req.size, req.alignment, &off);
        *out = (ImgMem){.slab = (int32_t)idx, .mem = mem, .off = off, .size = req.size};
        return 0;
    }
    uint32_t mt = find_mem(req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, 0);
    if (mt == UINT32_MAX) return -1;
    VkMemoryAllocateInfo mai = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = req.size, .memoryTypeIndex = mt};
    VkDeviceMemory mem = 0;
    if (p_vkAllocateMemory(device, &mai, NULL, &mem) != VK_SUCCESS) return -1;
    *out = (ImgMem){.slab = -1, .mem = mem, .off = 0, .size = req.size};
    return 0;
}

static void img_mem_free(ImgMem m) {
    if (!m.mem) return;
    if (m.slab < 0) {
        p_vkFreeMemory(device, m.mem, NULL);
        return;
    }
    if ((size_t)m.slab >= slabs_len || !slabs[m.slab].mem) return;
    ImgSlab *s = &slabs[m.slab];
    if (s->live > 0) s->live--;
    if (s->live == 0 && !s->pinned) {
        p_vkFreeMemory(device, s->mem, NULL);
        *s = (ImgSlab){0};
        return;
    }
    uint32_t at = 0;
    while (at < s->nfree && s->free_list[at].off < m.off) at++;
    if (at > 0 && s->free_list[at - 1].off + s->free_list[at - 1].len == m.off) {
        s->free_list[at - 1].len += m.size;
        if (at < s->nfree && s->free_list[at - 1].off + s->free_list[at - 1].len == s->free_list[at].off) {
            s->free_list[at - 1].len += s->free_list[at].len;
            memmove(&s->free_list[at], &s->free_list[at + 1], (s->nfree - at - 1) * sizeof(FreeRange));
            s->nfree--;
        }
    } else if (at < s->nfree && m.off + m.size == s->free_list[at].off) {
        s->free_list[at].off = m.off;
        s->free_list[at].len += m.size;
    } else if (s->nfree < SLAB_MAX_RANGES) {
        memmove(&s->free_list[at + 1], &s->free_list[at], (s->nfree - at) * sizeof(FreeRange));
        s->free_list[at] = (FreeRange){m.off, m.size};
        s->nfree++;
    }
}

static int make_image(int32_t w, int32_t h, int32_t format, int pinned, VkImage *img, VkImageView *view, ImgMem *mem) {
    VkImageCreateInfo ici = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .imageType = VK_IMAGE_TYPE_2D, .format = format,
        .extent = {(uint32_t)w, (uint32_t)h, 1}, .mipLevels = 1, .arrayLayers = 1,
        .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL,
        .usage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_SAMPLED_BIT,
        .sharingMode = VK_SHARING_MODE_EXCLUSIVE, .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED,
    };
    if (p_vkCreateImage(device, &ici, NULL, img) != VK_SUCCESS) return -1;
    VkMemoryRequirements req;
    p_vkGetImageMemoryRequirements(device, *img, &req);
    if (img_mem_alloc(req, pinned, mem) < 0) { p_vkDestroyImage(device, *img, NULL); *img = 0; return -1; }
    if (p_vkBindImageMemory(device, *img, mem->mem, mem->off) != VK_SUCCESS) {
        img_mem_free(*mem); *mem = (ImgMem){0};
        p_vkDestroyImage(device, *img, NULL); *img = 0;
        return -1;
    }
    VkImageViewCreateInfo vci = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
        .image = *img, .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = format,
        .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1},
    };
    if (p_vkCreateImageView(device, &vci, NULL, view) != VK_SUCCESS) {
        img_mem_free(*mem); *mem = (ImgMem){0};
        p_vkDestroyImage(device, *img, NULL); *img = 0;
        return -1;
    }
    return 0;
}

static int alloc_set1(VkImageView view, VkDescriptorPool *out_pool, VkDescriptorSet *out_set) {
    PoolNode *p = NULL;
    for (size_t i = 0; i < pools_len; i++) {
        if (pools[i].used < POOL_SETS) { p = &pools[i]; break; }
    }
    if (!p) {
        if (pools_len == pools_cap) {
            size_t nc = pools_cap ? pools_cap * 2 : 4;
            PoolNode *np = realloc(pools, nc * sizeof *np);
            if (!np) return -1;
            pools = np; pools_cap = nc;
        }
        VkDescriptorPoolSize sz = {VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, POOL_SETS};
        VkDescriptorPoolCreateInfo pci = {
            .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO,
            .flags = VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT,
            .maxSets = POOL_SETS, .poolSizeCount = 1, .pPoolSizes = &sz,
        };
        VkDescriptorPool dp = 0;
        if (p_vkCreateDescriptorPool(device, &pci, NULL, &dp) != VK_SUCCESS) return -1;
        pools[pools_len] = (PoolNode){.pool = dp, .used = 0};
        p = &pools[pools_len++];
    }
    VkDescriptorSetAllocateInfo ai = {
        .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO,
        .descriptorPool = p->pool, .descriptorSetCount = 1, .pSetLayouts = &set1_layout,
    };
    VkDescriptorSet ds = 0;
    if (p_vkAllocateDescriptorSets(device, &ai, &ds) != VK_SUCCESS) return -1;
    p->used++;
    VkDescriptorImageInfo dii = {.sampler = sampler, .imageView = view, .imageLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
    VkWriteDescriptorSet w = {
        .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET,
        .dstSet = ds, .dstBinding = 0, .descriptorCount = 1,
        .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .pImageInfo = &dii,
    };
    p_vkUpdateDescriptorSets(device, 1, &w, 0, NULL);
    *out_pool = p->pool;
    *out_set = ds;
    return 0;
}

static void free_set1(VkDescriptorPool pool, VkDescriptorSet set) {
    if (!pool || !set) return;
    p_vkFreeDescriptorSets(device, pool, 1, &set);
    for (size_t i = 0; i < pools_len; i++) {
        if (pools[i].pool == pool && pools[i].used > 0) { pools[i].used--; break; }
    }
}

static uint64_t completed_seq(void) {
    uint64_t done = submit_seq;
    for (int i = 0; i < FRAMES; i++) {
        if (frames[i].seq > 0 && p_vkGetFenceStatus(device, frames[i].fence) == VK_NOT_READY) {
            if (frames[i].seq - 1 < done) done = frames[i].seq - 1;
        }
    }
    return done;
}

static void sweep_trash(int force) {
    if (!trash_len) return;
    uint64_t done = force ? UINT64_MAX : completed_seq();
    size_t w = 0;
    for (size_t i = 0; i < trash_len; i++) {
        if (trash[i].retire_seq <= done) {
            free_set1(trash[i].pool, trash[i].set);
            if (trash[i].view) p_vkDestroyImageView(device, trash[i].view, NULL);
            if (trash[i].image) p_vkDestroyImage(device, trash[i].image, NULL);
            img_mem_free(trash[i].mem);
        } else {
            trash[w++] = trash[i];
        }
    }
    trash_len = w;
}

static void destroy_swapchain(VkTarget *t) {
    if (!t->swapchain) return;
    p_vkQueueWaitIdle(queue);
    for (uint32_t i = 0; i < t->img_count; i++) {
        if (t->fbs[i]) p_vkDestroyFramebuffer(device, t->fbs[i], NULL);
        if (t->views[i]) p_vkDestroyImageView(device, t->views[i], NULL);
        if (t->render_sem[i]) p_vkDestroySemaphore(device, t->render_sem[i], NULL);
    }
    p_vkDestroySwapchainKHR(device, t->swapchain, NULL);
    t->swapchain = 0;
    t->img_count = 0;
    t->recreate = 0;
    memset(t->imgs, 0, sizeof t->imgs);
    memset(t->views, 0, sizeof t->views);
    memset(t->fbs, 0, sizeof t->fbs);
    memset(t->img_frame, 0, sizeof t->img_frame);
    memset(t->render_sem, 0, sizeof t->render_sem);
}

static int ensure_pipeline(int32_t format) {
    if (pipeline && pipe_format == format) return 0;
    if (pipeline) { p_vkDestroyPipeline(device, pipeline, NULL); pipeline = 0; }
    if (render_pass) { p_vkDestroyRenderPass(device, render_pass, NULL); render_pass = 0; }

    VkAttachmentDescription att = {
        .format = format, .samples = VK_SAMPLE_COUNT_1_BIT,
        .loadOp = VK_ATTACHMENT_LOAD_OP_LOAD, .storeOp = VK_ATTACHMENT_STORE_OP_STORE,
        .stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE, .stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .initialLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
        .finalLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
    };
    VkAttachmentReference ref = {0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
    VkSubpassDescription sub = {
        .pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS,
        .colorAttachmentCount = 1, .pColorAttachments = &ref,
    };
    VkSubpassDependency dep = {
        .srcSubpass = VK_SUBPASS_EXTERNAL, .dstSubpass = 0,
        .srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | VK_PIPELINE_STAGE_TRANSFER_BIT,
        .dstStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
        .srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_TRANSFER_WRITE_BIT,
        .dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_READ_BIT | VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_SHADER_READ_BIT,
    };
    VkRenderPassCreateInfo rpci = {
        .sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
        .attachmentCount = 1, .pAttachments = &att,
        .subpassCount = 1, .pSubpasses = &sub,
        .dependencyCount = 1, .pDependencies = &dep,
    };
    if (p_vkCreateRenderPass(device, &rpci, NULL, &render_pass) != VK_SUCCESS) return -1;

    VkShaderModule vs = 0, fs = 0;
    VkShaderModuleCreateInfo vsci = {.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = sizeof vk_vert_spv, .pCode = vk_vert_spv};
    VkShaderModuleCreateInfo fsci = {.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = sizeof vk_frag_spv, .pCode = vk_frag_spv};
    if (p_vkCreateShaderModule(device, &vsci, NULL, &vs) != VK_SUCCESS ||
        p_vkCreateShaderModule(device, &fsci, NULL, &fs) != VK_SUCCESS) {
        if (vs) p_vkDestroyShaderModule(device, vs, NULL);
        if (fs) p_vkDestroyShaderModule(device, fs, NULL);
        return -1;
    }

    VkPipelineShaderStageCreateInfo stages[2] = {
        {.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_VERTEX_BIT, .module = vs, .pName = "main"},
        {.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_FRAGMENT_BIT, .module = fs, .pName = "main"},
    };
    VkVertexInputBindingDescription bind = {0, FIELDS * 4, VK_VERTEX_INPUT_RATE_INSTANCE};
    VkVertexInputAttributeDescription attrs[7];
    for (uint32_t i = 0; i < 7; i++) {
        attrs[i] = (VkVertexInputAttributeDescription){i, 0, VK_FORMAT_R32G32B32A32_SFLOAT, i * 16};
    }
    VkPipelineVertexInputStateCreateInfo vi = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO,
        .vertexBindingDescriptionCount = 1, .pVertexBindingDescriptions = &bind,
        .vertexAttributeDescriptionCount = 7, .pVertexAttributeDescriptions = attrs,
    };
    VkPipelineInputAssemblyStateCreateInfo ia = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
        .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP,
    };
    VkPipelineViewportStateCreateInfo vp = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO,
        .viewportCount = 1, .scissorCount = 1,
    };
    VkPipelineRasterizationStateCreateInfo rs = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO,
        .polygonMode = VK_POLYGON_MODE_FILL, .cullMode = VK_CULL_MODE_NONE,
        .frontFace = VK_FRONT_FACE_COUNTER_CLOCKWISE, .lineWidth = 1.0f,
    };
    VkPipelineMultisampleStateCreateInfo ms = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO,
        .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT,
    };
    VkPipelineColorBlendAttachmentState ba = {
        .blendEnable = VK_TRUE,
        .srcColorBlendFactor = VK_BLEND_FACTOR_ONE, .dstColorBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA, .colorBlendOp = VK_BLEND_OP_ADD,
        .srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE, .dstAlphaBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA, .alphaBlendOp = VK_BLEND_OP_ADD,
        .colorWriteMask = 0xf,
    };
    VkPipelineColorBlendStateCreateInfo cb = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
        .attachmentCount = 1, .pAttachments = &ba,
    };
    static const int32_t dyns[2] = {VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR};
    VkPipelineDynamicStateCreateInfo ds = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO,
        .dynamicStateCount = 2, .pDynamicStates = dyns,
    };
    VkGraphicsPipelineCreateInfo gpci = {
        .sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
        .stageCount = 2, .pStages = stages,
        .pVertexInputState = &vi, .pInputAssemblyState = &ia,
        .pViewportState = &vp, .pRasterizationState = &rs,
        .pMultisampleState = &ms, .pColorBlendState = &cb, .pDynamicState = &ds,
        .layout = pipe_layout, .renderPass = render_pass, .subpass = 0, .basePipelineIndex = -1,
    };
    VkResult r = p_vkCreateGraphicsPipelines(device, 0, 1, &gpci, NULL, &pipeline);
    p_vkDestroyShaderModule(device, vs, NULL);
    p_vkDestroyShaderModule(device, fs, NULL);
    if (r != VK_SUCCESS) return -1;
    pipe_format = format;
    return 0;
}

static int create_swapchain(VkTarget *t, int32_t w, int32_t h) {
    destroy_swapchain(t);
    VkSurfaceCapabilitiesKHR caps;
    if (p_vkGetPhysicalDeviceSurfaceCapabilitiesKHR(phys, t->surface, &caps) != VK_SUCCESS) return -1;

    uint32_t fmt_n = 0;
    p_vkGetPhysicalDeviceSurfaceFormatsKHR(phys, t->surface, &fmt_n, NULL);
    if (!fmt_n) return -1;
    VkSurfaceFormatKHR fmts[32];
    if (fmt_n > 32) fmt_n = 32;
    p_vkGetPhysicalDeviceSurfaceFormatsKHR(phys, t->surface, &fmt_n, fmts);
    int32_t fmt = fmts[0].format, cs = fmts[0].colorSpace;
    for (uint32_t i = 0; i < fmt_n; i++) {
        if (fmts[i].format == VK_FORMAT_B8G8R8A8_UNORM && fmts[i].colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
            fmt = fmts[i].format; cs = fmts[i].colorSpace; break;
        }
        if (fmts[i].format == VK_FORMAT_R8G8B8A8_UNORM && fmts[i].colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
            fmt = fmts[i].format; cs = fmts[i].colorSpace;
        }
    }
    if (ensure_pipeline(fmt) < 0) return -1;

    uint32_t pm_n = 0;
    p_vkGetPhysicalDeviceSurfacePresentModesKHR(phys, t->surface, &pm_n, NULL);
    int32_t pms[16];
    if (pm_n > 16) pm_n = 16;
    p_vkGetPhysicalDeviceSurfacePresentModesKHR(phys, t->surface, &pm_n, pms);
    int32_t mode = VK_PRESENT_MODE_FIFO_KHR;
    for (uint32_t i = 0; i < pm_n; i++) {
        if (pms[i] == VK_PRESENT_MODE_IMMEDIATE_KHR) { mode = VK_PRESENT_MODE_IMMEDIATE_KHR; break; }
        if (pms[i] == VK_PRESENT_MODE_MAILBOX_KHR) mode = VK_PRESENT_MODE_MAILBOX_KHR;
    }

    uint32_t count = caps.minImageCount;
    if (count < 2) count = 2;
    if (caps.maxImageCount > 0 && count > caps.maxImageCount) count = caps.maxImageCount;
    if (count > MAX_SWAP) count = MAX_SWAP;

    int32_t alpha = (caps.supportedCompositeAlpha & VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR)
                        ? VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR
                        : VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;

    uint32_t ew = (uint32_t)w, eh = (uint32_t)h;
    if (ew < caps.minImageExtent.width) ew = caps.minImageExtent.width;
    if (eh < caps.minImageExtent.height) eh = caps.minImageExtent.height;
    if (caps.maxImageExtent.width && ew > caps.maxImageExtent.width) ew = caps.maxImageExtent.width;
    if (caps.maxImageExtent.height && eh > caps.maxImageExtent.height) eh = caps.maxImageExtent.height;

    VkSwapchainCreateInfoKHR sci = {
        .sType = VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
        .surface = t->surface, .minImageCount = count,
        .imageFormat = fmt, .imageColorSpace = cs,
        .imageExtent = {ew, eh}, .imageArrayLayers = 1,
        .imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,
        .imageSharingMode = VK_SHARING_MODE_EXCLUSIVE,
        .preTransform = (caps.currentTransform ? caps.currentTransform : VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR),
        .compositeAlpha = alpha, .presentMode = mode, .clipped = VK_FALSE,
    };
    if (p_vkCreateSwapchainKHR(device, &sci, NULL, &t->swapchain) != VK_SUCCESS) return -1;

    uint32_t n = 0;
    p_vkGetSwapchainImagesKHR(device, t->swapchain, &n, NULL);
    if (n > MAX_SWAP) n = MAX_SWAP;
    if (p_vkGetSwapchainImagesKHR(device, t->swapchain, &n, t->imgs) != VK_SUCCESS) {
        destroy_swapchain(t); return -1;
    }
    t->img_count = n;
    t->w = w;
    t->h = h;
    t->format = fmt;
    VkSemaphoreCreateInfo sem_ci = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    for (uint32_t i = 0; i < n; i++) {
        VkImageViewCreateInfo vci = {
            .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
            .image = t->imgs[i], .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = fmt,
            .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1},
        };
        VkFramebufferCreateInfo fbci = {
            .sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
            .renderPass = render_pass, .attachmentCount = 1, .pAttachments = &t->views[i],
            .width = (uint32_t)w, .height = (uint32_t)h, .layers = 1,
        };
        if (p_vkCreateImageView(device, &vci, NULL, &t->views[i]) != VK_SUCCESS ||
            p_vkCreateFramebuffer(device, &fbci, NULL, &t->fbs[i]) != VK_SUCCESS ||
            p_vkCreateSemaphore(device, &sem_ci, NULL, &t->render_sem[i]) != VK_SUCCESS) {
            destroy_swapchain(t); return -1;
        }
        t->img_frame[i] = 0;
    }
    return 0;
}

static void resolve_drm_node(int64_t major_num, int64_t minor_num) {
    drm_node[0] = '\0';
    DIR *d = opendir("/dev/dri");
    if (!d) return;
    struct dirent *e;
    dev_t want = makedev((unsigned)major_num, (unsigned)minor_num);
    while ((e = readdir(d))) {
        if (strncmp(e->d_name, "renderD", 7) != 0) continue;
        char path[64];
        snprintf(path, sizeof path, "/dev/dri/%s", e->d_name);
        struct stat st;
        if (stat(path, &st) == 0 && S_ISCHR(st.st_mode) && st.st_rdev == want) {
            memcpy(drm_node, path, sizeof drm_node);
            break;
        }
    }
    closedir(d);
}

void vk_gpu_close(void) {
    if (device) {
        p_vkDeviceWaitIdle(device);
        for (int i = 0; i < MAX_TARGETS; i++) {
            destroy_swapchain(&targets[i]);
            if (targets[i].surface) p_vkDestroySurfaceKHR(instance, targets[i].surface, NULL);
            targets[i] = (VkTarget){0};
        }
        sweep_trash(1);
        for (size_t i = 0; i < images_len; i++) {
            if (!images[i].alive) continue;
            free_set1(images[i].pool, images[i].set);
            if (images[i].view) p_vkDestroyImageView(device, images[i].view, NULL);
            if (images[i].image) p_vkDestroyImage(device, images[i].image, NULL);
            img_mem_free(images[i].mem);
        }
        free(images); images = NULL; images_len = images_cap = 0;
        free(trash); trash = NULL; trash_len = trash_cap = 0;
        for (size_t i = 0; i < pools_len; i++) p_vkDestroyDescriptorPool(device, pools[i].pool, NULL);
        free(pools); pools = NULL; pools_len = pools_cap = 0;

        for (int i = 0; i < FRAMES; i++) {
            free_buffer(&frames[i].vbuf_big, &frames[i].vmem_big, &frames[i].vmap_big, &frames[i].vcap_big);
            free_buffer(&frames[i].sbuf_big, &frames[i].smem_big, &frames[i].smap_big, &frames[i].scap_big);
            if (frames[i].fence) p_vkDestroyFence(device, frames[i].fence, NULL);
            if (frames[i].acquire_sem) p_vkDestroySemaphore(device, frames[i].acquire_sem, NULL);
            frames[i] = (FrameSlot){0};
        }
        size_t ring_cap = HOST_RING;
        void *rm = host_map;
        free_buffer(&host_buf, &host_mem, &rm, &ring_cap);
        host_map = NULL;

        if (cmd_pool) p_vkDestroyCommandPool(device, cmd_pool, NULL);
        if (pipeline) p_vkDestroyPipeline(device, pipeline, NULL);
        if (render_pass) p_vkDestroyRenderPass(device, render_pass, NULL);
        if (pipe_layout) p_vkDestroyPipelineLayout(device, pipe_layout, NULL);
        if (set0_pool) p_vkDestroyDescriptorPool(device, set0_pool, NULL);
        if (dummy_pool) p_vkDestroyDescriptorPool(device, dummy_pool, NULL);
        if (set0_layout) p_vkDestroyDescriptorSetLayout(device, set0_layout, NULL);
        if (set1_layout) p_vkDestroyDescriptorSetLayout(device, set1_layout, NULL);
        if (sampler) p_vkDestroySampler(device, sampler, NULL);

        if (atlas_view) p_vkDestroyImageView(device, atlas_view, NULL);
        if (atlas_img) p_vkDestroyImage(device, atlas_img, NULL);
        if (ramps_view) p_vkDestroyImageView(device, ramps_view, NULL);
        if (ramps_img) p_vkDestroyImage(device, ramps_img, NULL);
        if (dummy_view) p_vkDestroyImageView(device, dummy_view, NULL);
        if (dummy_img) p_vkDestroyImage(device, dummy_img, NULL);
        for (size_t i = 0; i < slabs_len; i++) {
            if (slabs[i].mem) p_vkFreeMemory(device, slabs[i].mem, NULL);
        }
        free(slabs); slabs = NULL; slabs_len = slabs_cap = 0;

        p_vkDestroyDevice(device, NULL);
    }
    if (instance) p_vkDestroyInstance(instance, NULL);

    instance = NULL; phys = NULL; device = NULL; queue = NULL;
    sampler = 0; set0_layout = set1_layout = 0; set0_pool = dummy_pool = 0; set0 = dummy_set = 0;
    pipe_layout = 0; render_pass = 0; pipeline = 0; pipe_format = 0; cmd_pool = 0;
    atlas_img = ramps_img = dummy_img = 0;
    atlas_view = ramps_view = dummy_view = 0;
    atlas_mem = ramps_mem = dummy_mem = (ImgMem){0};
    atlas_init = ramps_init = dummy_init = 0;
    has_incremental = 0; drm_node[0] = '\0';
    frame_cursor = 0; submit_seq = 0; cur_slot = -1; cur_target = -1;

    free(ops); ops = NULL; ops_len = ops_cap = 0;
    free(vdata); vdata = NULL; vdata_len = vdata_cap = 0;
    free(uploads); uploads = NULL; uploads_len = uploads_cap = 0;
    free(up_bytes); up_bytes = NULL; up_bytes_len = up_bytes_cap = 0;
}

static int vk_fail(uint8_t *out, size_t n, const char *why) {
    vk_gpu_close();
    return -say(out, n, why);
}

int32_t vk_gpu_open(uint8_t *out, size_t n) {
    if (!vk_lib) vk_lib = dlopen("libvulkan.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!vk_lib) return -say(out, n, "libvulkan.so.1 is missing");
    p_gipa = (PFN_vkGetInstanceProcAddr)dlsym(vk_lib, "vkGetInstanceProcAddr");
    if (!p_gipa) return -say(out, n, "vkGetInstanceProcAddr is missing");
    p_vkCreateInstance = (void *)p_gipa(NULL, "vkCreateInstance");
    if (!p_vkCreateInstance) return -say(out, n, "vkCreateInstance is missing");

    VkApplicationInfo ai = {
        .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO,
        .pApplicationName = "bloodshell", .apiVersion = VK_MAKE_VERSION(1, 1, 0),
    };
    static const char *const inst_exts[] = {"VK_KHR_surface", "VK_KHR_wayland_surface"};
    VkInstanceCreateInfo ici = {
        .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
        .pApplicationInfo = &ai,
        .enabledExtensionCount = 2, .ppEnabledExtensionNames = inst_exts,
    };
    if (p_vkCreateInstance(&ici, NULL, &instance) != VK_SUCCESS) return -say(out, n, "Vulkan instance failed");

#define INST_FN(f) if (!(p_##f = (void *)p_gipa(instance, #f))) return vk_fail(out, n, #f " is missing");
    INST_FN(vkDestroyInstance)
    INST_FN(vkEnumeratePhysicalDevices)
    INST_FN(vkGetPhysicalDeviceProperties)
    INST_FN(vkGetPhysicalDeviceMemoryProperties)
    INST_FN(vkGetPhysicalDeviceQueueFamilyProperties)
    INST_FN(vkGetPhysicalDeviceWaylandPresentationSupportKHR)
    INST_FN(vkEnumerateDeviceExtensionProperties)
    INST_FN(vkCreateDevice)
    INST_FN(vkCreateWaylandSurfaceKHR)
    INST_FN(vkDestroySurfaceKHR)
    INST_FN(vkGetPhysicalDeviceSurfaceSupportKHR)
    INST_FN(vkGetPhysicalDeviceSurfaceCapabilitiesKHR)
    INST_FN(vkGetPhysicalDeviceSurfaceFormatsKHR)
    INST_FN(vkGetPhysicalDeviceSurfacePresentModesKHR)
#undef INST_FN
    p_vkGetPhysicalDeviceProperties2 = (void *)p_gipa(instance, "vkGetPhysicalDeviceProperties2");
    p_gdpa = (PFN_vkGetDeviceProcAddr)p_gipa(instance, "vkGetDeviceProcAddr");
    if (!p_gdpa) return vk_fail(out, n, "vkGetDeviceProcAddr is missing");

    uint32_t dev_n = 0;
    p_vkEnumeratePhysicalDevices(instance, &dev_n, NULL);
    if (!dev_n) return vk_fail(out, n, "no Vulkan device found");
    if (dev_n > 16) dev_n = 16;
    VkPhysicalDevice devs[16];
    p_vkEnumeratePhysicalDevices(instance, &dev_n, devs);

    struct wl_display *dpy = bs_shared_display();
    int best_score = -1;
    VkPhysicalDeviceProperties best_props = {0};
    uint32_t best_qf = 0;
    for (uint32_t i = 0; i < dev_n; i++) {
        VkPhysicalDeviceProperties props = {0};
        p_vkGetPhysicalDeviceProperties(devs[i], &props);
        uint32_t qn = 0;
        p_vkGetPhysicalDeviceQueueFamilyProperties(devs[i], &qn, NULL);
        if (!qn) continue;
        if (qn > 16) qn = 16;
        VkQueueFamilyProperties qps[16];
        p_vkGetPhysicalDeviceQueueFamilyProperties(devs[i], &qn, qps);
        uint32_t chosen_q = UINT32_MAX;
        for (uint32_t q = 0; q < qn; q++) {
            if ((qps[q].queueFlags & VK_QUEUE_GRAPHICS_BIT) &&
                p_vkGetPhysicalDeviceWaylandPresentationSupportKHR(devs[i], q, dpy)) {
                chosen_q = q; break;
            }
        }
        if (chosen_q == UINT32_MAX) continue;
        // Prefer integrated GPU (lowest power/VRAM for a desktop shell), then discrete, then virtual, then CPU.
        int score = props.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU ? 40 :
                    props.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ? 30 :
                    props.deviceType == VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU ? 20 :
                    props.deviceType == VK_PHYSICAL_DEVICE_TYPE_CPU ? 5 : 10;
        if (score > best_score) {
            best_score = score; phys = devs[i]; best_props = props; best_qf = chosen_q;
        }
    }
    if (!phys) return vk_fail(out, n, "no Vulkan device supports Wayland");
    queue_family = best_qf;
    p_vkGetPhysicalDeviceMemoryProperties(phys, &mem_props);

    uint32_t ext_n = 0;
    p_vkEnumerateDeviceExtensionProperties(phys, NULL, &ext_n, NULL);
    int has_swap = 0, has_drm = 0;
    if (ext_n > 0) {
        VkExtensionProperties *exts = malloc(ext_n * sizeof *exts);
        if (exts && p_vkEnumerateDeviceExtensionProperties(phys, NULL, &ext_n, exts) == VK_SUCCESS) {
            for (uint32_t i = 0; i < ext_n; i++) {
                if (strcmp(exts[i].extensionName, "VK_KHR_swapchain") == 0) has_swap = 1;
                else if (strcmp(exts[i].extensionName, "VK_KHR_incremental_present") == 0) has_incremental = 1;
                else if (strcmp(exts[i].extensionName, "VK_EXT_physical_device_drm") == 0) has_drm = 1;
            }
        }
        free(exts);
    }
    if (!has_swap) return vk_fail(out, n, "Vulkan device lacks VK_KHR_swapchain");

    if (has_drm && p_vkGetPhysicalDeviceProperties2) {
        VkPhysicalDeviceDrmPropertiesEXT drm = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRM_PROPERTIES_EXT};
        VkPhysicalDeviceProperties2 p2 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &drm};
        p_vkGetPhysicalDeviceProperties2(phys, &p2);
        if (drm.hasRender) resolve_drm_node(drm.renderMajor, drm.renderMinor);
    }

    const char *dev_exts[2] = {"VK_KHR_swapchain", "VK_KHR_incremental_present"};
    float prio = 1.0f;
    VkDeviceQueueCreateInfo qci = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
        .queueFamilyIndex = queue_family, .queueCount = 1, .pQueuePriorities = &prio,
    };
    VkDeviceCreateInfo dci = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
        .queueCreateInfoCount = 1, .pQueueCreateInfos = &qci,
        .enabledExtensionCount = has_incremental ? 2u : 1u, .ppEnabledExtensionNames = dev_exts,
    };
    if (p_vkCreateDevice(phys, &dci, NULL, &device) != VK_SUCCESS) return vk_fail(out, n, "Vulkan device creation failed");

#define DEV_FN(f) if (!(p_##f = (void *)p_gdpa(device, #f))) return vk_fail(out, n, #f " is missing");
    DEV_FN(vkDestroyDevice) DEV_FN(vkGetDeviceQueue) DEV_FN(vkDeviceWaitIdle) DEV_FN(vkQueueWaitIdle)
    DEV_FN(vkQueueSubmit) DEV_FN(vkQueuePresentKHR)
    DEV_FN(vkCreateSwapchainKHR) DEV_FN(vkDestroySwapchainKHR) DEV_FN(vkGetSwapchainImagesKHR) DEV_FN(vkAcquireNextImageKHR)
    DEV_FN(vkCreateImage) DEV_FN(vkDestroyImage) DEV_FN(vkGetImageMemoryRequirements) DEV_FN(vkBindImageMemory)
    DEV_FN(vkCreateImageView) DEV_FN(vkDestroyImageView)
    DEV_FN(vkCreateBuffer) DEV_FN(vkDestroyBuffer) DEV_FN(vkGetBufferMemoryRequirements) DEV_FN(vkBindBufferMemory)
    DEV_FN(vkAllocateMemory) DEV_FN(vkFreeMemory) DEV_FN(vkMapMemory) DEV_FN(vkUnmapMemory)
    DEV_FN(vkCreateSampler) DEV_FN(vkDestroySampler)
    DEV_FN(vkCreateDescriptorSetLayout) DEV_FN(vkDestroyDescriptorSetLayout)
    DEV_FN(vkCreateDescriptorPool) DEV_FN(vkDestroyDescriptorPool)
    DEV_FN(vkAllocateDescriptorSets) DEV_FN(vkFreeDescriptorSets) DEV_FN(vkUpdateDescriptorSets)
    DEV_FN(vkCreatePipelineLayout) DEV_FN(vkDestroyPipelineLayout)
    DEV_FN(vkCreateRenderPass) DEV_FN(vkDestroyRenderPass)
    DEV_FN(vkCreateShaderModule) DEV_FN(vkDestroyShaderModule)
    DEV_FN(vkCreateGraphicsPipelines) DEV_FN(vkDestroyPipeline)
    DEV_FN(vkCreateFramebuffer) DEV_FN(vkDestroyFramebuffer)
    DEV_FN(vkCreateCommandPool) DEV_FN(vkDestroyCommandPool)
    DEV_FN(vkAllocateCommandBuffers) DEV_FN(vkResetCommandBuffer) DEV_FN(vkBeginCommandBuffer) DEV_FN(vkEndCommandBuffer)
    DEV_FN(vkCreateFence) DEV_FN(vkDestroyFence) DEV_FN(vkWaitForFences) DEV_FN(vkResetFences) DEV_FN(vkGetFenceStatus)
    DEV_FN(vkCreateSemaphore) DEV_FN(vkDestroySemaphore)
    DEV_FN(vkCmdPipelineBarrier) DEV_FN(vkCmdCopyBufferToImage)
    DEV_FN(vkCmdBeginRenderPass) DEV_FN(vkCmdEndRenderPass)
    DEV_FN(vkCmdSetViewport) DEV_FN(vkCmdSetScissor)
    DEV_FN(vkCmdBindPipeline) DEV_FN(vkCmdBindDescriptorSets) DEV_FN(vkCmdBindVertexBuffers)
    DEV_FN(vkCmdPushConstants) DEV_FN(vkCmdClearAttachments) DEV_FN(vkCmdDraw)
#undef DEV_FN

    p_vkGetDeviceQueue(device, queue_family, 0, &queue);

    // One 256 KB host-visible ring buffer serves both frames' vertex & staging slices.
    void *rm = NULL;
    if (make_buffer(HOST_RING, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
                    VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT | VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
                    VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
                    &host_buf, &host_mem, &rm) < 0) return vk_fail(out, n, "host ring buffer failed");
    host_map = rm;

    VkSamplerCreateInfo smci = {
        .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO,
        .magFilter = VK_FILTER_NEAREST, .minFilter = VK_FILTER_NEAREST,
        .mipmapMode = VK_SAMPLER_MIPMAP_MODE_NEAREST,
        .addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
    };
    if (p_vkCreateSampler(device, &smci, NULL, &sampler) != VK_SUCCESS) return vk_fail(out, n, "sampler failed");

    VkDescriptorSetLayoutBinding b0[2] = {
        {0, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 1, VK_SHADER_STAGE_FRAGMENT_BIT, &sampler},
        {1, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 1, VK_SHADER_STAGE_FRAGMENT_BIT, &sampler},
    };
    VkDescriptorSetLayoutCreateInfo l0 = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = 2, .pBindings = b0};
    VkDescriptorSetLayoutBinding b1 = {0, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 1, VK_SHADER_STAGE_FRAGMENT_BIT, &sampler};
    VkDescriptorSetLayoutCreateInfo l1 = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = 1, .pBindings = &b1};
    if (p_vkCreateDescriptorSetLayout(device, &l0, NULL, &set0_layout) != VK_SUCCESS ||
        p_vkCreateDescriptorSetLayout(device, &l1, NULL, &set1_layout) != VK_SUCCESS) return vk_fail(out, n, "descriptor layout failed");

    VkDescriptorSetLayout layouts[2] = {set0_layout, set1_layout};
    VkPushConstantRange pcr = {VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT, 0, sizeof(Push)};
    VkPipelineLayoutCreateInfo plci = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
        .setLayoutCount = 2, .pSetLayouts = layouts,
        .pushConstantRangeCount = 1, .pPushConstantRanges = &pcr,
    };
    if (p_vkCreatePipelineLayout(device, &plci, NULL, &pipe_layout) != VK_SUCCESS) return vk_fail(out, n, "pipeline layout failed");

    // Pack atlas (1 MB), ramps (64 KB), and dummy (4 KB) into one pinned 2 MB slab; ~956 KB remains for icons/shadows.
    if (make_image(ATLAS, ATLAS, VK_FORMAT_R8_UNORM, 1, &atlas_img, &atlas_view, &atlas_mem) < 0 ||
        make_image(256, RAMPS, VK_FORMAT_B8G8R8A8_UNORM, 1, &ramps_img, &ramps_view, &ramps_mem) < 0 ||
        make_image(1, 1, VK_FORMAT_B8G8R8A8_UNORM, 1, &dummy_img, &dummy_view, &dummy_mem) < 0) {
        return vk_fail(out, n, "fixed textures failed");
    }

    VkDescriptorPoolSize ps0 = {VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 2};
    VkDescriptorPoolCreateInfo dpci0 = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 1, .poolSizeCount = 1, .pPoolSizes = &ps0};
    VkDescriptorSetAllocateInfo dsai0 = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorSetCount = 1, .pSetLayouts = &set0_layout};
    if (p_vkCreateDescriptorPool(device, &dpci0, NULL, &set0_pool) != VK_SUCCESS) return vk_fail(out, n, "set0 pool failed");
    dsai0.descriptorPool = set0_pool;
    if (p_vkAllocateDescriptorSets(device, &dsai0, &set0) != VK_SUCCESS) return vk_fail(out, n, "set0 alloc failed");

    VkDescriptorImageInfo dii0[2] = {
        {sampler, atlas_view, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL},
        {sampler, ramps_view, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL},
    };
    VkWriteDescriptorSet w0[2] = {
        {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = set0, .dstBinding = 0, .descriptorCount = 1, .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .pImageInfo = &dii0[0]},
        {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = set0, .dstBinding = 1, .descriptorCount = 1, .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .pImageInfo = &dii0[1]},
    };
    p_vkUpdateDescriptorSets(device, 2, w0, 0, NULL);

    VkDescriptorPoolSize ps1 = {VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 1};
    VkDescriptorPoolCreateInfo dpci1 = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = 1, .poolSizeCount = 1, .pPoolSizes = &ps1};
    if (p_vkCreateDescriptorPool(device, &dpci1, NULL, &dummy_pool) != VK_SUCCESS) return vk_fail(out, n, "dummy pool failed");
    VkDescriptorSetAllocateInfo dsai1 = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = dummy_pool, .descriptorSetCount = 1, .pSetLayouts = &set1_layout};
    if (p_vkAllocateDescriptorSets(device, &dsai1, &dummy_set) != VK_SUCCESS) return vk_fail(out, n, "dummy set failed");
    VkDescriptorImageInfo diid = {sampler, dummy_view, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
    VkWriteDescriptorSet wd = {.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = dummy_set, .dstBinding = 0, .descriptorCount = 1, .descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, .pImageInfo = &diid};
    p_vkUpdateDescriptorSets(device, 1, &wd, 0, NULL);

    VkCommandPoolCreateInfo cpci = {
        .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
        .flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
        .queueFamilyIndex = queue_family,
    };
    if (p_vkCreateCommandPool(device, &cpci, NULL, &cmd_pool) != VK_SUCCESS) return vk_fail(out, n, "command pool failed");

    VkCommandBufferAllocateInfo cbai = {
        .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
        .commandPool = cmd_pool, .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY, .commandBufferCount = 1,
    };
    VkFenceCreateInfo fci = {.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO, .flags = VK_FENCE_CREATE_SIGNALED_BIT};
    VkSemaphoreCreateInfo sci = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    for (int i = 0; i < FRAMES; i++) {
        if (p_vkAllocateCommandBuffers(device, &cbai, &frames[i].cmd) != VK_SUCCESS ||
            p_vkCreateFence(device, &fci, NULL, &frames[i].fence) != VK_SUCCESS ||
            p_vkCreateSemaphore(device, &sci, NULL, &frames[i].acquire_sem) != VK_SUCCESS) {
            return vk_fail(out, n, "frame sync failed");
        }
    }

    char label[300];
    snprintf(label, sizeof label, "Vulkan, %s%s", best_props.deviceName,
             best_props.deviceType == VK_PHYSICAL_DEVICE_TYPE_CPU ? " (software)" : "");
    return say(out, n, label);
}

const char *vk_gpu_node(void) { return drm_node[0] ? drm_node : NULL; }

void vk_gpu_drop(uint32_t id) {
    if (!device || id >= MAX_TARGETS) return;
    VkTarget *t = &targets[id];
    destroy_swapchain(t);
    if (t->surface) {
        p_vkDestroySurfaceKHR(instance, t->surface, NULL);
        t->surface = 0;
    }
    t->w = t->h = 0;
    t->frame_seq = 0;
}

static void push_op(Op op) {
    if (ops_len == ops_cap) {
        size_t nc = ops_cap ? ops_cap * 2 : 32;
        Op *no = realloc(ops, nc * sizeof *no);
        if (!no) return;
        ops = no; ops_cap = nc;
    }
    ops[ops_len++] = op;
}

static int queue_upload(int kind, uint32_t image_id, int32_t x, int32_t y, int32_t w, int32_t h, const void *data, size_t len, int in_order) {
    size_t aligned = (up_bytes_len + 3u) & ~3u;
    if (aligned + len > up_bytes_cap) {
        size_t nc = up_bytes_cap ? up_bytes_cap : 8192;
        while (nc < aligned + len) nc *= 2;
        uint8_t *nb = realloc(up_bytes, nc);
        if (!nb) return -1;
        up_bytes = nb; up_bytes_cap = nc;
    }
    memcpy(up_bytes + aligned, data, len);
    up_bytes_len = aligned + len;
    if (uploads_len == uploads_cap) {
        size_t nc = uploads_cap ? uploads_cap * 2 : 16;
        Upload *nu = realloc(uploads, nc * sizeof *nu);
        if (!nu) return -1;
        uploads = nu; uploads_cap = nc;
    }
    size_t idx = uploads_len;
    uploads[uploads_len++] = (Upload){kind, image_id, x, y, w, h, aligned, len, in_order};
    if (in_order) push_op((Op){.kind = OP_SPLIT_UPLOAD, .split = {idx}});
    return 0;
}

int32_t vk_gpu_begin(uint32_t id, int32_t w, int32_t h) {
    if (!device || id >= MAX_TARGETS || w <= 0 || h <= 0) return -1;
    VkTarget *t = &targets[id];
    if (!t->surface) {
        struct wl_surface *s = bs_shared_surface(id);
        if (!s) return -1;
        VkWaylandSurfaceCreateInfoKHR wci = {
            .sType = VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR,
            .display = bs_shared_display(), .surface = s,
        };
        if (p_vkCreateWaylandSurfaceKHR(instance, &wci, NULL, &t->surface) != VK_SUCCESS) return -1;
        VkBool32 ok = VK_FALSE;
        if (p_vkGetPhysicalDeviceSurfaceSupportKHR(phys, queue_family, t->surface, &ok) != VK_SUCCESS || !ok) {
            p_vkDestroySurfaceKHR(instance, t->surface, NULL);
            t->surface = 0;
            return -1;
        }
    }
    if (!t->swapchain || t->w != w || t->h != h || t->recreate) {
        if (create_swapchain(t, w, h) < 0) return -1;
    }

    int slot = (int)(frame_cursor % FRAMES);
    FrameSlot *f = &frames[slot];
    if (p_vkWaitForFences(device, 1, &f->fence, VK_TRUE, UINT64_MAX) != VK_SUCCESS) return -1;
    sweep_trash(0);
    // Free any temporary overflow buffers from a previous large upload/draw.
    if (f->sbuf_big) free_buffer(&f->sbuf_big, &f->smem_big, &f->smap_big, &f->scap_big);
    if (f->vbuf_big) free_buffer(&f->vbuf_big, &f->vmem_big, &f->vmap_big, &f->vcap_big);

    VkResult ar = p_vkAcquireNextImageKHR(device, t->swapchain, UINT64_MAX, f->acquire_sem, 0, &t->cur_img);
    if (ar == VK_ERROR_OUT_OF_DATE_KHR) {
        if (create_swapchain(t, w, h) < 0) return -1;
        ar = p_vkAcquireNextImageKHR(device, t->swapchain, UINT64_MAX, f->acquire_sem, 0, &t->cur_img);
    }
    if (ar == VK_SUBOPTIMAL_KHR) t->recreate = 1;
    else if (ar != VK_SUCCESS) return -1;

    cur_slot = slot;
    cur_target = (int32_t)id;
    ops_len = 0;
    vdata_len = 0;
    has_draw_op = 0;
    frame_atlas_y = -1;
    frame_ramp_mask = 0;
    memset(cur_mold, 0, sizeof cur_mold);
    cur_mold_radius = 0.0f;

    uint64_t last = t->img_frame[t->cur_img];
    if (!last || t->frame_seq < last || t->frame_seq - last >= 16) return 0;
    return (int32_t)(t->frame_seq - last + 1);
}

void vk_gpu_clear(int32_t x, int32_t y, int32_t w, int32_t h) {
    if (cur_target < 0) return;
    VkTarget *t = &targets[cur_target];
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > t->w) w = t->w - x;
    if (y + h > t->h) h = t->h - y;
    if (w <= 0 || h <= 0) return;
    push_op((Op){.kind = OP_CLEAR, .clear = {x, y, w, h}});
}

void vk_gpu_mold(int32_t x, int32_t y, int32_t w, int32_t h, float radius) {
    cur_mold[0] = (float)x; cur_mold[1] = (float)y;
    cur_mold[2] = (float)w; cur_mold[3] = (float)h;
    cur_mold_radius = radius;
}

void vk_gpu_draw(const float *boxes, size_t n, uint32_t image) {
    if (cur_target < 0 || n < FIELDS) return;
    uint32_t count = (uint32_t)(n / FIELDS);
    uint32_t first = (uint32_t)(vdata_len / FIELDS);
    size_t need = vdata_len + (size_t)count * FIELDS;
    if (need > vdata_cap) {
        size_t nc = vdata_cap ? vdata_cap : 1024;
        while (nc < need) nc *= 2;
        float *nv = realloc(vdata, nc * sizeof *nv);
        if (!nv) return;
        vdata = nv; vdata_cap = nc;
    }
    memcpy(vdata + vdata_len, boxes, (size_t)count * FIELDS * sizeof(float));
    vdata_len = need;
    Op op = {.kind = OP_DRAW, .draw = {first, count, image, {cur_mold[0], cur_mold[1], cur_mold[2], cur_mold[3]}, cur_mold_radius}};
    push_op(op);
    has_draw_op = 1;
}

static void barrier_image(VkCommandBuffer cmd, VkImage img, int32_t old_l, int32_t new_l,
                          VkFlags src_stage, VkFlags dst_stage, VkFlags src_acc, VkFlags dst_acc) {
    VkImageMemoryBarrier b = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .srcAccessMask = src_acc, .dstAccessMask = dst_acc,
        .oldLayout = old_l, .newLayout = new_l,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = img, .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1},
    };
    p_vkCmdPipelineBarrier(cmd, src_stage, dst_stage, 0, 0, NULL, 0, NULL, 1, &b);
}

static void emit_upload(VkCommandBuffer cmd, VkBuffer sbuf, VkDeviceSize base_off, const Upload *u) {
    VkImage img = 0;
    int *inited = NULL;
    if (u->kind == UP_ATLAS) { img = atlas_img; inited = &atlas_init; }
    else if (u->kind == UP_RAMP) { img = ramps_img; inited = &ramps_init; }
    else if (u->kind == UP_IMAGE && u->image_id > 0 && u->image_id <= images_len && images[u->image_id - 1].alive) {
        img = images[u->image_id - 1].image;
        inited = &images[u->image_id - 1].initialized;
    }
    if (!img) return;
    int32_t old_l = *inited ? VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL : VK_IMAGE_LAYOUT_UNDEFINED;
    barrier_image(cmd, img, old_l, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                  *inited ? VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT : VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT,
                  VK_PIPELINE_STAGE_TRANSFER_BIT,
                  *inited ? VK_ACCESS_SHADER_READ_BIT : 0, VK_ACCESS_TRANSFER_WRITE_BIT);
    VkBufferImageCopy reg = {
        .bufferOffset = base_off + u->off,
        .imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
        .imageOffset = {u->x, u->y, 0}, .imageExtent = {(uint32_t)u->w, (uint32_t)u->h, 1},
    };
    p_vkCmdCopyBufferToImage(cmd, sbuf, img, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &reg);
    barrier_image(cmd, img, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                  VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                  VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_SHADER_READ_BIT);
    *inited = 1;
}

int32_t vk_gpu_end(uint32_t id, const int32_t *rects, size_t n) {
    if (!device || cur_slot < 0 || cur_target != (int32_t)id) return -1;
    VkTarget *t = &targets[id];
    FrameSlot *f = &frames[cur_slot];
    VkCommandBuffer cmd = f->cmd;
    int32_t status = -1;

    VkBuffer sbuf = host_buf;
    VkDeviceSize sbase = (VkDeviceSize)(FRAMES + cur_slot) * HOST_SLICE;
    if (up_bytes_len > 0) {
        if (up_bytes_len <= HOST_SLICE) {
            memcpy(host_map + sbase, up_bytes, up_bytes_len);
        } else {
            if (make_buffer(up_bytes_len, VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
                            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
                            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
                            &f->sbuf_big, &f->smem_big, &f->smap_big) < 0) goto done;
            f->scap_big = up_bytes_len;
            memcpy(f->smap_big, up_bytes, up_bytes_len);
            sbuf = f->sbuf_big;
            sbase = 0;
        }
    }

    VkBuffer vbuf = host_buf;
    VkDeviceSize vbase = (VkDeviceSize)cur_slot * HOST_SLICE;
    if (vdata_len > 0) {
        size_t vb_bytes = vdata_len * sizeof(float);
        if (vb_bytes <= HOST_SLICE) {
            memcpy(host_map + vbase, vdata, vb_bytes);
        } else {
            if (make_buffer(vb_bytes, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,
                            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT | VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
                            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
                            &f->vbuf_big, &f->vmem_big, &f->vmap_big) < 0) goto done;
            f->vcap_big = vb_bytes;
            memcpy(f->vmap_big, vdata, vb_bytes);
            vbuf = f->vbuf_big;
            vbase = 0;
        }
    }

    if (p_vkResetCommandBuffer(cmd, 0) != VK_SUCCESS) goto done;
    VkCommandBufferBeginInfo cbi = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    if (p_vkBeginCommandBuffer(cmd, &cbi) != VK_SUCCESS) goto done;

    // Hoisted uploads execute once before the render pass.
    for (size_t i = 0; i < uploads_len; i++) {
        if (!uploads[i].in_order) emit_upload(cmd, sbuf, sbase, &uploads[i]);
    }
    if (!atlas_init) {
        barrier_image(cmd, atlas_img, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                      VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, VK_ACCESS_SHADER_READ_BIT);
        atlas_init = 1;
    }
    if (!ramps_init) {
        barrier_image(cmd, ramps_img, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                      VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, VK_ACCESS_SHADER_READ_BIT);
        ramps_init = 1;
    }
    if (!dummy_init) {
        barrier_image(cmd, dummy_img, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                      VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, VK_ACCESS_SHADER_READ_BIT);
        dummy_init = 1;
    }

    int32_t sw_old = t->img_frame[t->cur_img] ? VK_IMAGE_LAYOUT_PRESENT_SRC_KHR : VK_IMAGE_LAYOUT_UNDEFINED;
    barrier_image(cmd, t->imgs[t->cur_img], sw_old, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
                  VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
                  0, VK_ACCESS_COLOR_ATTACHMENT_READ_BIT | VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT);

    VkRenderPassBeginInfo rpbi = {
        .sType = VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
        .renderPass = render_pass, .framebuffer = t->fbs[t->cur_img],
        .renderArea = {{0, 0}, {(uint32_t)t->w, (uint32_t)t->h}},
    };
    VkViewport vp = {0.0f, 0.0f, (float)t->w, (float)t->h, 0.0f, 1.0f};
    VkRect2D sc = {{0, 0}, {(uint32_t)t->w, (uint32_t)t->h}};

    int in_rp = 0;
    uint32_t bound_img = UINT32_MAX;
    int push_set = 0;
    Push last_push = {0};

#define BEGIN_RP() do { \
    if (!in_rp) { \
        p_vkCmdBeginRenderPass(cmd, &rpbi, VK_SUBPASS_CONTENTS_INLINE); \
        p_vkCmdSetViewport(cmd, 0, 1, &vp); \
        p_vkCmdSetScissor(cmd, 0, 1, &sc); \
        p_vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline); \
        p_vkCmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, pipe_layout, 0, 1, &set0, 0, NULL); \
        if (vdata_len > 0) p_vkCmdBindVertexBuffers(cmd, 0, 1, &vbuf, &vbase); \
        bound_img = UINT32_MAX; push_set = 0; in_rp = 1; \
    } \
} while (0)

    BEGIN_RP();
    for (size_t i = 0; i < ops_len; i++) {
        const Op *op = &ops[i];
        if (op->kind == OP_SPLIT_UPLOAD) {
            if (in_rp) { p_vkCmdEndRenderPass(cmd); in_rp = 0; }
            emit_upload(cmd, sbuf, sbase, &uploads[op->split.up_index]);
            BEGIN_RP();
        } else if (op->kind == OP_CLEAR) {
            VkClearAttachment ca = {.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT, .colorAttachment = 0};
            VkClearRect cr = {.rect = {{op->clear.x, op->clear.y}, {(uint32_t)op->clear.w, (uint32_t)op->clear.h}}, .layerCount = 1};
            p_vkCmdClearAttachments(cmd, 1, &ca, 1, &cr);
        } else if (op->kind == OP_DRAW) {
            Push pc = {
                .mold = {op->draw.mold[0], op->draw.mold[1], op->draw.mold[2], op->draw.mold[3]},
                .size = {(float)t->w, (float)t->h},
                .mold_radius = op->draw.mold_radius,
            };
            if (!push_set || memcmp(&pc, &last_push, sizeof pc) != 0) {
                p_vkCmdPushConstants(cmd, pipe_layout, VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT, 0, sizeof pc, &pc);
                last_push = pc;
                push_set = 1;
            }
            uint32_t img_id = op->draw.image;
            if (img_id != bound_img) {
                VkDescriptorSet ds = (img_id > 0 && img_id <= images_len && images[img_id - 1].alive)
                                         ? images[img_id - 1].set : dummy_set;
                p_vkCmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, pipe_layout, 1, 1, &ds, 0, NULL);
                bound_img = img_id;
            }
            p_vkCmdDraw(cmd, 4, op->draw.count, 0, op->draw.first);
        }
    }
    if (in_rp) p_vkCmdEndRenderPass(cmd);
#undef BEGIN_RP

    barrier_image(cmd, t->imgs[t->cur_img], VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                  VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT,
                  VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, 0);

    if (p_vkEndCommandBuffer(cmd) != VK_SUCCESS) goto done;

    if (p_vkResetFences(device, 1, &f->fence) != VK_SUCCESS) goto done;
    VkFlags wait_stage = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    VkSemaphore render_sem = t->render_sem[t->cur_img];
    VkSubmitInfo si = {
        .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO,
        .waitSemaphoreCount = 1, .pWaitSemaphores = &f->acquire_sem, .pWaitDstStageMask = &wait_stage,
        .commandBufferCount = 1, .pCommandBuffers = &cmd,
        .signalSemaphoreCount = 1, .pSignalSemaphores = &render_sem,
    };
    if (p_vkQueueSubmit(queue, 1, &si, f->fence) != VK_SUCCESS) goto done;
    f->seq = ++submit_seq;
    frame_cursor++;

    VkRectLayerKHR damage[16];
    uint32_t dcount = 0;
    for (size_t i = 0; i + 3 < n && dcount < 16; i += 4) {
        int32_t rx = rects[i], ry = rects[i + 1], rw = rects[i + 2], rh = rects[i + 3];
        if (rx < 0) { rw += rx; rx = 0; }
        if (ry < 0) { rh += ry; ry = 0; }
        if (rx + rw > t->w) rw = t->w - rx;
        if (ry + rh > t->h) rh = t->h - ry;
        if (rw > 0 && rh > 0) damage[dcount++] = (VkRectLayerKHR){{rx, ry}, {(uint32_t)rw, (uint32_t)rh}, 0};
    }
    VkPresentRegionKHR preg = {.rectangleCount = dcount, .pRectangles = damage};
    VkPresentRegionsKHR pregs = {.sType = VK_STRUCTURE_TYPE_PRESENT_REGIONS_KHR, .swapchainCount = 1, .pRegions = &preg};

    VkPresentInfoKHR pi = {
        .sType = VK_STRUCTURE_TYPE_PRESENT_INFO_KHR,
        .pNext = (has_incremental && dcount > 0) ? &pregs : NULL,
        .waitSemaphoreCount = 1, .pWaitSemaphores = &render_sem,
        .swapchainCount = 1, .pSwapchains = &t->swapchain,
        .pImageIndices = &t->cur_img,
    };
    VkResult pr = p_vkQueuePresentKHR(queue, &pi);

    if (pr == VK_SUBOPTIMAL_KHR || pr == VK_ERROR_OUT_OF_DATE_KHR) {
        t->recreate = 1;
        status = 0;
    } else if (pr == VK_SUCCESS) {
        status = 0;
    }
    if (status == 0) {
        t->frame_seq++;
        t->img_frame[t->cur_img] = t->frame_seq;
    }
done:
    uploads_len = 0;
    up_bytes_len = 0;
    cur_slot = -1;
    cur_target = -1;
    return status;
}

void vk_gpu_image_free(uint32_t image);

uint32_t vk_gpu_image(const uint32_t *px, size_t n, int32_t w, int32_t h) {
    if (!device || w <= 0 || h <= 0 || n < (size_t)w * (size_t)h) return 0;
    size_t idx = SIZE_MAX;
    for (size_t i = 0; i < images_len; i++) {
        if (!images[i].alive) { idx = i; break; }
    }
    if (idx == SIZE_MAX) {
        if (images_len == images_cap) {
            size_t nc = images_cap ? images_cap * 2 : 32;
            Tex *ni = realloc(images, nc * sizeof *ni);
            if (!ni) return 0;
            images = ni; images_cap = nc;
        }
        idx = images_len++;
    }
    Tex tex = {.w = w, .h = h, .alive = 1};
    if (make_image(w, h, VK_FORMAT_B8G8R8A8_UNORM, 0, &tex.image, &tex.view, &tex.mem) < 0) return 0;
    if (alloc_set1(tex.view, &tex.pool, &tex.set) < 0) {
        p_vkDestroyImageView(device, tex.view, NULL);
        p_vkDestroyImage(device, tex.image, NULL);
        img_mem_free(tex.mem);
        return 0;
    }
    images[idx] = tex;
    uint32_t id = (uint32_t)(idx + 1);
    if (queue_upload(UP_IMAGE, id, 0, 0, w, h, px, (size_t)w * (size_t)h * 4, 0) < 0) {
        vk_gpu_image_free(id);
        return 0;
    }
    return id;
}

void vk_gpu_image_free(uint32_t image) {
    if (!device || image == 0 || image > images_len) return;
    Tex *t = &images[image - 1];
    if (!t->alive) return;
    if (trash_len == trash_cap) {
        size_t nc = trash_cap ? trash_cap * 2 : 16;
        Trash *nt = realloc(trash, nc * sizeof *nt);
        if (!nt) return;
        trash = nt; trash_cap = nc;
    }
    trash[trash_len++] = (Trash){t->image, t->view, t->mem, t->pool, t->set, cur_slot >= 0 ? submit_seq + 1 : submit_seq};
    *t = (Tex){0};
    sweep_trash(0);
}

void vk_gpu_letter(const uint8_t *bits, size_t n, int32_t x, int32_t y, int32_t w, int32_t h) {
    if (!device || x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > ATLAS || y + h > ATLAS || n < (size_t)w * (size_t)h) return;
    int in_order = has_draw_op && y < frame_atlas_y;
    if (y > frame_atlas_y) frame_atlas_y = y;
    queue_upload(UP_ATLAS, 0, x, y, w, h, bits, (size_t)w * (size_t)h, in_order);
}

void vk_gpu_ramp(int32_t row, const uint32_t *px, size_t n) {
    if (!device || row < 0 || row >= RAMPS || n < 256) return;
    uint64_t bit = 1ULL << (unsigned)row;
    int in_order = has_draw_op && (frame_ramp_mask & bit) != 0;
    frame_ramp_mask |= bit;
    queue_upload(UP_RAMP, 0, 0, row, 256, 1, px, 256 * 4, in_order);
}

// Reclaims finished trash and shrinks temporary CPU/GPU buffers when idle.
void vk_gpu_rest(void) {
    if (!device) return;
    sweep_trash(0);
    for (int i = 0; i < FRAMES; i++) {
        if (frames[i].seq == 0 || p_vkGetFenceStatus(device, frames[i].fence) == VK_SUCCESS) {
            if (frames[i].sbuf_big) free_buffer(&frames[i].sbuf_big, &frames[i].smem_big, &frames[i].smap_big, &frames[i].scap_big);
            if (frames[i].vbuf_big) free_buffer(&frames[i].vbuf_big, &frames[i].vmem_big, &frames[i].vmap_big, &frames[i].vcap_big);
        }
    }
    if (cur_slot < 0) {
        if (up_bytes_cap > HOST_SLICE) { free(up_bytes); up_bytes = NULL; up_bytes_len = up_bytes_cap = 0; }
        if (vdata_cap > HOST_SLICE / sizeof(float)) { free(vdata); vdata = NULL; vdata_len = vdata_cap = 0; }
    }
}
