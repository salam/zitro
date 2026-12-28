// Was a failed encrypted connection an untrusted server, or just no connection? No Arduino here: host tests in
// tests/tls. The codes are mbedTLS's (mbedtls/x509.h, mbedtls/ssl.h).
#pragma once
#include <cstdint>
#include <cstring>
#include <initializer_list>

// The error text of a request that stopped because the server isn't the real one. For comparing, not for the screen
#define TLS_UNTRUSTED_ERROR "TLS untrusted"

enum TlsResult : uint8_t { TLS_OK, TLS_UNREACHABLE, TLS_UNTRUSTED };

inline TlsResult tlsClassify(bool connected, int mbedError) {
  if (connected) return TLS_OK;
  switch (mbedError) {
    case -0x2700:  // Certificate verification failed: another name, or not from the given root
    case -0x3000:  // Fatal error in the check: no root in the core's list signed it
    case -0x7A00:  // Unusable certificate
      return TLS_UNTRUSTED;
    default:  // Low memory, timeout, connection closed, ...
      return TLS_UNREACHABLE;
  }
}

// transcribeAudio() returns what was said, or one of transcribeSamples()'s error texts in its place
enum TranscriptKind : uint8_t { TRANSCRIPT_QUESTION, TRANSCRIPT_NOT_HEARD, TRANSCRIPT_NO_CONNECTION, TRANSCRIPT_UNTRUSTED };

inline TranscriptKind transcriptKind(const char* text) {
  if (!text || strlen(text) < 2) return TRANSCRIPT_NOT_HEARD;
  if (!strcmp(text, TLS_UNTRUSTED_ERROR)) return TRANSCRIPT_UNTRUSTED;
  for (const char* error : {"Connection failed", "Timeout", "No WiFi"})
    if (!strcmp(text, error)) return TRANSCRIPT_NO_CONNECTION;
  for (const char* error : {"No transcription", "No speech key", "Parse error"})
    if (!strcmp(text, error)) return TRANSCRIPT_NOT_HEARD;
  return TRANSCRIPT_QUESTION;
}
