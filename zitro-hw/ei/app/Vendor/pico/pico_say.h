#ifndef PICO_SAY_H
#define PICO_SAY_H
#include <stdint.h>
/* 16 kHz, 16 bit, mono. Not thread-safe; only one may be open at a time. The caller frees pcm. */
typedef struct pico_say pico_say_t;
pico_say_t *pico_say_open(const char *ta, const char *sg);
int pico_say(pico_say_t *p, const char *text, int16_t **pcm, int *count);
void pico_say_close(pico_say_t *p);
#endif
