# WiFi and AI key on the installer page

Approved 2026-12-26: enter WiFi name, WiFi password and the AI key on zitro.spot/install.html, for every AI service,
with a link to where each key comes from. Replaces the rule of 2026-12-23 that only a buyer's link may carry a key.

**Why:** the stick is ready right after the install, without the detour over the WiFi "zitro" and zitro.local.

**Approaches**
- Fields on the page, sent with the firmware's `provision` command (chosen: no firmware change, same as the Mac app)
- Writing the settings into flash with the firmware: would replace the settings that are already stored
- A separate page only for settings: a second click and a second USB dialog for everyone

**Design**
- Optional fields above "Install Zitro". An empty field changes nothing on the stick; the service is sent only with a key
- Services, fields and key pages as in the Mac app, including the OpenAI voice key for the other services
- Checked before the USB dialog opens, with the firmware's rules, counted in bytes; errors stand below the field
- Values stay in the page's memory: never in the address, storage, log or a request. Emptied once the stick has them
- PLUS2: the port opens again at 115200 baud after the install, then the same hand-over
- A hand-over that fails never turns the install into a failed one: "Send my settings" repeats it
- The buyer's link stays; a typed key wins over it

**Not included:** checking the key or the WiFi password online, the relay, Azure, choosing a model (zitro.local has it).
