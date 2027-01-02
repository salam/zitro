/* Zitro: one call for a whole text. Runs PicoTTS with a German or British voice from files. */
#include "picoapi.h"
#include "picoapid.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "pico_say.h"
struct pico_say { void *mem; pico_System sys; pico_Resource ta, sg; pico_Engine eng; };
static int fail(pico_say_t *p) { pico_say_close(p); return 0; }
pico_say_t *pico_say_open(const char *ta, const char *sg) {
    pico_say_t *p = calloc(1, sizeof *p); if (!p) return NULL; const size_t n = 10000000; p->mem = calloc(1, n); pico_Retstring name;
    if (!p->mem || pico_initialize(p->mem, n, &p->sys)) { fail(p); return NULL; }
    if (pico_loadResource(p->sys, (const pico_Char *)ta, &p->ta) || pico_loadResource(p->sys, (const pico_Char *)sg, &p->sg) || pico_createVoiceDefinition(p->sys, (const pico_Char *)"zitro")) { fail(p); return NULL; }
    if (pico_getResourceName(p->sys, p->ta, name) || pico_addResourceToVoiceDefinition(p->sys, (const pico_Char *)"zitro", (const pico_Char *)name)) { fail(p); return NULL; }
    if (pico_getResourceName(p->sys, p->sg, name) || pico_addResourceToVoiceDefinition(p->sys, (const pico_Char *)"zitro", (const pico_Char *)name) || pico_newEngine(p->sys, (const pico_Char *)"zitro", &p->eng)) { fail(p); return NULL; }
    return p;
}
void pico_say_close(pico_say_t *p) {
    if (!p) return;
    if (p->sys) { if (p->eng) pico_disposeEngine(p->sys, &p->eng); pico_releaseVoiceDefinition(p->sys, (const pico_Char *)"zitro"); if (p->sg) pico_unloadResource(p->sys, &p->sg); if (p->ta) pico_unloadResource(p->sys, &p->ta); pico_terminate(&p->sys); }
    free(p->mem); free(p);
}
int pico_say(pico_say_t *p, const char *text, int16_t **pcm, int *count) {
    *pcm = NULL; *count = 0; if (!p) return -1; pico_resetEngine(p->eng, PICO_RESET_SOFT);
    size_t left = strlen(text) + 1, room = 0; const pico_Char *at = (const pico_Char *)text; int16_t out[1024]; int16_t *all = NULL; int n = 0;      /* the closing zero tells Pico that the text ends */
    for (;;) {
        pico_Int16 put = 0, got = 0, type = 0; pico_Status s;
        if (left) { if (pico_putTextUtf8(p->eng, at, (pico_Int16)(left > 8000 ? 8000 : left), &put)) { free(all); return -2; } at += put; left -= put; }
        do {
            s = pico_getData(p->eng, out, sizeof out, &got, &type);
            if (s != PICO_STEP_BUSY && s != PICO_STEP_IDLE) { free(all); return -3; }
            if (got > 0) { size_t need = n + got / 2; if (need > room) { room = need * 2 + 16000; int16_t *m = realloc(all, room * 2); if (!m) { free(all); return -4; } all = m; } memcpy(all + n, out, got); n += got / 2; }
        } while (s == PICO_STEP_BUSY);
        if (!left) break; if (!put && !got) { free(all); return -5; }
    }
    *pcm = all; *count = n; return 0;
}
