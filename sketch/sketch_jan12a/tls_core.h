// Was a failed encrypted connection an untrusted server, or just no connection? No Arduino here: host tests in
// tests/tls. The codes are mbedTLS's (mbedtls/x509.h, mbedtls/ssl.h).
#pragma once
#include <cstdint>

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
