// Bare-metal Vulkan 1.1 renderer for Wayland.
// Loads libvulkan.so.1 via dlopen, uses precompiled SPIR-V (`vk_shaders.h`), push constants,
// exact swapchain buffer-age tracking, incremental present damage, push descriptors, and a 2 MB
// slab that holds the glyph atlas, the ramps, small images and the 256 KB ring of vertices & staging.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dirent.h>
#include <dlfcn.h>
#include <malloc.h>
#include <pthread.h>
#include <signal.h>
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
#define BOX_BYTES (FIELDS * sizeof(float))
#define ATLAS 1024
#define RAMPS 64
#define MAX_TARGETS 64
#define MAX_SWAP 8
#define FRAMES 2
#define HOST_SLICE (64u * 1024u)
#define HOST_RING (HOST_SLICE * FRAMES * 2u) // 256 KB: [vbuf0, vbuf1, sbuf0, sbuf1]. Also a multiple of any bufferImageGranularity.
#define SLAB_SIZE (2u * 1024u * 1024u)       // 2 MB: matches huge-page BO granularity on Xe/RADV
#define SLAB_RANGES 16
#define TRASH_MAX 128
#define WAIT_NS 2000000000ULL
#define MAX_BARRIERS 16
#define IMAGE_USAGE (VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_SAMPLED_BIT)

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
static VkResult (*p_vkGetPhysicalDeviceImageFormatProperties)(VkPhysicalDevice, int32_t, int32_t, int32_t, VkFlags, VkFlags, VkImageFormatProperties *);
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
static VkResult (*p_vkCreateDescriptorSetLayout)(VkDevice, const VkDescriptorSetLayoutCreateInfo *, const void *, VkDescriptorSetLayout *);
static void (*p_vkDestroyDescriptorSetLayout)(VkDevice, VkDescriptorSetLayout, const void *);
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
static VkResult (*p_vkBeginCommandBuffer)(VkCommandBuffer, const VkCommandBufferBeginInfo *);
static VkResult (*p_vkEndCommandBuffer)(VkCommandBuffer);
static VkResult (*p_vkCreateFence)(VkDevice, const VkFenceCreateInfo *, const void *, VkFence *);
static void (*p_vkDestroyFence)(VkDevice, VkFence, const void *);
static VkResult (*p_vkWaitForFences)(VkDevice, uint32_t, const VkFence *, VkBool32, uint64_t);
static VkResult (*p_vkResetFences)(VkDevice, uint32_t, const VkFence *);
static VkResult (*p_vkGetFenceStatus)(VkDevice, VkFence);
static VkResult (*p_vkCreateSemaphore)(VkDevice, const VkSemaphoreCreateInfo *, const void *, VkSemaphore *);
static void (*p_vkDestroySemaphore)(VkDevice, VkSemaphore, const void *);
static VkResult (*p_vkCopyMemoryToImageEXT)(VkDevice, const VkCopyMemoryToImageInfoEXT *);
static VkResult (*p_vkTransitionImageLayoutEXT)(VkDevice, uint32_t, const VkHostImageLayoutTransitionInfoEXT *);
static void (*p_vkCmdPipelineBarrier)(VkCommandBuffer, VkFlags, VkFlags, VkFlags, uint32_t, const void *, uint32_t, const void *, uint32_t, const VkImageMemoryBarrier *);
static void (*p_vkCmdCopyBufferToImage)(VkCommandBuffer, VkBuffer, VkImage, int32_t, uint32_t, const VkBufferImageCopy *);
static void (*p_vkCmdBeginRenderPass)(VkCommandBuffer, const VkRenderPassBeginInfo *, int32_t);
static void (*p_vkCmdEndRenderPass)(VkCommandBuffer);
static void (*p_vkCmdSetViewport)(VkCommandBuffer, uint32_t, uint32_t, const VkViewport *);
static void (*p_vkCmdSetScissor)(VkCommandBuffer, uint32_t, uint32_t, const VkRect2D *);
static void (*p_vkCmdBindPipeline)(VkCommandBuffer, int32_t, VkPipeline);
static void (*p_vkCmdPushDescriptorSetKHR)(VkCommandBuffer, int32_t, VkPipelineLayout, uint32_t, uint32_t, const VkWriteDescriptorSet *);
static void (*p_vkCmdBindVertexBuffers)(VkCommandBuffer, uint32_t, uint32_t, const VkBuffer *, const VkDeviceSize *);
static void (*p_vkCmdPushConstants)(VkCommandBuffer, VkPipelineLayout, VkFlags, uint32_t, uint32_t, const void *);
static void (*p_vkCmdDraw)(VkCommandBuffer, uint32_t, uint32_t, uint32_t, uint32_t);

typedef struct { VkDeviceSize off, len; } FreeRange;

typedef struct {
    VkDeviceMemory mem;
    uint32_t mem_type;
    uint32_t live;
    int pinned;
    uint32_t nfree, cap;
    FreeRange *free_list;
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
    int alive;
    int initialized;
    int32_t w, h;
    uint64_t last_used;
} Tex;

typedef struct {
    VkImage image;
    VkImageView view;
    ImgMem mem;
    uint64_t retire_seq;
} Trash;

typedef struct {
    VkSurfaceKHR surface;
    VkSwapchainKHR swapchain;
    int32_t w, h, want_w, want_h;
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
    VkSwapchainKHR swapchain;
    uint32_t img_count;
    VkFramebuffer fbs[MAX_SWAP];
    VkImageView views[MAX_SWAP];
    VkSemaphore render_sem[MAX_SWAP];
    uint64_t retire_seq;
} ScTrash;

// A mapped buffer of its own, for a frame that does not fit in its slice of the ring.
typedef struct {
    VkBuffer buf;
    VkDeviceMemory mem;
    void *map;
    size_t cap;
} Big;

// Where the next frame writes its vertices or its uploads: its slice of the ring, or something larger.
typedef struct {
    VkBuffer buf;
    VkDeviceSize base;
    uint8_t *map;
    size_t len, cap;
} Room;

typedef struct {
    VkCommandBuffer cmd;
    VkFence fence;
    VkSemaphore acquire_sem;
    Big vertices, staging;
    uint64_t seq;
} FrameSlot;

enum { OP_CLEAR = 1, OP_DRAW = 2, OP_SPLIT_UPLOAD = 3 };
enum { UP_IMAGE = 1, UP_ATLAS = 2, UP_RAMP = 3 };

