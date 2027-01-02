#ifndef ZITRO_ENDIAN_H
#define ZITRO_ENDIAN_H
/* Apple has this header in machine/ and with other names. Without them Pico would take every processor for big-endian. */
#include <machine/endian.h>
#define __BYTE_ORDER BYTE_ORDER
#define __BIG_ENDIAN BIG_ENDIAN
#define __LITTLE_ENDIAN LITTLE_ENDIAN
#endif
