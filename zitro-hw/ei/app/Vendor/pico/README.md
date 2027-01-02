# PicoTTS

Speech output by SVOX AG, Apache License 2.0 (`lib/NOTICE`), from
[DiUS/esp-picotts](https://github.com/DiUS/esp-picotts) at commit `4ff043750e937587194a5cfc7c8b1bfe494183ae`, the port for the ESP32.
One change: `PR_TRACE_PATHCOST` in `lib/picopr.c` is off. That leftover from debugging appended names to a buffer of 1000 bytes without checking its length.
`lib/` is the engine, `lang/` the voices for German, British English, French and Italian.

Our own: `pico_say.c` and `pico_say.h` (one call for a whole text) and `endian.h`. Apple names the byte order differently;
without that file Pico would take every processor for big-endian.
