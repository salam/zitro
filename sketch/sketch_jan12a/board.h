// The board Zitro is built for. One sketch, two sticks; the build picks the board (verify.sh
// compiles both). Functions live here, not in the .ino, so Arduino's generated prototypes stay
// below the types they use.
#pragma once

#include <Arduino.h>
#include <M5Unified.h>

// M5StickC Plus2: ESP32, buttons A (front), B (side) and C (PWR, other side), GPIO4 keeps it powered.
// M5Stack StickS3: ESP32-S3, buttons A (KEY1) and B (KEY2) only; the power button belongs to its
// power chip (M5PM1). ES8311 codec with a real speaker.
#if defined(CONFIG_IDF_TARGET_ESP32S3)
  #define ZITRO_STICKS3 1
  #define BUTTON_A_GPIO GPIO_NUM_11
  #define BUTTON_B_GPIO GPIO_NUM_12
  // Button B sits low on the right side: measured 1 to 9 mm above the bottom edge of the 25 mm
  // display, so its centre is 192 px from the top with the stick upright (USB at the bottom).
  // Its tab goes there (drawButtonHints), as long as the key (154 to 230 px from the top) and 3 px
  // more at each end, as the user chose at the stick: 151 to 233.
  #define BUTTON_B_FROM_TOP 192
  #define BUTTON_B_LENGTH 82
#else
  #define ZITRO_STICKS3 0
  #define BUTTON_A_GPIO GPIO_NUM_37
  #define BUTTON_B_GPIO GPIO_NUM_39
#endif

// The StickS3 can restart on battery above 75 % volume (M5Stack's StickS3 documentation)
inline int speakerVolume(int volume) {
  volume = constrain(volume, 0, 255);
#if ZITRO_STICKS3
  if (volume > 191) volume = 191;
#endif
  return volume;
}

// M5Unified before 0.2.29 breaks the StickS3: the microphone is never switched on, ESP32-S3
// audio samples come out of order and the clock chip is driven as the wrong part. Its build
// takes the pinned libraries from scripts/sticks3_libraries.sh (verify.sh does this).
#if ZITRO_STICKS3 && (M5UNIFIED_VERSION_MAJOR == 0 && M5UNIFIED_VERSION_MINOR == 2 && M5UNIFIED_VERSION_PATCH < 29)
  #error "The StickS3 build needs M5Unified 0.2.29 or later: build it with verify.sh"
#endif

// On the StickS3 the microphone and the speaker share one codec and its I2S pins, so only one
// of them runs at a time. The Plus2 has separate parts and keeps its speaker running.
// micStop() leaves the StickS3's speaker off: the next sound starts it (speakerOffWhenQuiet).
inline bool micStart() {
#if ZITRO_STICKS3
  M5.Speaker.end();
#endif
  return M5.Mic.begin();
}

inline void micStop() {
  M5.Mic.end();
}

// The StickS3 hummed quietly whenever it was on (reported 2026-11-14), and its speaker never rested:
// M5Unified switches the amplifier on (power chip GPIO3) in M5.Speaker.begin() and off only in
// M5.Speaker.end(), and keeps the codec's I2S clocks running between sounds. So on the StickS3 the
// speaker runs only around a sound. Call this every loop: it stops the speaker once nothing has
// sounded for SPEAKER_IDLE_OFF_MS. Each sound starts it again, as the sound sites call
// M5.Speaker.begin() and M5Unified 0.2.29 starts it by itself on playRaw() and tone() too. The wait
// keeps it on between a song's notes and Geiger clicks. The Plus2's speaker is a buzzer that is
// silent at rest, so it keeps running.
const unsigned long SPEAKER_IDLE_OFF_MS = 3000;

inline void speakerOffWhenQuiet() {
#if ZITRO_STICKS3
  static unsigned long quietSince = 0;
  if (!M5.Speaker.isRunning() || M5.Speaker.isPlaying()) {
    quietSince = millis();
    return;
  }
  if (millis() - quietSince >= SPEAKER_IDLE_OFF_MS) M5.Speaker.end();
#endif
}

// Both sticks press the same way (Matthias, 2026-12-15, button_scheme.h): a click of B goes forward at once, holding
// B opens the menu, and there's no double press. The StickS3 has only B at its side; the Plus2's small Button C
// (M5.BtnPWR) only switches the stick on and off. The router in loop() (button_router.ino) reads B once per pass and
// hands each screen's handlers the job it chose as a one-time press, as wasClicked() does for a real one:
// B's job, C's job (the old Button C), coloured notes (the old double click) or printing (the old hold of B).
inline bool routedB = false;
inline bool routedC = false;
inline bool routedColours = false;
inline bool routedPrint = false;

inline bool buttonBClicked() { return routedB; }
inline bool buttonCClicked() { return routedC; }
inline bool buttonBDoubleClicked() { return routedColours; }
inline bool buttonPrintRequested() { return routedPrint; }