typedef struct {
    int kind;
    uint32_t image_id; // 1-based for UP_IMAGE
    int32_t x, y, w, h;
    size_t off;
    int in_order; // 1 if cannot be hoisted before the first render pass
    int over;     // 1 if it may write where an earlier one of this frame did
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
        struct { uint32_t first, count; } clear;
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
static int host_copy; // the CPU writes the textures itself, without commands (VK_EXT_host_image_copy)
static char drm_node[64];

// The device is created in another thread, while the program loads fonts and lays out the first frame.
static pthread_t opener;
static int opening;

static VkDescriptorSetLayout set_layout;
static VkPipelineLayout pipe_layout;
static VkRenderPass render_pass;
static VkPipeline pipeline, clear_pipeline;
static int32_t pipe_format;
static VkCommandPool cmd_pool;

// 256 KB host-visible ring for vertices & staging. `host_mem` is 0 if it lives in the first slab.
static VkBuffer host_buf;
static VkDeviceMemory host_mem;
static uint8_t *host_map;

// 2 MB device-local slabs shared by the ring, the atlas, the ramps and the images.
static ImgSlab *slabs;
static size_t slabs_len, slabs_cap;

static VkImage atlas_img, ramps_img;
static VkImageView atlas_view, ramps_view;
static ImgMem atlas_mem, ramps_mem;
static int atlas_init, ramps_init;

static FrameSlot frames[FRAMES];
static uint32_t frame_cursor;
static uint64_t submit_seq;
static int cur_slot = -1;
static int32_t cur_target = -1;

static VkTarget targets[MAX_TARGETS];

static Tex *images;
static size_t images_len, images_cap;
static Trash *trash;
static size_t trash_len, trash_cap;
static ScTrash *sc_trash;
static size_t sc_trash_len, sc_trash_cap;

// Per-frame recorded state (CPU-side, tiny).
static Op *ops;
static size_t ops_len, ops_cap;
static Upload *uploads;
static size_t uploads_len, uploads_cap;
static Room vertices, staging;
static int claimed; // the card is done with the slot of the next frame, and `vertices` and `staging` point to it
static float cur_mold[4];
static float cur_mold_radius;
static int has_draw_op;
static int32_t frame_min_x, frame_min_y, frame_max_x, frame_max_y;
static int32_t atlas_x = -1, atlas_y = -1; // the last letter: they go in rows, until the atlas is full and starts again
static uint64_t atlas_again;     // the frame where it started again, until the card is done with it, or 0
static uint64_t last_done;       // completed submission sequence, refreshed once per frame
static uint64_t ramps_used;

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

static void free_big(Big *b) {
    if (b->map) p_vkUnmapMemory(device, b->mem);
    if (b->buf) p_vkDestroyBuffer(device, b->buf, NULL);
    if (b->mem) p_vkFreeMemory(device, b->mem, NULL);
    *b = (Big){0};
}

static int slab_carve(ImgSlab *s, VkDeviceSize size, VkDeviceSize align, VkDeviceSize *out_off) {
    if (!align) align = 1;
    for (uint32_t i = 0; i < s->nfree; i++) {
        VkDeviceSize start = (s->free_list[i].off + align - 1) & ~(align - 1);
        VkDeviceSize end = s->free_list[i].off + s->free_list[i].len;
        if (start + size > end) continue;
        VkDeviceSize lead = start - s->free_list[i].off;
        VkDeviceSize tail = end - (start + size);
        if (lead && tail) {
            if (s->nfree == s->cap) {
                uint32_t nc = s->cap ? s->cap * 2 : SLAB_RANGES;
                FreeRange *nf = realloc(s->free_list, nc * sizeof *nf);
                if (!nf) continue;
                s->free_list = nf;
                s->cap = nc;
            }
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

// Returns the index of a new, empty slab, or -1.
static int32_t slab_new(uint32_t mem_type, int pinned) {
    VkMemoryAllocateInfo mai = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = SLAB_SIZE, .memoryTypeIndex = mem_type};
    VkDeviceMemory mem = 0;
    if (p_vkAllocateMemory(device, &mai, NULL, &mem) != VK_SUCCESS) return -1;
    FreeRange *free_list = malloc(SLAB_RANGES * sizeof *free_list);
    if (!free_list) { p_vkFreeMemory(device, mem, NULL); return -1; }
    size_t idx = 0;
    while (idx < slabs_len && slabs[idx].mem) idx++;
    if (idx == slabs_len) {
        if (slabs_len == slabs_cap) {
            size_t nc = slabs_cap ? slabs_cap * 2 : 2;
            ImgSlab *ns = realloc(slabs, nc * sizeof *ns);
            if (!ns) { free(free_list); p_vkFreeMemory(device, mem, NULL); return -1; }
            slabs = ns; slabs_cap = nc;
        }
        slabs_len++;
    }
    free_list[0] = (FreeRange){0, SLAB_SIZE};
    slabs[idx] = (ImgSlab){.mem = mem, .mem_type = mem_type, .pinned = pinned, .nfree = 1, .cap = SLAB_RANGES, .free_list = free_list};
    return (int32_t)idx;
}

static uint32_t image_type(uint32_t bits) {
    const VkFlags host = host_copy ? VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT : 0;
    return find_mem(bits, host | VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, host);
}

static int img_mem_alloc(VkMemoryRequirements req, ImgMem *out) {
    if (req.size <= SLAB_SIZE / 2) {
        VkDeviceSize off = 0;
        for (size_t i = 0; i < slabs_len; i++) {
            if (!slabs[i].mem || !(req.memoryTypeBits & (1u << slabs[i].mem_type))) continue;
            if (slab_carve(&slabs[i], req.size, req.alignment, &off) == 0) {
                *out = (ImgMem){.slab = (int32_t)i, .mem = slabs[i].mem, .off = off, .size = req.size};
                return 0;
            }
        }
        uint32_t mt = image_type(req.memoryTypeBits);
        int32_t idx = mt == UINT32_MAX ? -1 : slab_new(mt, 0);
        if (idx < 0) return -1;
        slab_carve(&slabs[idx], req.size, req.alignment, &off);
        *out = (ImgMem){.slab = idx, .mem = slabs[idx].mem, .off = off, .size = req.size};
        return 0;
    }
    uint32_t mt = image_type(req.memoryTypeBits);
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
        free(s->free_list);
        p_vkFreeMemory(device, s->mem, NULL);
        *s = (ImgSlab){0};
        return;
    }
    uint32_t at = 0;
    while (at < s->nfree && s->free_list[at].off < m.off) at++;
    // Coalesce with whatever is adjacent before making room for a new range.
    if (at > 0 && s->free_list[at - 1].off + s->free_list[at - 1].len == m.off) {
        s->free_list[at - 1].len += m.size;
        if (at < s->nfree && s->free_list[at - 1].off + s->free_list[at - 1].len == s->free_list[at].off) {
            s->free_list[at - 1].len += s->free_list[at].len;
            memmove(&s->free_list[at], &s->free_list[at + 1], (s->nfree - at - 1) * sizeof(FreeRange));
            s->nfree--;
        }
        return;
    }
    if (at < s->nfree && m.off + m.size == s->free_list[at].off) {
        s->free_list[at].off = m.off;
        s->free_list[at].len += m.size;
        return;
    }
    if (s->nfree == s->cap) {
        uint32_t nc = s->cap ? s->cap * 2 : SLAB_RANGES;
        FreeRange *nf = realloc(s->free_list, nc * sizeof *nf);
        if (!nf) return;
        s->free_list = nf;
        s->cap = nc;
    }
    memmove(&s->free_list[at + 1], &s->free_list[at], (s->nfree - at) * sizeof(FreeRange));
    s->free_list[at] = (FreeRange){m.off, m.size};
    s->nfree++;
}

static int create_image(int32_t w, int32_t h, int32_t format, VkImage *img) {
    VkImageCreateInfo ici = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
        .imageType = VK_IMAGE_TYPE_2D, .format = format,
        .extent = {(uint32_t)w, (uint32_t)h, 1}, .mipLevels = 1, .arrayLayers = 1,
        .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL,
        .usage = IMAGE_USAGE | (host_copy ? VK_IMAGE_USAGE_HOST_TRANSFER_BIT_EXT : 0),
        .sharingMode = VK_SHARING_MODE_EXCLUSIVE, .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED,
    };
    return p_vkCreateImage(device, &ici, NULL, img) == VK_SUCCESS ? 0 : -1;
}

// Gives memory and a view to a new image. If it fails, nothing of it is left.
static int place_image(int32_t format, VkImage *img, VkImageView *view, ImgMem *mem) {
    VkMemoryRequirements req;
    p_vkGetImageMemoryRequirements(device, *img, &req);
    VkImageViewCreateInfo vci = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
        .image = *img, .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = format,
        .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1},
    };
    if (img_mem_alloc(req, mem) == 0) {
        if (p_vkBindImageMemory(device, *img, mem->mem, mem->off) == VK_SUCCESS &&
            p_vkCreateImageView(device, &vci, NULL, view) == VK_SUCCESS) return 0;
        img_mem_free(*mem); *mem = (ImgMem){0};
    }
    p_vkDestroyImage(device, *img, NULL); *img = 0;
    return -1;
}

// The first slab is one that the CPU can also write to, if the driver has one that takes both images and buffers: then
// the ring goes in it too, instead of taking a buffer object of its own, that some drivers round up to another 2 MB.
static int make_fixed(void) {
    if (create_image(ATLAS, ATLAS, VK_FORMAT_R8_UNORM, &atlas_img) < 0 ||
        create_image(256, RAMPS, VK_FORMAT_B8G8R8A8_UNORM, &ramps_img) < 0) return -1;
    VkBufferCreateInfo bci = {
        .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = HOST_RING,
        .usage = VK_BUFFER_USAGE_VERTEX_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT, .sharingMode = VK_SHARING_MODE_EXCLUSIVE,
    };
    if (p_vkCreateBuffer(device, &bci, NULL, &host_buf) != VK_SUCCESS) return -1;
    VkMemoryRequirements a, r, b;
    p_vkGetImageMemoryRequirements(device, atlas_img, &a);
    p_vkGetImageMemoryRequirements(device, ramps_img, &r);
    p_vkGetBufferMemoryRequirements(device, host_buf, &b);
    const VkFlags host = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
    const VkFlags shared = host | VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT;
    uint32_t mt = b.size == HOST_RING ? find_mem(a.memoryTypeBits & r.memoryTypeBits & b.memoryTypeBits, shared, shared) : UINT32_MAX;
    void *map = NULL;
    if (mt != UINT32_MAX) {
        VkDeviceSize off = 0;
        int32_t s = slab_new(mt, 1);
        if (s < 0 || slab_carve(&slabs[s], b.size, b.alignment, &off) < 0 ||
            p_vkBindBufferMemory(device, host_buf, slabs[s].mem, off) != VK_SUCCESS ||
            p_vkMapMemory(device, slabs[s].mem, 0, SLAB_SIZE, 0, &map) != VK_SUCCESS) return -1;
        // ANV tracks host image copies against the mapped range; mapping only the ring leaks a VMA per copy.
        host_map = (uint8_t *)map + off;
    } else {
        p_vkDestroyBuffer(device, host_buf, NULL); host_buf = 0;
        mt = image_type(a.memoryTypeBits & r.memoryTypeBits);
        if (mt == UINT32_MAX || slab_new(mt, 1) < 0 || make_buffer(HOST_RING, bci.usage, shared, host, &host_buf, &host_mem, &map) < 0) return -1;
        host_map = map;
    }
    if (place_image(VK_FORMAT_R8_UNORM, &atlas_img, &atlas_view, &atlas_mem) < 0) return -1;
    return place_image(VK_FORMAT_B8G8R8A8_UNORM, &ramps_img, &ramps_view, &ramps_mem);
}

