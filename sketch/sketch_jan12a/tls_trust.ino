// Encrypted connections only to the real server (tls_trust.h)

// The root certificates that come with the ESP32 core (150 public authorities). The core has no call that hands them
// out, so they're taken from the linker.
extern const uint8_t tlsBundleStart[] asm("_binary_x509_crt_bundle_start");
extern const uint8_t tlsBundleEnd[] asm("_binary_x509_crt_bundle_end");

// For "tlsfail 1": a root nobody has the key of, so no server can come from it
static const char TLS_NOBODY_CA[] = R"PEM(
-----BEGIN CERTIFICATE-----
MIIBiDCCAS6gAwIBAgIUGFn9HT2MkVYTBs/JERkrfC+mQk0wCgYIKoZIzj0EAwIw
KTEnMCUGA1UEAwweWml0cm8gdGVzdCByb290LCB0cnVzdHMgbm9ib2R5MCAXDTI2
MTIyODExMDI0NloYDzIxMjYxMjA0MTEwMjQ2WjApMScwJQYDVQQDDB5aaXRybyB0
ZXN0IHJvb3QsIHRydXN0cyBub2JvZHkwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNC
AAQ6ZmfqB7TQzhLhM8BufoQm5ftZopcgfl7QxI/bi2x4e/hv4R0DSwnUii5E/GY5
FrZ7oc1hIAWZtdJNEbPoQbcmozIwMDAdBgNVHQ4EFgQUpx9qtghRv7VmdE723Ssj
XHE5WA0wDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjOPQQDAgNIADBFAiEA7PFTZ1az
mzAFs/R/5qnR+s0t3iPNZwHEwST935etScoCIC0bMykFigyCbOOU3uYrpR0E2KHx
4YlqD53/6MnNwfS8
-----END CERTIFICATE-----
)PEM";

bool tlsForceUntrusted = false;
int tlsDropNext = 0;

static void trustPublicServers(WiFiClientSecure& client) {
  if (tlsForceUntrusted) {
    client.setCACert(TLS_NOBODY_CA);
  } else {
    client.setCACertBundle(tlsBundleStart, tlsBundleEnd - tlsBundleStart);
  }
}

static bool dropThisOne() {
  if (tlsDropNext <= 0) return false;
  tlsDropNext--;
  return true;
}

bool httpBeginTrusted(HTTPClient& http, WiFiClientSecure& client, const String& url) {
  trustPublicServers(client);
  return http.begin(client, dropThisOne() ? String("https://127.0.0.1:9/") : url);
}

bool connectTrusted(WiFiClientSecure& client, const String& host) {
  trustPublicServers(client);
  return dropThisOne() ? client.connect("127.0.0.1", 9) : client.connect(host.c_str(), 443);
}

bool serverUntrusted(WiFiClientSecure& client) {
  char text[100];
  const int code = client.lastError(text, sizeof(text));
  if (tlsClassify(false, code) != TLS_UNTRUSTED) return false;
  Serial.printf("TLS: server not trusted (-0x%04X), nothing sent\n", (unsigned)-code);
  return true;
}

const char* serverUntrustedText() {
  return uiText("Verbindung\nnicht sicher.\nAnderes WLAN\nprobieren.", "Connection\nnot secure.\nTry another\nWiFi.");
}

void showServerUntrusted() {
  drawScreen(serverUntrustedText());
  delay(3000);
}

void tlsProbe(const String& host) {
  static const char* const names[] = {"ok", "unreachable", "untrusted"};
  WiFiClientSecure client;
  const unsigned long start = millis();
  const bool connected = connectTrusted(client, host);
  const unsigned long took = millis() - start;
  char text[100];
  const int code = connected ? 0 : client.lastError(text, sizeof(text));
  const TlsResult result = tlsClassify(connected, code);
  client.stop();
  Serial.printf("tls %s result=%s error=-0x%04X ms=%lu heap=%u minheap=%u stack=%u\n", host.c_str(), names[result],
                (unsigned)-code, took, (unsigned)ESP.getFreeHeap(), (unsigned)ESP.getMinFreeHeap(),
                (unsigned)uxTaskGetStackHighWaterMark(nullptr));
}
