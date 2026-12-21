/* LD_PRELOAD shim for the NVIDIA 570-595 multi-GPU NVENC bug.
 * On a multi-GPU host where the container is given one GPU, libnvidia-encode asks the driver for
 * every attached GPU (RM control GET_ATTACHED_IDS / GET_PROBED_IDS), tries to init the hidden ones
 * and fails the session with NV_ENC_ERR_UNSUPPORTED_DEVICE. This drops GPUs the container cannot
 * open from those answers. Same idea as Selkies' pixelflux filter, which stays off here because the
 * container's /proc shows only its own GPU. Never empties the list. NVGPUFILTER_DEBUG=1 logs. */
#define _GNU_SOURCE
#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef struct { uint32_t h_client, h_object, cmd, flags; uint64_t params; uint32_t params_size, status; } rm_control;
#define RM_CONTROL_REQ 0xC020462AUL
#define SIZE_BITS (0x3FFFUL << 16)
#define MAX_GPUS 32
#define INVALID_ID 0xFFFFFFFFu

static int (*real_ioctl)(int, unsigned long, ...);

static int id_to_minor(uint32_t id) {
    unsigned want_bus = (id >> 8) & 0xFF, want_full = id >> 8, dom, bus, slot, fn;
    DIR *d = opendir("/proc/driver/nvidia/gpus");
    if (!d) return -1;
    struct dirent *e; int minor = -1;
    while ((e = readdir(d))) {
        if (sscanf(e->d_name, "%x:%x:%x.%x", &dom, &bus, &slot, &fn) != 4) continue;
        if (bus != want_bus && ((dom << 8) | bus) != want_full) continue;
        char path[300], line[256];
        snprintf(path, sizeof path, "/proc/driver/nvidia/gpus/%s/information", e->d_name);
        FILE *f = fopen(path, "r");
        if (f) { while (fgets(line, sizeof line, f)) if (sscanf(line, "Device Minor: %d", &minor) == 1) break; fclose(f); }
        break;
    }
    closedir(d);
    return minor;
}

static int reachable(uint32_t id) {
    int minor = id_to_minor(id);
    if (minor < 0) return 0;
    char p[32]; snprintf(p, sizeof p, "/dev/nvidia%d", minor);
    int fd = open(p, O_RDWR | O_CLOEXEC | O_NOCTTY);
    if (fd < 0) return 0;
    close(fd); return 1;
}

static void filter(rm_control *c) {
    uint32_t *ids = (uint32_t *)(uintptr_t)c->params, kept[MAX_GPUS];
    int total = 0, n = 0;
    for (; total < MAX_GPUS && ids[total] != INVALID_ID; total++) if (reachable(ids[total])) kept[n++] = ids[total];
    if (n > 0 && n < total) {
        for (int i = 0; i < MAX_GPUS; i++) ids[i] = i < n ? kept[i] : INVALID_ID;
    }
    if (getenv("NVGPUFILTER_DEBUG")) fprintf(stderr, "[nvgpufilter] cmd 0x%x: %d GPU(s) -> %d\n", c->cmd, total, n > 0 && n < total ? n : total);
}

int ioctl(int fd, unsigned long req, ...) {
    va_list ap; va_start(ap, req); void *arg = va_arg(ap, void *); va_end(ap);
    if (!real_ioctl) real_ioctl = (int (*)(int, unsigned long, ...))dlsym(RTLD_NEXT, "ioctl");
    int rc = real_ioctl(fd, req, arg);
    if (rc == 0 && arg && (req & ~SIZE_BITS) == (RM_CONTROL_REQ & ~SIZE_BITS)) {
        int saved = errno;
        rm_control *c = arg;
        if (c->status == 0 && c->params &&
            ((c->cmd == 0x0201 && c->params_size == 4 * MAX_GPUS) || (c->cmd == 0x0214 && c->params_size == 8 * MAX_GPUS)))
            filter(c);
        errno = saved;
    }
    return rc;
}