// Writes a texture without the card: only where no frame on its way can be reading.
static int host_write(VkImage img, int *inited, int32_t x, int32_t y, int32_t w, int32_t h, const void *data) {
    if (!*inited) {
        VkHostImageLayoutTransitionInfoEXT to = {
            .sType = VK_STRUCTURE_TYPE_HOST_IMAGE_LAYOUT_TRANSITION_INFO_EXT, .image = img,
            .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED, .newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
            .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1},
        };
        if (p_vkTransitionImageLayoutEXT(device, 1, &to) != VK_SUCCESS) return -1;
        *inited = 1;
    }
    VkMemoryToImageCopyEXT reg = {
        .sType = VK_STRUCTURE_TYPE_MEMORY_TO_IMAGE_COPY_EXT, .pHostPointer = data,
        .imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
        .imageOffset = {x, y, 0}, .imageExtent = {(uint32_t)w, (uint32_t)h, 1},
    };
    VkCopyMemoryToImageInfoEXT info = {
        .sType = VK_STRUCTURE_TYPE_COPY_MEMORY_TO_IMAGE_INFO_EXT, .dstImage = img,
        .dstImageLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, .regionCount = 1, .pRegions = &reg,
    };
    return p_vkCopyMemoryToImageEXT(device, &info) == VK_SUCCESS ? 0 : -1;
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

static void free_swapchain_views(VkFramebuffer *fbs, VkImageView *views, VkSemaphore *sems, uint32_t count) {
    for (uint32_t i = 0; i < count; i++) {
        if (fbs[i]) p_vkDestroyFramebuffer(device, fbs[i], NULL);
        if (views[i]) p_vkDestroyImageView(device, views[i], NULL);
        if (sems[i]) p_vkDestroySemaphore(device, sems[i], NULL);
    }
}

static void destroy_swapchain_views(VkTarget *t) {
    free_swapchain_views(t->fbs, t->views, t->render_sem, t->img_count);
    memset(t->imgs, 0, sizeof t->imgs);
    memset(t->views, 0, sizeof t->views);
    memset(t->fbs, 0, sizeof t->fbs);
    memset(t->img_frame, 0, sizeof t->img_frame);
    memset(t->render_sem, 0, sizeof t->render_sem);
    t->img_count = 0;
}

static void destroy_sc_trash(ScTrash *e) {
    free_swapchain_views(e->fbs, e->views, e->render_sem, e->img_count);
    if (e->swapchain) p_vkDestroySwapchainKHR(device, e->swapchain, NULL);
    memset(e, 0, sizeof *e);
}

static void sweep_trash_done(uint64_t done) {
    size_t w = 0;
    for (size_t i = 0; i < trash_len; i++) {
        if (trash[i].retire_seq <= done) {
            if (trash[i].view) p_vkDestroyImageView(device, trash[i].view, NULL);
            if (trash[i].image) p_vkDestroyImage(device, trash[i].image, NULL);
            img_mem_free(trash[i].mem);
        } else {
            trash[w++] = trash[i];
        }
    }
    trash_len = w;
    w = 0;
    for (size_t i = 0; i < sc_trash_len; i++) {
        if (sc_trash[i].retire_seq <= done) destroy_sc_trash(&sc_trash[i]);
        else sc_trash[w++] = sc_trash[i];
    }
    sc_trash_len = w;
}

static void sweep_trash(int force) {
    if (!trash_len && !sc_trash_len) return;
    uint64_t done = force ? UINT64_MAX : completed_seq();
    if (!force && done > last_done) last_done = done;
    sweep_trash_done(done);
}

// Moves the current swapchain and views out of `t`, to be destroyed once frames that used it finish.
static void retire_swapchain(VkTarget *t) {
    if (!t->swapchain && !t->img_count) return;
    uint64_t seq = submit_seq;
    if (sc_trash_len == sc_trash_cap) {
        size_t nc = sc_trash_cap ? sc_trash_cap * 2 : 4;
        ScTrash *ns = realloc(sc_trash, nc * sizeof *ns);
        if (!ns) {
            // Out of host memory: wait for the queue and destroy the old swapchain now.
            p_vkQueueWaitIdle(queue);
            free_swapchain_views(t->fbs, t->views, t->render_sem, t->img_count);
            if (t->swapchain) p_vkDestroySwapchainKHR(device, t->swapchain, NULL);
            memset(t->imgs, 0, sizeof t->imgs);
            memset(t->views, 0, sizeof t->views);
            memset(t->fbs, 0, sizeof t->fbs);
            memset(t->img_frame, 0, sizeof t->img_frame);
            memset(t->render_sem, 0, sizeof t->render_sem);
            t->img_count = 0;
            t->swapchain = 0;
            return;
        }
        sc_trash = ns;
        sc_trash_cap = nc;
    }
    ScTrash *e = &sc_trash[sc_trash_len++];
    memset(e, 0, sizeof *e);
    e->swapchain = t->swapchain;
    e->img_count = t->img_count;
    e->retire_seq = seq;
    memcpy(e->fbs, t->fbs, sizeof t->fbs);
    memcpy(e->views, t->views, sizeof t->views);
    memcpy(e->render_sem, t->render_sem, sizeof t->render_sem);
    memset(t->imgs, 0, sizeof t->imgs);
    memset(t->views, 0, sizeof t->views);
    memset(t->fbs, 0, sizeof t->fbs);
    memset(t->img_frame, 0, sizeof t->img_frame);
    memset(t->render_sem, 0, sizeof t->render_sem);
    t->img_count = 0;
    t->swapchain = 0;
}

static void destroy_swapchain(VkTarget *t) {
    if (!t->swapchain && !t->img_count) return;
    p_vkQueueWaitIdle(queue);
    destroy_swapchain_views(t);
    if (t->swapchain) {
        p_vkDestroySwapchainKHR(device, t->swapchain, NULL);
        t->swapchain = 0;
    }
    t->recreate = 0;
}

