// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
// Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
// GNU GPL; changed for full-resolution RAWs.
/* filmdump: every film the camera knows, with the numbers of its look that
 * the darkroom uses after the colour table, as JSON on stdout.
 *
 * Built against an M-Film source tree (tools/update_from_mfilm.sh), so the
 * darkroom here reads the same films the camera does:
 *
 *   filmdump FOSFILMS.BIN > films.json
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "fos.h"
#include "fos_dev.h"

/* what fos_film.c and fos_looks.c need from the port */
void *fos_port_alloc(int size) { return malloc((size_t) size); }
void fos_port_free(void *p) { free(p); }

static void str(const char *k, const char *v, int last)
{
    printf("\"%s\": \"", k);
    for (const char *c = v ? v : ""; *c; c++)
    {
        if (*c == '"' || *c == '\\') putchar('\\');
        putchar(*c);
    }
    printf("\"%s", last ? "" : ", ");
}

static void arr(const char *k, const float *v, int n)
{
    printf("\"%s\": [", k);
    for (int i = 0; i < n; i++) printf("%s%.6g", i ? ", " : "", (double) v[i]);
    printf("], ");
}

int main(int argc, char **argv)
{
    if (argc != 2) { fprintf(stderr, "usage: filmdump FOSFILMS.BIN\n"); return 2; }
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror(argv[1]); return 1; }
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *blob = malloc((size_t) n);         /* kept: the films point into it */
    if (!blob || fread(blob, 1, (size_t) n, f) != (size_t) n || !fos_films_load(blob, (int) n))
    {
        fprintf(stderr, "%s: not a film file\n", argv[1]);
        return 1;
    }
    fclose(f);

    printf("{\n");
#ifdef MFILM_VERSION
    printf("  \"mfilm_version\": \"%s\",\n", MFILM_VERSION);
#endif
    printf("  \"films\": [\n");
    for (int i = 0; i < fos_nfilms; i++)
    {
        const struct fos_film *F = &fos_films[i];
        const struct fos_look *L = fos_look_of(F->key);
        if (!L) { fprintf(stderr, "film %s has no look\n", F->key); return 1; }
        printf("    {\"index\": %d, ", i);
        str("key", F->key, 0);
        str("brand", F->brand, 0);
        str("name", F->name, 0);
        str("shortname", F->shortname, 0);
        str("process", F->process, 0);
        printf("\"iso\": %d, \"kelvin\": %d, ", F->box_iso, F->kelvin);
        printf("\"slide\": %d, \"mono\": %d, \"ev\": %.6g, ", L->slide, L->mono, (double) L->ev);
        printf("\"halation\": %.6g, \"hal_thr\": %.6g, ", (double) L->halation, (double) L->hal_thr);
        arr("hal_tint", L->hal_tint, 3);
        printf("\"grain\": %.6g, \"grain_size\": %.6g}%s\n", (double) L->grain, (double) L->grain_size,
               i == fos_nfilms - 1 ? "" : ",");
    }
    printf("  ]\n}\n");
    return 0;
}
