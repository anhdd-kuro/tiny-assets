// Fixed-arity C adapter for the libvips 8.18 ABI shipped by sharp (no headers).
// Keep only the active image reference. The caller owns the immutable input
// through ta_close_image and must disable the libvips operation cache at startup.
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

typedef struct VipsImage VipsImage;
extern const char *vips_foreign_find_load_buffer(const void *, size_t);
extern VipsImage *vips_image_new_from_buffer(const void *, size_t, const char *, ...);
extern int vips_image_get_width(const VipsImage *);
extern int vips_image_get_height(const VipsImage *);
extern int vips_image_get_n_pages(VipsImage *);
extern int vips_image_get_string(const VipsImage *, const char *, const char **);
extern size_t vips_image_get_typeof(const VipsImage *, const char *);
extern int vips_image_get_format(const VipsImage *);
extern int vips_image_get_interpretation(const VipsImage *);
extern int vips_image_hasalpha(VipsImage *);
extern int vips_autorot(VipsImage *, VipsImage **, ...);
extern int vips_colourspace(VipsImage *, VipsImage **, int, ...);
extern int vips_icc_transform(VipsImage *, VipsImage **, const char *, ...);
extern void *vips_array_double_new(const double *, int);
extern void vips_area_unref(void *);
extern int vips_flatten(VipsImage *, VipsImage **, ...);
extern int vips_resize(VipsImage *, VipsImage **, double, ...);
extern int vips_smartcrop(VipsImage *, VipsImage **, int, int, ...);
extern int vips_cast(VipsImage *, VipsImage **, int, ...);
extern int vips_premultiply(VipsImage *, VipsImage **, ...);
extern int vips_unpremultiply(VipsImage *, VipsImage **, ...);
extern int vips_image_write_to_buffer(VipsImage *, const char *, void **, size_t *, ...);
extern int vips_avg(VipsImage *, double *, ...);
extern void vips_error_clear(void);
extern void g_object_unref(void *);
extern void g_free(void *);
extern void *g_object_ref(void *);

enum { SRGB = 22, CMYK = 15, CENTRE = 1, ATTENTION = 3 };

const uint8_t *ta_open_image(const uint8_t *input, size_t len, uint64_t *info, size_t count) {
    if (count < 8) return NULL;
    vips_error_clear();
    const char *loader = vips_foreign_find_load_buffer(input, len);
    if (!loader) return NULL;
    if (!strcmp(loader, "VipsForeignLoadPngBuffer")) info[6] = 1;
    else if (!strcmp(loader, "VipsForeignLoadJpegBuffer")) info[6] = 2;
    else if (!strcmp(loader, "VipsForeignLoadWebpBuffer")) info[6] = 3;
    else if (!strcmp(loader, "VipsForeignLoadHeifBuffer")) info[6] = 4;
    else return NULL;

    VipsImage *src = vips_image_new_from_buffer(input, len, "[fail-on=error]", NULL);
    if (!src) return NULL;
    VipsImage *rotated = NULL;
    const char *compression = NULL;
    if (vips_image_get_n_pages(src) > 1) info[7] = 1;
    else if (info[6] == 4 && (vips_image_get_string(src, "heif-compression", &compression) ||
                             !compression || strcmp(compression, "av1"))) info[7] = 2;
    else if ((int64_t)vips_image_get_width(src) * vips_image_get_height(src) <= 256000000 &&
             !vips_autorot(src, &rotated, NULL)) {
        info[3] = vips_image_get_width(rotated);
        info[4] = vips_image_get_height(rotated);
    }
    g_object_unref(src);
    return (const uint8_t *)rotated;
}

void ta_close_image(const uint8_t *image) { g_object_unref((void *)image); }

// Each operation creates a lazy pipeline node retaining its own inputs.
#define APPLY(call) do { if ((call)) goto cleanup; g_object_unref(image); image = next; next = NULL; } while (0)

const uint8_t *ta_render_image(const uint8_t *handle, const uint8_t *suffix, size_t n,
                               double ratio, uint64_t crop, uint64_t width, uint64_t height,
                               uint64_t *info, size_t count) {
    char options[256];
    if (n >= sizeof options || count < 8 || !(ratio > 0 && ratio <= 1)) return NULL;
    memcpy(options, suffix, n);
    options[n] = 0;
    VipsImage *image = g_object_ref((void *)handle), *next = NULL, *decoded = NULL;
    void *encoded = NULL;
    size_t length = 0;
    if (vips_image_get_typeof(image, "icc-profile-data")) {
        if (!vips_icc_transform(image, &next, "srgb", "embedded", 1, "intent", 0, NULL)) {
            g_object_unref(image);
            image = next;
            next = NULL;
        } else {
            // Like sharp, retain usable pixels if the embedded profile is invalid.
            vips_error_clear();
        }
    } else if (vips_image_get_interpretation(image) == CMYK) {
        APPLY(vips_icc_transform(image, &next, "srgb", "input-profile", "cmyk", NULL));
    }
    if (vips_image_get_interpretation(image) != SRGB) {
        APPLY(vips_colourspace(image, &next, SRGB, NULL));
    }
    if (info[5] == 2 && vips_image_hasalpha(image)) {
        const double white[] = {255, 255, 255};
        void *background = vips_array_double_new(white, 3);
        int rc = vips_flatten(image, &next, "background", background, NULL);
        vips_area_unref(background);
        APPLY(rc);
    }
    int format = vips_image_get_format(image);
    int alpha = ratio < 1 && vips_image_hasalpha(image);
    if (alpha) {
        APPLY(vips_premultiply(image, &next, NULL));
        APPLY(vips_cast(image, &next, format, NULL));
    }
    if (ratio < 1) APPLY(vips_resize(image, &next, ratio, NULL));
    if (crop) {
        int w = vips_image_get_width(image), h = vips_image_get_height(image);
        int tw = width < (uint64_t)w ? (int)width : w;
        int th = height < (uint64_t)h ? (int)height : h;
        if (tw != w || th != h) {
            APPLY(vips_smartcrop(image, &next, tw, th, "interesting", crop == 2 ? ATTENTION : CENTRE,
                                 "premultiplied", alpha, NULL));
        }
    }
    if (alpha) {
        APPLY(vips_unpremultiply(image, &next, NULL));
        APPLY(vips_cast(image, &next, format, NULL));
    }
    if (vips_image_write_to_buffer(image, options, &encoded, &length, NULL)) goto cleanup;

    // Force a complete decode before returning bytes to the file writer.
    decoded = vips_image_new_from_buffer(encoded, length, "[fail-on=error]", NULL);
    double average;
    if (!decoded || vips_image_get_width(decoded) != vips_image_get_width(image) ||
        vips_image_get_height(decoded) != vips_image_get_height(image) || vips_avg(decoded, &average, NULL))
        goto cleanup;
    info[0] = length;
    info[1] = vips_image_get_width(decoded);
    info[2] = vips_image_get_height(decoded);
    info[7] = 0;
cleanup:
    if (decoded) g_object_unref(decoded);
    g_object_unref(image);
    if (info[7]) {
        g_free(encoded);
        return NULL;
    }
    return encoded;
}