static int ensure_pipeline(int32_t format) {
    if (pipeline && pipe_format == format) return 0;
    if (pipeline || clear_pipeline || render_pass) {
        p_vkQueueWaitIdle(queue);
        sweep_trash(1);
    }
    if (pipeline) { p_vkDestroyPipeline(device, pipeline, NULL); pipeline = 0; }
    if (clear_pipeline) { p_vkDestroyPipeline(device, clear_pipeline, NULL); clear_pipeline = 0; }
    if (render_pass) { p_vkDestroyRenderPass(device, render_pass, NULL); render_pass = 0; }

    VkAttachmentDescription att = {
        .format = format, .samples = VK_SAMPLE_COUNT_1_BIT,
        .loadOp = VK_ATTACHMENT_LOAD_OP_LOAD, .storeOp = VK_ATTACHMENT_STORE_OP_STORE,
        .stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE, .stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE,
        .initialLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
        .finalLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
    };
    VkAttachmentReference ref = {0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};
    VkSubpassDescription sub = {
        .pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS,
        .colorAttachmentCount = 1, .pColorAttachments = &ref,
    };
    // The semaphore of the acquire waits in the same stage. Uploads have barriers of their own.
    VkSubpassDependency deps[2] = {
        {.srcSubpass = VK_SUBPASS_EXTERNAL, .dstSubpass = 0,
         .srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, .dstStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
         .dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_READ_BIT | VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT},
        {.srcSubpass = 0, .dstSubpass = VK_SUBPASS_EXTERNAL,
         .srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, .dstStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT,
         .srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT},
    };
    VkRenderPassCreateInfo rpci = {
        .sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO,
        .attachmentCount = 1, .pAttachments = &att,
        .subpassCount = 1, .pSubpasses = &sub,
        .dependencyCount = 2, .pDependencies = deps,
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
    // The one that empties areas has the same boxes, but writes them as nothing.
    static const VkSpecializationMapEntry entry = {0, 0, sizeof(VkBool32)};
    static const VkBool32 yes = VK_TRUE;
    static const VkSpecializationInfo empty = {1, &entry, sizeof yes, &yes};
    VkPipelineShaderStageCreateInfo empty_stages[2] = {stages[0], stages[1]};
    empty_stages[1].pSpecializationInfo = &empty;
    VkPipelineColorBlendAttachmentState no_blend = {.colorWriteMask = 0xf};
    VkPipelineColorBlendStateCreateInfo empty_cb = cb;
    empty_cb.pAttachments = &no_blend;
    VkGraphicsPipelineCreateInfo gpci[2] = {{
        .sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
        .stageCount = 2, .pStages = stages,
        .pVertexInputState = &vi, .pInputAssemblyState = &ia,
        .pViewportState = &vp, .pRasterizationState = &rs,
        .pMultisampleState = &ms, .pColorBlendState = &cb, .pDynamicState = &ds,
        .layout = pipe_layout, .renderPass = render_pass, .subpass = 0, .basePipelineIndex = -1,
    }};
    gpci[1] = gpci[0];
    gpci[1].pStages = empty_stages;
    gpci[1].pColorBlendState = &empty_cb;
    VkPipeline made[2] = {0, 0};
    VkResult r = p_vkCreateGraphicsPipelines(device, 0, 2, gpci, NULL, made);
    pipeline = made[0];
    clear_pipeline = made[1];
    p_vkDestroyShaderModule(device, vs, NULL);
    p_vkDestroyShaderModule(device, fs, NULL);
    if (r != VK_SUCCESS) return -1;
    pipe_format = format;
    return 0;
}

static int create_swapchain(VkTarget *t, int32_t w, int32_t h) {
    VkSwapchainKHR old_sc = t->swapchain;
    VkSurfaceCapabilitiesKHR caps;
    if (p_vkGetPhysicalDeviceSurfaceCapabilitiesKHR(phys, t->surface, &caps) != VK_SUCCESS) goto fail_keep;

    // Each of these asks the compositor again: only once, for as many as fit.
    VkSurfaceFormatKHR fmts[64];
    uint32_t fmt_n = 64;
    if (p_vkGetPhysicalDeviceSurfaceFormatsKHR(phys, t->surface, &fmt_n, fmts) < 0 || !fmt_n) goto fail_keep;
    int32_t fmt = fmts[0].format, cs = fmts[0].colorSpace;
    for (uint32_t i = 0; i < fmt_n; i++) {
        if (fmts[i].format == VK_FORMAT_B8G8R8A8_UNORM && fmts[i].colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
            fmt = fmts[i].format; cs = fmts[i].colorSpace; break;
        }
        if (fmts[i].format == VK_FORMAT_R8G8B8A8_UNORM && fmts[i].colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
            fmt = fmts[i].format; cs = fmts[i].colorSpace;
        }
    }

    int32_t pms[16];
    uint32_t pm_n = 16;
    if (p_vkGetPhysicalDeviceSurfacePresentModesKHR(phys, t->surface, &pm_n, pms) < 0) pm_n = 0;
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

    VkSwapchainKHR made = 0;
    VkSwapchainCreateInfoKHR sci = {
        .sType = VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR,
        .surface = t->surface, .minImageCount = count,
        .imageFormat = fmt, .imageColorSpace = cs,
        .imageExtent = {ew, eh}, .imageArrayLayers = 1,
        .imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,
        .imageSharingMode = VK_SHARING_MODE_EXCLUSIVE,
        .preTransform = (caps.currentTransform ? caps.currentTransform : VK_SURFACE_TRANSFORM_IDENTITY_BIT_KHR),
        .compositeAlpha = alpha, .presentMode = mode, .clipped = VK_FALSE,
        .oldSwapchain = old_sc,
    };
    if (p_vkCreateSwapchainKHR(device, &sci, NULL, &made) != VK_SUCCESS) goto fail_keep;

    // From here on the old swapchain is retired by the successful create.
    VkTarget fresh = {0};
    fresh.surface = t->surface;
    fresh.swapchain = made;
    fresh.w = (int32_t)ew;
    fresh.h = (int32_t)eh;
    fresh.want_w = w;
    fresh.want_h = h;
    fresh.format = fmt;

    uint32_t n = 0;
    p_vkGetSwapchainImagesKHR(device, made, &n, NULL);
    if (!n) goto fail_new;
    if (n > MAX_SWAP) n = MAX_SWAP;
    if (p_vkGetSwapchainImagesKHR(device, made, &n, fresh.imgs) != VK_SUCCESS) goto fail_new;
    fresh.img_count = n;
    if (ensure_pipeline(fmt) < 0) goto fail_new;
    VkSemaphoreCreateInfo sem_ci = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
    for (uint32_t i = 0; i < n; i++) {
        VkImageViewCreateInfo vci = {
            .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
            .image = fresh.imgs[i], .viewType = VK_IMAGE_VIEW_TYPE_2D, .format = fmt,
            .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1},
        };
        VkFramebufferCreateInfo fbci = {
            .sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO,
            .renderPass = render_pass, .attachmentCount = 1, .pAttachments = &fresh.views[i],
            .width = ew, .height = eh, .layers = 1,
        };
        if (p_vkCreateImageView(device, &vci, NULL, &fresh.views[i]) != VK_SUCCESS ||
            p_vkCreateFramebuffer(device, &fbci, NULL, &fresh.fbs[i]) != VK_SUCCESS ||
            p_vkCreateSemaphore(device, &sem_ci, NULL, &fresh.render_sem[i]) != VK_SUCCESS) goto fail_new;
    }

    if (old_sc) retire_swapchain(t);
    t->swapchain = fresh.swapchain;
    t->img_count = fresh.img_count;
    memcpy(t->imgs, fresh.imgs, sizeof t->imgs);
    memcpy(t->views, fresh.views, sizeof t->views);
    memcpy(t->fbs, fresh.fbs, sizeof t->fbs);
    memcpy(t->img_frame, fresh.img_frame, sizeof t->img_frame);
    memcpy(t->render_sem, fresh.render_sem, sizeof t->render_sem);
    t->w = fresh.w;
    t->h = fresh.h;
    t->want_w = fresh.want_w;
    t->want_h = fresh.want_h;
    t->format = fmt;
    t->recreate = 0;
    return 0;

fail_new:
    free_swapchain_views(fresh.fbs, fresh.views, fresh.render_sem, fresh.img_count);
    if (made) p_vkDestroySwapchainKHR(device, made, NULL);
    if (old_sc) retire_swapchain(t);
    t->swapchain = 0;
    t->img_count = 0;
    t->recreate = 0;
    return -1;
fail_keep:
    t->recreate = 0;
    return -1;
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

// Waits for the thread that creates the device.
static const char *settle(void) {
    void *why = NULL;
    if (opening) pthread_join(opener, &why);
    opening = 0;
    return why;
}

void vk_gpu_close(void) {
    settle();
    if (device) {
        p_vkDeviceWaitIdle(device);
        sweep_trash(1);
        for (int i = 0; i < MAX_TARGETS; i++) {
            destroy_swapchain(&targets[i]);
            if (targets[i].surface) p_vkDestroySurfaceKHR(instance, targets[i].surface, NULL);
            targets[i] = (VkTarget){0};
        }
        free(sc_trash); sc_trash = NULL; sc_trash_len = sc_trash_cap = 0;
        for (size_t i = 0; i < images_len; i++) {
            if (!images[i].alive) continue;
            if (images[i].view) p_vkDestroyImageView(device, images[i].view, NULL);
            if (images[i].image) p_vkDestroyImage(device, images[i].image, NULL);
            img_mem_free(images[i].mem);
        }
        free(images); images = NULL; images_len = images_cap = 0;
        free(trash); trash = NULL; trash_len = trash_cap = 0;

        for (int i = 0; i < FRAMES; i++) {
            free_big(&frames[i].vertices);
            free_big(&frames[i].staging);
            if (frames[i].fence) p_vkDestroyFence(device, frames[i].fence, NULL);
            if (frames[i].acquire_sem) p_vkDestroySemaphore(device, frames[i].acquire_sem, NULL);
            frames[i] = (FrameSlot){0};
        }
        // Freeing its memory also unmaps it: here, or with the slabs.
        if (host_buf) p_vkDestroyBuffer(device, host_buf, NULL);
        if (host_mem) p_vkFreeMemory(device, host_mem, NULL);

        if (cmd_pool) p_vkDestroyCommandPool(device, cmd_pool, NULL);
        if (pipeline) p_vkDestroyPipeline(device, pipeline, NULL);
        if (clear_pipeline) p_vkDestroyPipeline(device, clear_pipeline, NULL);
        if (render_pass) p_vkDestroyRenderPass(device, render_pass, NULL);
        if (pipe_layout) p_vkDestroyPipelineLayout(device, pipe_layout, NULL);
        if (set_layout) p_vkDestroyDescriptorSetLayout(device, set_layout, NULL);

        if (atlas_view) p_vkDestroyImageView(device, atlas_view, NULL);
        if (atlas_img) p_vkDestroyImage(device, atlas_img, NULL);
        if (ramps_view) p_vkDestroyImageView(device, ramps_view, NULL);
        if (ramps_img) p_vkDestroyImage(device, ramps_img, NULL);
        for (size_t i = 0; i < slabs_len; i++) {
            free(slabs[i].free_list);
            if (slabs[i].mem) p_vkFreeMemory(device, slabs[i].mem, NULL);
        }
        free(slabs); slabs = NULL; slabs_len = slabs_cap = 0;

        p_vkDestroyDevice(device, NULL);
    }
    if (instance) p_vkDestroyInstance(instance, NULL);

    instance = NULL; phys = NULL; device = NULL; queue = NULL;
    set_layout = 0; pipe_layout = 0; render_pass = 0; pipeline = clear_pipeline = 0; pipe_format = 0; cmd_pool = 0;
    host_buf = 0; host_mem = 0; host_map = NULL;
    atlas_img = ramps_img = 0;
    atlas_view = ramps_view = 0;
    atlas_mem = ramps_mem = (ImgMem){0};
    atlas_init = ramps_init = 0;
    atlas_x = atlas_y = -1; atlas_again = 0; last_done = 0; ramps_used = 0;
    has_incremental = host_copy = 0; drm_node[0] = '\0';
    frame_cursor = 0; submit_seq = 0; cur_slot = -1; cur_target = -1;
    vertices = staging = (Room){0}; claimed = 0;

    free(ops); ops = NULL; ops_len = ops_cap = 0;
    free(uploads); uploads = NULL; uploads_len = uploads_cap = 0;
}

// Whether the CPU can write the textures. Not with memory of its own: there the card is better at it.
static int can_host_copy(void) {
    if (!p_vkGetPhysicalDeviceProperties2 || !p_vkGetPhysicalDeviceImageFormatProperties) return 0;
    int32_t from[64], to[64];
    VkPhysicalDeviceHostImageCopyPropertiesEXT host = {
        .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_HOST_IMAGE_COPY_PROPERTIES_EXT,
        .copySrcLayoutCount = 64, .pCopySrcLayouts = from, .copyDstLayoutCount = 64, .pCopyDstLayouts = to,
    };
    VkPhysicalDeviceProperties2 p2 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &host};
    p_vkGetPhysicalDeviceProperties2(phys, &p2);
    if (p2.properties.deviceType != VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU) return 0;
    int found = 0;
    for (uint32_t i = 0; i < host.copyDstLayoutCount && i < 64; i++) found |= to[i] == VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    const int32_t formats[2] = {VK_FORMAT_R8_UNORM, VK_FORMAT_B8G8R8A8_UNORM};
    for (int i = 0; i < 2 && found; i++) {
        VkImageFormatProperties props;
        found = p_vkGetPhysicalDeviceImageFormatProperties(phys, formats[i], VK_IMAGE_TYPE_2D, VK_IMAGE_TILING_OPTIMAL,
                                                           IMAGE_USAGE | VK_IMAGE_USAGE_HOST_TRANSFER_BIT_EXT, 0, &props) == VK_SUCCESS;
    }
    return found;
}

