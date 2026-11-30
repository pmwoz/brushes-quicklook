#ifndef BRUSHKIT_FFI_H
#define BRUSHKIT_FFI_H

#include <stddef.h>
#include <stdint.h>

typedef enum bqk_format {
    BQK_FORMAT_ABR = 0,
    BQK_FORMAT_BRUSH = 1,
    BQK_FORMAT_BRUSHSET = 2,
    BQK_FORMAT_KPP = 3,
    BQK_FORMAT_MYB = 4,
    BQK_FORMAT_BUNDLE = 5,
    BQK_FORMAT_GBR = 6,
    BQK_FORMAT_GIH = 7,
} bqk_format;

typedef struct bqk_preview_set bqk_preview_set;

/* One brush. Every pointer stays valid until bqk_preview_set_free. */
typedef struct bqk_entry {
    const char *name;               /* UTF-8, NUL-terminated */
    uint32_t width;                 /* 0 when unavailable */
    uint32_t height;
    const uint8_t *pixels;          /* width * height gray bytes, 255 = full ink; NULL when unavailable */
    const char *unavailable_reason; /* NULL when available */
    uint32_t source_width;          /* Original raster size; both 0 when unknown. */
    uint32_t source_height;
    const uint8_t *thumbnail;       /* PNG bytes of a Krita preset's own thumbnail, a stroke and never the tip; NULL when the entry has none */
    size_t thumbnail_len;           /* 0 when thumbnail is NULL */
} bqk_entry;

/* Parses len bytes as format. Tips are downsampled so the larger side is at most max_cell.
   Before building each brush the parser checks whether stop_after_ms have passed since the call began.
   Once they have, it returns the brushes built so far and bqk_preview_set_not_reached counts the rest.
   Parsing the file's index and the brush being built at that moment are not interrupted.
   bytes must be readable for len bytes and may be NULL only when len is 0. error may be NULL.
   Returns NULL on failure and stores a message in *error, freed by the caller with bqk_string_free. */
bqk_preview_set *bqk_preview(const uint8_t *bytes, size_t len, bqk_format format, uint32_t max_cell, uint32_t stop_after_ms, char **error);
/* Like bqk_preview, but returns only the first count entries with an available tip, in bqk_preview order. Later entries are not built. */
bqk_preview_set *bqk_preview_first_available(const uint8_t *bytes, size_t len, bqk_format format, uint32_t max_cell, size_t count, uint32_t stop_after_ms, char **error);

/* In the four accessors below, set must be non-NULL, returned by bqk_preview or bqk_preview_first_available, and not yet freed. */
/* NULL when the file carries no set name. */
const char *bqk_preview_set_name(const bqk_preview_set *set);
size_t bqk_preview_set_count(const bqk_preview_set *set);
/* Brushes not built because stop_after_ms passed. 0 when the parser reached the end of the file. */
size_t bqk_preview_set_not_reached(const bqk_preview_set *set);
/* index must be below bqk_preview_set_count. */
bqk_entry bqk_preview_set_entry(const bqk_preview_set *set, size_t index);
/* Both free functions accept NULL. Pass only a pointer this library returned, and free it once. */
void bqk_preview_set_free(bqk_preview_set *set);
void bqk_string_free(char *s);

#endif
