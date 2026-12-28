// Host tests for the server certificate check (tls_core.h). Run: tests/tls/run.sh
#include <cstdio>
#include "../../sketch/sketch_jan12a/tls_core.h"

static int failures = 0, checks = 0;
#define CHECK(c) do { checks++; if (!(c)) { failures++; fprintf(stderr, "  FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

int main() {
  CHECK(tlsClassify(true, 0) == TLS_OK);
  // The server isn't who it says it is
  CHECK(tlsClassify(false, -0x2700) == TLS_UNTRUSTED);    // X509 verify failed
  CHECK(tlsClassify(false, -0x3000) == TLS_UNTRUSTED);    // X509 fatal: the bundle found no root
  CHECK(tlsClassify(false, -0x7A00) == TLS_UNTRUSTED);    // Bad certificate
  // Everything else is a connection that failed, never "not secure"
  CHECK(tlsClassify(false, -0x2880) == TLS_UNREACHABLE);  // X509 out of memory
  CHECK(tlsClassify(false, -0x7F00) == TLS_UNREACHABLE);  // SSL out of memory
  CHECK(tlsClassify(false, -0x6800) == TLS_UNREACHABLE);  // Timeout
  CHECK(tlsClassify(false, -0x7280) == TLS_UNREACHABLE);  // Connection closed
  CHECK(tlsClassify(false, -1) == TLS_UNREACHABLE);
  CHECK(tlsClassify(false, 0) == TLS_UNREACHABLE);

  printf("%d checks, %d failures\n", checks, failures);
  return failures ? 1 : 0;
}