static int vk_fail(uint8_t *out, size_t n, const char *why) {
    vk_gpu_close();
    return -say(out, n, why);
}

// Every call that uses the device goes through here. If it could not be created there is none, and the frame fails.
static int ready(void) {
    if (opening && settle()) vk_gpu_close();
    return device != NULL;
}

// Creates the device and all that does not depend on a window. Returns what failed, or NULL.
static void *open_device(void *unused) {
    (void)unused;
    const char *dev_exts[6] = {"VK_KHR_swapchain", "VK_KHR_push_descriptor"};
    uint32_t dev_ext_n = 2;
    if (has_incremental) dev_exts[dev_ext_n++] = "VK_KHR_incremental_present";
    if (host_copy) {
        dev_exts[dev_ext_n++] = "VK_KHR_copy_commands2";
        dev_exts[dev_ext_n++] = "VK_KHR_format_feature_flags2";
        dev_exts[dev_ext_n++] = "VK_EXT_host_image_copy";
    }
    VkPhysicalDeviceHostImageCopyFeaturesEXT host_features = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_HOST_IMAGE_COPY_FEATURES_EXT, .hostImageCopy = VK_TRUE};
    float prio = 1.0f;
    VkDeviceQueueCreateInfo qci = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
        .queueFamilyIndex = queue_family, .queueCount = 1, .pQueuePriorities = &prio,
    };
    VkDeviceCreateInfo dci = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .pNext = host_copy ? &host_features : NULL,
        .queueCreateInfoCount = 1, .pQueueCreateInfos = &qci,
        .enabledExtensionCount = dev_ext_n, .ppEnabledExtensionNames = dev_exts,
    };
    if (p_vkCreateDevice(phys, &dci, NULL, &device) != VK_SUCCESS) return "Vulkan device creation failed";

#define DEV_FN(f) if (!(p_##f = (void *)p_gdpa(device, #f))) return #f " is missing";
    DEV_FN(vkDestroyDevice) DEV_FN(vkGetDeviceQueue) DEV_FN(vkDeviceWaitIdle) DEV_FN(vkQueueWaitIdle)
    DEV_FN(vkQueueSubmit) DEV_FN(vkQueuePresentKHR)
    DEV_FN(vkCreateSwapchainKHR) DEV_FN(vkDestroySwapchainKHR) DEV_FN(vkGetSwapchainImagesKHR) DEV_FN(vkAcquireNextImageKHR)
    DEV_FN(vkCreateImage) DEV_FN(vkDestroyImage) DEV_FN(vkGetImageMemoryRequirements) DEV_FN(vkBindImageMemory)
    DEV_FN(vkCreateImageView) DEV_FN(vkDestroyImageView)
    DEV_FN(vkCreateBuffer) DEV_FN(vkDestroyBuffer) DEV_FN(vkGetBufferMemoryRequirements) DEV_FN(vkBindBufferMemory)
    DEV_FN(vkAllocateMemory) DEV_FN(vkFreeMemory) DEV_FN(vkMapMemory) DEV_FN(vkUnmapMemory)

    DEV_FN(vkCreateDescriptorSetLayout) DEV_FN(vkDestroyDescriptorSetLayout)


    DEV_FN(vkCreatePipelineLayout) DEV_FN(vkDestroyPipelineLayout)
    DEV_FN(vkCreateRenderPass) DEV_FN(vkDestroyRenderPass)
    DEV_FN(vkCreateShaderModule) DEV_FN(vkDestroyShaderModule)
    DEV_FN(vkCreateGraphicsPipelines) DEV_FN(vkDestroyPipeline)
    DEV_FN(vkCreateFramebuffer) DEV_FN(vkDestroyFramebuffer)
    DEV_FN(vkCreateCommandPool) DEV_FN(vkDestroyCommandPool)
    DEV_FN(vkAllocateCommandBuffers) DEV_FN(vkBeginCommandBuffer) DEV_FN(vkEndCommandBuffer)
    DEV_FN(vkCreateFence) DEV_FN(vkDestroyFence) DEV_FN(vkWaitForFences) DEV_FN(vkResetFences) DEV_FN(vkGetFenceStatus)
    DEV_FN(vkCreateSemaphore) DEV_FN(vkDestroySemaphore)
    DEV_FN(vkCmdPipelineBarrier) DEV_FN(vkCmdCopyBufferToImage)
    DEV_FN(vkCmdBeginRenderPass) DEV_FN(vkCmdEndRenderPass)
    DEV_FN(vkCmdSetViewport) DEV_FN(vkCmdSetScissor)
    DEV_FN(vkCmdBindPipeline) DEV_FN(vkCmdBindVertexBuffers)
    DEV_FN(vkCmdPushDescriptorSetKHR) DEV_FN(vkCmdPushConstants) DEV_FN(vkCmdDraw)
#undef DEV_FN
    if (host_copy) {
        p_vkCopyMemoryToImageEXT = (void *)p_gdpa(device, "vkCopyMemoryToImageEXT");
        p_vkTransitionImageLayoutEXT = (void *)p_gdpa(device, "vkTransitionImageLayoutEXT");
        if (!p_vkCopyMemoryToImageEXT || !p_vkTransitionImageLayoutEXT) return "host image copy is missing";
    }

    p_vkGetDeviceQueue(device, queue_family, 0, &queue);

    // The atlas, the ramps, and the image of the draw, or the ramps again if it has none.
    VkDescriptorSetLayoutBinding binds[3];
    for (uint32_t i = 0; i < 3; i++) binds[i] = (VkDescriptorSetLayoutBinding){i, VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, 1, VK_SHADER_STAGE_FRAGMENT_BIT, NULL};
    VkDescriptorSetLayoutCreateInfo lci = {
        .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
        .flags = VK_DESCRIPTOR_SET_LAYOUT_CREATE_PUSH_DESCRIPTOR_BIT_KHR, .bindingCount = 3, .pBindings = binds,
    };
    if (p_vkCreateDescriptorSetLayout(device, &lci, NULL, &set_layout) != VK_SUCCESS) return "descriptor layout failed";

    VkPushConstantRange pcr = {VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT, 0, sizeof(Push)};
    VkPipelineLayoutCreateInfo plci = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
        .setLayoutCount = 1, .pSetLayouts = &set_layout,
        .pushConstantRangeCount = 1, .pPushConstantRanges = &pcr,
    };
    if (p_vkCreatePipelineLayout(device, &plci, NULL, &pipe_layout) != VK_SUCCESS) return "pipeline layout failed";

    if (make_fixed() < 0) return "fixed buffers and textures failed";

    VkCommandPoolCreateInfo cpci = {
        .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
        .flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT,
        .queueFamilyIndex = queue_family,
    };
    if (p_vkCreateCommandPool(device, &cpci, NULL, &cmd_pool) != VK_SUCCESS) return "command pool failed";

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
            return "frame sync failed";
        }
    }
    // The format that windows almost always have. If it is another one, they create theirs.
    ensure_pipeline(VK_FORMAT_B8G8R8A8_UNORM);
    return NULL;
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
    p_vkGetPhysicalDeviceImageFormatProperties = (void *)p_gipa(instance, "vkGetPhysicalDeviceImageFormatProperties");
    p_vkGetPhysicalDeviceProperties2 = (void *)p_gipa(instance, "vkGetPhysicalDeviceProperties2");
    p_gdpa = (PFN_vkGetDeviceProcAddr)p_gipa(instance, "vkGetDeviceProcAddr");
    if (!p_gdpa) return vk_fail(out, n, "vkGetDeviceProcAddr is missing");

    VkPhysicalDevice devs[16];
    uint32_t dev_n = 16;
    if (p_vkEnumeratePhysicalDevices(instance, &dev_n, devs) < 0 || !dev_n) return vk_fail(out, n, "no Vulkan device found");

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
    int has_swap = 0, has_push = 0, has_drm = 0, host_parts = 0;
    if (ext_n > 0) {
        VkExtensionProperties *exts = malloc(ext_n * sizeof *exts);
        if (exts && p_vkEnumerateDeviceExtensionProperties(phys, NULL, &ext_n, exts) == VK_SUCCESS) {
            for (uint32_t i = 0; i < ext_n; i++) {
                if (strcmp(exts[i].extensionName, "VK_KHR_swapchain") == 0) has_swap = 1;
                else if (strcmp(exts[i].extensionName, "VK_KHR_push_descriptor") == 0) has_push = 1;
                else if (strcmp(exts[i].extensionName, "VK_KHR_incremental_present") == 0) has_incremental = 1;
                else if (strcmp(exts[i].extensionName, "VK_EXT_physical_device_drm") == 0) has_drm = 1;
                else if (strcmp(exts[i].extensionName, "VK_EXT_host_image_copy") == 0 ||
                         strcmp(exts[i].extensionName, "VK_KHR_copy_commands2") == 0 ||
                         strcmp(exts[i].extensionName, "VK_KHR_format_feature_flags2") == 0) host_parts++;
            }
        }
        free(exts);
    }
    if (!has_swap) return vk_fail(out, n, "Vulkan device lacks VK_KHR_swapchain");
    // With pools, some drivers take 2 MB for the first set. The few cards without this one still have OpenGL ES.
    if (!has_push) return vk_fail(out, n, "Vulkan device lacks VK_KHR_push_descriptor");

    if (has_drm && p_vkGetPhysicalDeviceProperties2) {
        VkPhysicalDeviceDrmPropertiesEXT drm = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRM_PROPERTIES_EXT};
        VkPhysicalDeviceProperties2 p2 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &drm};
        p_vkGetPhysicalDeviceProperties2(phys, &p2);
        if (drm.hasRender) resolve_drm_node(drm.renderMajor, drm.renderMinor);
    }

    host_copy = host_parts == 3 && can_host_copy();
