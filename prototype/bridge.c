// Fixed-arity adapter for libvips' variadic C ABI. Sharp ships the dylib without headers.
#include "tiny.h"
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <sys/stat.h>
#include <unistd.h>

typedef struct VipsImage VipsImage;
extern int vips_init(const char *);
extern void vips_cache_set_max(int);
extern void vips_error_clear(void);
extern const char *vips_error_buffer(void);
extern VipsImage *vips_image_new_from_buffer(const void *, size_t, const char *, ...);
extern int vips_image_get_width(const VipsImage *);
extern int vips_image_get_height(const VipsImage *);
extern int vips_image_get_n_pages(VipsImage *);
extern int vips_autorot(VipsImage *, VipsImage **, ...);
extern int vips_image_write_to_buffer(VipsImage *, const char *, void **, size_t *, ...);
extern int vips_avg(VipsImage *, double *, ...);
extern void g_object_unref(void *);
extern void g_free(void *);
extern int tiny_window(int (*)(const uint8_t *, size_t));

const uint8_t *tiny_encode(const uint8_t *bytes, size_t n, const uint8_t *suffix,
                           size_t count, uint64_t *length) {
    char options[256];
    if (count >= sizeof options) return NULL;
    memcpy(options, suffix, count);
    options[count] = 0;
    VipsImage *image = vips_image_new_from_buffer(bytes, n, "[fail-on=error]", NULL);
    if (!image) return NULL;
    void *buffer = NULL;
    size_t size = 0;
    VipsImage *upright = NULL;
    if ((int64_t)vips_image_get_width(image) * vips_image_get_height(image) <= 256000000 &&
        vips_image_get_n_pages(image) == 1 && !vips_autorot(image, &upright, NULL)) {
        if (vips_image_write_to_buffer(upright, options, &buffer, &size, NULL)) {
            g_free(buffer);
            buffer = NULL;
        }
        g_object_unref(upright);
    }
    g_object_unref(image);
    *length = size;
    return buffer;
}

bool tiny_verify(const uint8_t *data, uint64_t length) {
    VipsImage *image = vips_image_new_from_buffer(data, length, "[fail-on=error]", NULL);
    if (!image) return false;
    double average;
    bool valid = !vips_avg(image, &average, NULL);
    g_object_unref(image);
    return valid;
}

void tiny_release(const uint8_t *data) { g_free((void *)data); }

int tiny_save(const uint8_t *name, size_t count, const uint8_t *data, uint64_t length) {
    char *file = strndup((const char *)name, count);
    if (!file) return 2;
    int fd = open(file, O_WRONLY | O_CREAT | O_EXCL, 0600);
    int result = errno == EEXIST ? 1 : 2;
    if (fd >= 0) {
        while (length) {
            ssize_t n = write(fd, data, length);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) break;
            length -= n;
            data += n;
        }
        if (close(fd) || length) unlink(file);
        else result = 0;
    }
    free(file);
    return result;
}

static int process(const uint8_t *name, size_t count) {
    int fd = open((const char *)name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return 2;
    struct stat info;
    int result = 2;
    if (!fstat(fd, &info) && S_ISREG(info.st_mode) && info.st_size > 0 && info.st_size <= 500000000) {
        size_t size = info.st_size, offset = 0;
        uint8_t *bytes = malloc(size);
        while (bytes && offset < size) {
            ssize_t n = read(fd, bytes + offset, size - offset);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) break;
            offset += n;
        }
        if (offset == size) {
            vips_error_clear();
            result = tiny_compress(name, count, bytes, size);
            if (blood_last_trap_code()) result = 2;
            if (result == 2) fprintf(stderr, "Compression failed. %s\n", vips_error_buffer());
        }
        free(bytes);
    }
    close(fd);
    return result;
}

int main(int argc, char **argv) {
    if (vips_init(argv[0])) return 2;
    // Input slices belong to the caller and expire after each job.
    vips_cache_set_max(0);
    if (argc == 1) return tiny_window(process);
    int code = 0;
    for (int i = 1; i < argc; ++i) {
        int result = process((const uint8_t *)argv[i], strlen(argv[i]));
        if (result > 1) code = 2;
        printf("%s %s\n", result == 0 ? "saved" : result == 1 ? "skipped" : "failed", argv[i]);
    }
    return code;
}