#ifdef __GLIBC__
    // Else what the driver allocates on the thread gets a heap of its own, that never shrinks.
    mallopt(M_ARENA_MAX, 1);
#endif
    // Signals are for the main thread, except those of a crash (`crash.c`).
    static const int own[] = {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGABRT};
    sigset_t all, before;
    sigfillset(&all);
    for (size_t i = 0; i < sizeof own / sizeof *own; i++) sigdelset(&all, own[i]);
    pthread_sigmask(SIG_SETMASK, &all, &before);
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 256 * 1024);
    opening = pthread_create(&opener, &attr, open_device, NULL) == 0;
    pthread_attr_destroy(&attr);
    pthread_sigmask(SIG_SETMASK, &before, NULL);
    const char *why = opening ? NULL : open_device(NULL);
    if (why) return vk_fail(out, n, why);

    char label[300];
    snprintf(label, sizeof label, "Vulkan, %s%s", best_props.deviceName,
             best_props.deviceType == VK_PHYSICAL_DEVICE_TYPE_CPU ? " (software)" : "");
    return say(out, n, label);
}

const char *vk_gpu_node(void) { return drm_node[0] ? drm_node : NULL; }

void vk_gpu_drop(uint32_t id) {
    if (!ready() || id >= MAX_TARGETS) return;
    VkTarget *t = &targets[id];
    destroy_swapchain(t);
    if (t->surface) {
        // Retired swapchains of this surface must go before the surface itself.
        p_vkQueueWaitIdle(queue);
        sweep_trash(1);
        p_vkDestroySurfaceKHR(instance, t->surface, NULL);
        t->surface = 0;
    }
    t->w = t->h = t->want_w = t->want_h = 0;
    t->frame_seq = 0;
}

// A resize keeps the surface and old swapchain until the next frame builds the new one.
void vk_gpu_resize(uint32_t id) {
    if (!ready() || id >= MAX_TARGETS) return;
    if (!targets[id].surface) return;
    targets[id].recreate = 1;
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

// Waits until the card is done with the slot of the next frame, and points the rooms to it.
static FrameSlot *claim(void) {
    uint32_t slot = frame_cursor % FRAMES;
    FrameSlot *f = &frames[slot];
    if (claimed) return f;
    if (p_vkWaitForFences(device, 1, &f->fence, VK_TRUE, WAIT_NS) != VK_SUCCESS) return NULL;
    free_big(&f->staging);
    VkDeviceSize v = (VkDeviceSize)slot * HOST_SLICE, s = (VkDeviceSize)(FRAMES + slot) * HOST_SLICE;
    // What a large frame needed for its boxes, the next ones probably need too: `vk_gpu_rest` frees it.
    if (f->vertices.buf) vertices = (Room){.buf = f->vertices.buf, .map = f->vertices.map, .cap = f->vertices.cap};
    else vertices = (Room){.buf = host_buf, .base = v, .map = host_map + v, .cap = HOST_SLICE};
    staging = (Room){.buf = host_buf, .base = s, .map = host_map + s, .cap = HOST_SLICE};
    has_draw_op = 0;
    claimed = 1;
    return f;
}

// Makes room for `more` bytes, in a larger buffer if needed. Returns where they go.
static uint8_t *room_for(Room *r, size_t more, Big *big, VkFlags usage) {
    if (r->len + more > r->cap) {
        size_t cap = r->cap * 2;
        while (cap < r->len + more) cap *= 2;
        Big b = {.cap = cap};
        const VkFlags host = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
        if (make_buffer(cap, usage, usage == VK_BUFFER_USAGE_VERTEX_BUFFER_BIT ? host | VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT : host, host, &b.buf, &b.mem, &b.map) < 0) return NULL;
        memcpy(b.map, r->map, r->len);
        free_big(big);
        *big = b;
        *r = (Room){.buf = b.buf, .map = b.map, .len = r->len, .cap = cap};
    }
    return r->map + r->len;
}

static int queue_upload(int kind, uint32_t image_id, int32_t x, int32_t y, int32_t w, int32_t h, const void *data, size_t len, int in_order, int over) {
    FrameSlot *f = claim();
    if (!f) return -1;
    if (uploads_len == uploads_cap) {
        size_t nc = uploads_cap ? uploads_cap * 2 : 16;
        Upload *nu = realloc(uploads, nc * sizeof *nu);
        if (!nu) return -1;
        uploads = nu; uploads_cap = nc;
    }
    size_t whole = (len + 3u) & ~(size_t)3u;
    uint8_t *to = room_for(&staging, whole, &f->staging, VK_BUFFER_USAGE_TRANSFER_SRC_BIT);
    if (!to) return -1;
    memcpy(to, data, len);
    size_t idx = uploads_len;
    uploads[uploads_len++] = (Upload){kind, image_id, x, y, w, h, staging.len, in_order, over};
    staging.len += whole;
    if (in_order) push_op((Op){.kind = OP_SPLIT_UPLOAD, .split = {idx}});
    return 0;
}

int32_t vk_gpu_begin(uint32_t id, int32_t w, int32_t h) {
    if (!ready() || id >= MAX_TARGETS || w <= 0 || h <= 0) return -1;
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
    if (!t->swapchain || t->want_w != w || t->want_h != h || t->recreate) {
        if (create_swapchain(t, w, h) < 0) return -1;
    }

    FrameSlot *f = claim();
    if (!f) return -1;
    last_done = completed_seq();
    sweep_trash_done(last_done);

    VkResult ar = p_vkAcquireNextImageKHR(device, t->swapchain, WAIT_NS, f->acquire_sem, 0, &t->cur_img);
    if (ar == VK_ERROR_OUT_OF_DATE_KHR) {
        if (create_swapchain(t, w, h) < 0) return -1;
        ar = p_vkAcquireNextImageKHR(device, t->swapchain, WAIT_NS, f->acquire_sem, 0, &t->cur_img);
    }
    if (ar == VK_SUBOPTIMAL_KHR) t->recreate = 1;
    else if (ar != VK_SUCCESS) return -1;

    cur_slot = (int)(frame_cursor % FRAMES);
    cur_target = (int32_t)id;
    ops_len = 0;
    vertices.len = 0;
    memset(cur_mold, 0, sizeof cur_mold);
    cur_mold_radius = 0.0f;
    frame_min_x = frame_min_y = INT32_MAX;
    frame_max_x = frame_max_y = INT32_MIN;

    uint64_t last = t->img_frame[t->cur_img];
    if (!last || t->frame_seq < last || t->frame_seq - last >= 16) return 0;
    return (int32_t)(t->frame_seq - last + 1);
}

// Extends the frame's dirty box to cover a quad, clipped to the window.
static void frame_cover(float x, float y, float w, float h, int32_t sw, int32_t sh) {
    float x1 = x + w, y1 = y + h;
    if (!(x == x) || !(y == y) || !(x1 == x1) || !(y1 == y1)) return;
    float x0 = x < x1 ? x : x1;
    x1 = x < x1 ? x1 : x;
    float y0 = y < y1 ? y : y1;
    y1 = y < y1 ? y1 : y;
    if (x1 <= 0.0f || y1 <= 0.0f || x0 >= (float)sw || y0 >= (float)sh) return;
    if (x0 < 0.0f) x0 = 0.0f;
    if (y0 < 0.0f) y0 = 0.0f;
    if (x1 > (float)sw) x1 = (float)sw;
    if (y1 > (float)sh) y1 = (float)sh;
    int32_t ix0 = (int32_t)x0;
    int32_t iy0 = (int32_t)y0;
    int32_t ix1 = (int32_t)x1;
    int32_t iy1 = (int32_t)y1;
    if ((float)ix1 < x1) ix1++;
    if ((float)iy1 < y1) iy1++;
    if (ix0 < frame_min_x) frame_min_x = ix0;
    if (iy0 < frame_min_y) frame_min_y = iy0;
    if (ix1 > frame_max_x) frame_max_x = ix1;
    if (iy1 > frame_max_y) frame_max_y = iy1;
}

void vk_gpu_clear(int32_t x, int32_t y, int32_t w, int32_t h) {
    if (cur_target < 0) return;
    VkTarget *t = &targets[cur_target];
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > t->w) w = t->w - x;
    if (y + h > t->h) h = t->h - y;
    if (w <= 0 || h <= 0) return;
    uint32_t first = (uint32_t)(vertices.len / BOX_BYTES);
    uint8_t *to = room_for(&vertices, BOX_BYTES, &frames[cur_slot].vertices, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    if (!to) return;
    const float quad[FIELDS] = {(float)x, (float)y, (float)w, (float)h};
    memcpy(to, quad, sizeof quad);
    vertices.len += BOX_BYTES;
    frame_cover((float)x, (float)y, (float)w, (float)h, t->w, t->h);
    if (ops_len && ops[ops_len - 1].kind == OP_CLEAR) ops[ops_len - 1].clear.count++;
    else push_op((Op){.kind = OP_CLEAR, .clear = {first, 1}});
}

void vk_gpu_mold(int32_t x, int32_t y, int32_t w, int32_t h, float radius) {
    cur_mold[0] = (float)x; cur_mold[1] = (float)y;
    cur_mold[2] = (float)w; cur_mold[3] = (float)h;
    cur_mold_radius = radius;
}

void vk_gpu_draw(const float *boxes, size_t n, uint32_t image) {
    if (cur_target < 0 || n < FIELDS) return;
    uint32_t count = (uint32_t)(n / FIELDS);
    uint32_t first = (uint32_t)(vertices.len / BOX_BYTES);
    size_t bytes = (size_t)count * BOX_BYTES;
    uint8_t *to = room_for(&vertices, bytes, &frames[cur_slot].vertices, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT);
    if (!to) return;
    memcpy(to, boxes, bytes);
    vertices.len += bytes;
    VkTarget *t = &targets[cur_target];
    for (uint32_t i = 0; i < count; i++) {
        const float *b = boxes + (size_t)i * FIELDS;
        frame_cover(b[0], b[1], b[2], b[3], t->w, t->h);
    }
    Op op = {.kind = OP_DRAW, .draw = {first, count, image, {cur_mold[0], cur_mold[1], cur_mold[2], cur_mold[3]}, cur_mold_radius}};
    push_op(op);
    has_draw_op = 1;
}

// Image barriers that go together in one command.
typedef struct {
    VkCommandBuffer cmd;
    VkFlags src, dst;
    uint32_t n;
    VkImageMemoryBarrier b[MAX_BARRIERS];
} Barriers;

static void flush_barriers(Barriers *q) {
    if (q->n) p_vkCmdPipelineBarrier(q->cmd, q->src, q->dst, 0, 0, NULL, 0, NULL, q->n, q->b);
    q->n = 0;
    q->src = q->dst = 0;
}

static void add_barrier(Barriers *q, VkImage img, int32_t old_l, int32_t new_l,
                        VkFlags src_stage, VkFlags dst_stage, VkFlags src_acc, VkFlags dst_acc) {
    if (q->n == MAX_BARRIERS) flush_barriers(q);
    q->src |= src_stage;
    q->dst |= dst_stage;
    q->b[q->n++] = (VkImageMemoryBarrier){
        .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
        .srcAccessMask = src_acc, .dstAccessMask = dst_acc,
        .oldLayout = old_l, .newLayout = new_l,
        .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
        .image = img, .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1},
    };
}

static VkImage image_of(const Upload *u, int **inited) {
    if (u->kind == UP_ATLAS) { *inited = &atlas_init; return atlas_img; }
    if (u->kind == UP_RAMP) { *inited = &ramps_init; return ramps_img; }
    if (u->kind != UP_IMAGE || !u->image_id || u->image_id > images_len || !images[u->image_id - 1].alive) return 0;
    *inited = &images[u->image_id - 1].initialized;
    return images[u->image_id - 1].image;
}

// Records uploads that do not write over each other: the letters of a frame are a single copy, with one barrier before
// and one after. The last barriers stay in `q`. An upload of zero `kind`, or not in `order`, is skipped.
static void emit_uploads(Barriers *q, const Upload *list, size_t n, int order) {
    VkBufferImageCopy regs[32];
    int *inited = NULL;
    flush_barriers(q);
    for (int phase = 0; phase < 3; phase++) {
        int seen = 0;
        for (size_t i = 0; i < n; i++) {
            const Upload *u = &list[i];
            VkImage img = u->in_order == order ? image_of(u, &inited) : 0;
            if (!img || (u->kind != UP_IMAGE && (seen & (1 << u->kind)))) continue;
            seen |= 1 << u->kind;
            if (phase == 0) {
                add_barrier(q, img, *inited ? VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL : VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                            *inited ? VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT : VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                            0, VK_ACCESS_TRANSFER_WRITE_BIT);
            } else if (phase == 1) {
                uint32_t k = 0;
                for (size_t j = i; j < n; j++) {
                    const Upload *v = &list[j];
                    if (v->kind != u->kind || v->in_order != order || v->image_id != u->image_id) continue;
                    if (k == sizeof regs / sizeof *regs) {
                        p_vkCmdCopyBufferToImage(q->cmd, staging.buf, img, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, k, regs);
                        k = 0;
                    }
                    regs[k++] = (VkBufferImageCopy){
                        .bufferOffset = staging.base + v->off,
                        .imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
                        .imageOffset = {v->x, v->y, 0}, .imageExtent = {(uint32_t)v->w, (uint32_t)v->h, 1},
                    };
                }
                p_vkCmdCopyBufferToImage(q->cmd, staging.buf, img, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, k, regs);
            } else {
                add_barrier(q, img, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                            VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                            VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_SHADER_READ_BIT);
                *inited = 1;
            }
        }
        if (phase == 0) flush_barriers(q);
    }
}

// Binds images from `first` on: the atlas, the ramps, and the one of the draw.
static void push_images(VkCommandBuffer cmd, uint32_t first, VkImageView image) {
    const VkImageView views[3] = {atlas_view, ramps_view, image};
    VkDescriptorImageInfo info[3];
    VkWriteDescriptorSet w[3];
    for (uint32_t i = first; i < 3; i++) {
        info[i] = (VkDescriptorImageInfo){.imageView = views[i], .imageLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL};
        w[i] = (VkWriteDescriptorSet){
            .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstBinding = i, .descriptorCount = 1,
            .descriptorType = VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, .pImageInfo = &info[i],
        };
    }
    p_vkCmdPushDescriptorSetKHR(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, pipe_layout, 0, 3 - first, &w[first]);
}

int32_t vk_gpu_end(uint32_t id, const int32_t *rects, size_t n) {
    if (!device || cur_slot < 0 || cur_target != (int32_t)id) return -1;
    VkTarget *t = &targets[id];
    FrameSlot *f = &frames[cur_slot];
    VkCommandBuffer cmd = f->cmd;
    int32_t status = -1;

    // Beginning also resets it.
    VkCommandBufferBeginInfo cbi = {.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO, .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
    if (p_vkBeginCommandBuffer(cmd, &cbi) != VK_SUCCESS) goto done;

    // Hoisted uploads execute once before the render pass, all together unless one may write over another.
    Barriers q = {.cmd = cmd};
    for (size_t i = 0, j; i < uploads_len; i = j) {
        for (j = i + 1; j < uploads_len && !uploads[j].over; j++) {}
        emit_uploads(&q, &uploads[i], j - i, 0);
    }
    VkImage fixed[2] = {atlas_img, ramps_img};
    int *fixed_init[2] = {&atlas_init, &ramps_init};
    for (int i = 0; i < 2; i++) {
        if (*fixed_init[i]) continue;
        add_barrier(&q, fixed[i], VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
                    VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, VK_ACCESS_SHADER_READ_BIT);
        *fixed_init[i] = 1;
    }
    // After its first frame, the render pass does the transitions of the window's image.
    if (!t->img_frame[t->cur_img]) {
        add_barrier(&q, t->imgs[t->cur_img], VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
                    VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, 0, 0);
    }
    flush_barriers(&q);

    VkRect2D area = {{0, 0}, {(uint32_t)t->w, (uint32_t)t->h}};
    if (frame_max_x > frame_min_x && frame_max_y > frame_min_y) {
        int32_t x0 = frame_min_x < 0 ? 0 : frame_min_x;
        int32_t y0 = frame_min_y < 0 ? 0 : frame_min_y;
        int32_t x1 = frame_max_x > t->w ? t->w : frame_max_x;
        int32_t y1 = frame_max_y > t->h ? t->h : frame_max_y;
        if (x1 > x0 && y1 > y0) {
            area.offset = (VkOffset2D){x0, y0};
            area.extent = (VkExtent2D){(uint32_t)(x1 - x0), (uint32_t)(y1 - y0)};
        }
    }
    VkRenderPassBeginInfo rpbi = {
        .sType = VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO,
        .renderPass = render_pass, .framebuffer = t->fbs[t->cur_img],
        .renderArea = area,
    };
    VkViewport vp = {0.0f, 0.0f, (float)t->w, (float)t->h, 0.0f, 1.0f};
    VkRect2D sc = {{0, 0}, {(uint32_t)t->w, (uint32_t)t->h}};
    const VkFlags both = VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT;
    Push last_push = {.size = {(float)t->w, (float)t->h}};
    VkImageView bound_img = ramps_view;
    VkPipeline bound_pipe = 0;
    p_vkCmdSetViewport(cmd, 0, 1, &vp);
    p_vkCmdSetScissor(cmd, 0, 1, &sc);
    p_vkCmdPushConstants(cmd, pipe_layout, both, 0, sizeof last_push, &last_push);
    push_images(cmd, 0, bound_img);
    if (vertices.len > 0) p_vkCmdBindVertexBuffers(cmd, 0, 1, &vertices.buf, &vertices.base);

    p_vkCmdBeginRenderPass(cmd, &rpbi, VK_SUBPASS_CONTENTS_INLINE);
    for (size_t i = 0; i < ops_len; i++) {
        const Op *op = &ops[i];
        if (op->kind == OP_SPLIT_UPLOAD) {
            p_vkCmdEndRenderPass(cmd);
            size_t j = i;
            for (; j < ops_len && ops[j].kind == OP_SPLIT_UPLOAD; j++) {
                emit_uploads(&q, &uploads[ops[j].split.up_index], 1, 1);
            }
            flush_barriers(&q);
            p_vkCmdBeginRenderPass(cmd, &rpbi, VK_SUBPASS_CONTENTS_INLINE);
            i = j - 1;
            continue;
        }
        VkPipeline pipe = op->kind == OP_CLEAR ? clear_pipeline : pipeline;
        if (pipe != bound_pipe) {
            p_vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, pipe);
            bound_pipe = pipe;
        }
        if (op->kind == OP_CLEAR) {
            p_vkCmdDraw(cmd, 4, op->clear.count, 0, op->clear.first);
            continue;
        }
        Push pc = {
            .mold = {op->draw.mold[0], op->draw.mold[1], op->draw.mold[2], op->draw.mold[3]},
            .size = {(float)t->w, (float)t->h},
            .mold_radius = op->draw.mold_radius,
        };
        if (memcmp(&pc, &last_push, sizeof pc) != 0) {
            p_vkCmdPushConstants(cmd, pipe_layout, both, 0, sizeof pc, &pc);
            last_push = pc;
        }
        uint32_t img_id = op->draw.image;
        VkImageView view = 0;
        if (img_id > 0 && img_id <= images_len && images[img_id - 1].alive) {
            view = images[img_id - 1].view;
            images[img_id - 1].last_used = submit_seq + 1;
        }
        // A draw without an image never reads it: the one that was there stays.
        if (view && view != bound_img) {
            push_images(cmd, 2, view);
            bound_img = view;
        }
        p_vkCmdDraw(cmd, 4, op->draw.count, 0, op->draw.first);
    }
    p_vkCmdEndRenderPass(cmd);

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
    claimed = 0;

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
    staging.len = vertices.len = 0;
    cur_slot = -1;
    cur_target = -1;
    return status;
}

void vk_gpu_image_free(uint32_t image);

uint32_t vk_gpu_image(const uint32_t *px, size_t n, int32_t w, int32_t h) {
    if (!ready() || w <= 0 || h <= 0 || n < (size_t)w * (size_t)h) return 0;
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
        idx = images_len;
    }
    Tex tex = {.alive = 1, .w = w, .h = h};
    if (create_image(w, h, VK_FORMAT_B8G8R8A8_UNORM, &tex.image) < 0) return 0;
    if (place_image(VK_FORMAT_B8G8R8A8_UNORM, &tex.image, &tex.view, &tex.mem) < 0) return 0;
    images[idx] = tex;
    if (idx == images_len) images_len++;
    uint32_t id = (uint32_t)(idx + 1);
    if (host_copy ? host_write(tex.image, &images[idx].initialized, 0, 0, w, h, px) < 0
                  : queue_upload(UP_IMAGE, id, 0, 0, w, h, px, (size_t)w * (size_t)h * 4, 0, 0) < 0) {
        vk_gpu_image_free(id);
        return 0;
    }
    return id;
}

// Same-size pixels go straight into the existing texture when no frame on its way can be reading it.
int32_t vk_gpu_image_update(uint32_t image, const uint32_t *px, size_t n, int32_t w, int32_t h) {
    if (!ready() || image == 0 || image > images_len || w <= 0 || h <= 0 || n < (size_t)w * (size_t)h) return -1;
    Tex *t = &images[image - 1];
    if (!t->alive || !t->initialized || t->w != w || t->h != h) return -1;
    if (t->last_used > completed_seq()) return -1;
    if (host_copy) return host_write(t->image, &t->initialized, 0, 0, w, h, px) < 0 ? -1 : 0;
    if (cur_slot < 0) return -1;
    return queue_upload(UP_IMAGE, image, 0, 0, w, h, px, (size_t)w * (size_t)h * 4, 0, 0) < 0 ? -1 : 0;
}

void vk_gpu_image_free(uint32_t image) {
    if (!ready() || image == 0 || image > images_len) return;
    Tex *t = &images[image - 1];
    if (!t->alive) return;
    // Its number can be of another image before the frame ends.
    for (size_t i = 0; i < uploads_len; i++) if (uploads[i].kind == UP_IMAGE && uploads[i].image_id == image) uploads[i].kind = 0;
    if (trash_len == trash_cap) {
        size_t nc = trash_cap ? trash_cap * 2 : 16;
        Trash *nt = realloc(trash, nc * sizeof *nt);
        if (!nt) {
            VkImage img = t->image;
            VkImageView view = t->view;
            ImgMem mem = t->mem;
            *t = (Tex){0};
            p_vkQueueWaitIdle(queue);
            if (view) p_vkDestroyImageView(device, view, NULL);
            if (img) p_vkDestroyImage(device, img, NULL);
            img_mem_free(mem);
            return;
        }
        trash = nt; trash_cap = nc;
    }
    trash[trash_len++] = (Trash){t->image, t->view, t->mem, cur_slot >= 0 ? submit_seq + 1 : submit_seq};
    *t = (Tex){0};
    if (trash_len >= TRASH_MAX) sweep_trash(0);
}

void vk_gpu_letter(const uint8_t *bits, size_t n, int32_t x, int32_t y, int32_t w, int32_t h) {
    if (!ready() || x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > ATLAS || y + h > ATLAS || n < (size_t)w * (size_t)h || !claim()) return;
    if (y < atlas_y || (y == atlas_y && x <= atlas_x)) atlas_again = submit_seq + 1;
    else if (atlas_again && last_done >= atlas_again) atlas_again = 0;
    atlas_x = x;
    atlas_y = y;
    if (host_copy && !atlas_again && host_write(atlas_img, &atlas_init, x, y, w, h, bits) == 0) return;
    int over = atlas_again == submit_seq + 1;
    queue_upload(UP_ATLAS, 0, x, y, w, h, bits, (size_t)w * (size_t)h, has_draw_op && over, over);
}

void vk_gpu_ramp(int32_t row, const uint32_t *px, size_t n) {
    if (!ready() || row < 0 || row >= RAMPS || n < 256 || !claim()) return;
    uint64_t bit = 1ULL << (unsigned)row;
    int over = (ramps_used & bit) != 0;
    ramps_used |= bit;
    if (host_copy && !over && host_write(ramps_img, &ramps_init, 0, row, 256, 1, px) == 0) return;
    queue_upload(UP_RAMP, 0, 0, row, 256, 1, px, 256 * 4, has_draw_op && over, over);
}

// Reclaims finished trash and the buffers of large frames when idle.
void vk_gpu_rest(void) {
    if (!ready()) return;
    last_done = completed_seq();
    sweep_trash_done(last_done);
    // Uploads that wait for the next frame are in its slot.
    if (cur_slot < 0 && !uploads_len) claimed = 0;
    for (int i = 0; i < FRAMES; i++) {
        if ((claimed && (uint32_t)i == frame_cursor % FRAMES) || p_vkGetFenceStatus(device, frames[i].fence) != VK_SUCCESS) continue;
        free_big(&frames[i].vertices);
        free_big(&frames[i].staging);
    }
}
