# Paying with the egg (test version)

The real egg is often used without a phone nearby, so the card is stored once and a purchase is confirmed on the egg with the PIN. This is a **test version**: Stripe's test mode, invented offers, no real money, no valid tickets.

| Part | Where |
|---|---|
| Server | `webpage2/api/pay.php`, `pay_lib.php` |
| Blocking, short link, page after the card | `webpage2/egg-lock.php` |
| App | `zitro-hw/ei/app/Sources/Pay.swift`, `AppsPay.swift` |
| Tests | `tests/pay-server`, `zitro-hw/ei/app/Tests/PayTests.swift` |

## How it works

1. **Store a card (once, with a phone).** The egg makes a P-256 key pair and sends the public key. The server opens a page of Stripe; the egg shows a short link to it as a QR code. The card number goes to Stripe only. When Stripe has the card, the new key counts and the egg shows a lock code.
2. **Buy.** The server sets seller, title and price and gives the order a number that is good for 5 minutes. The egg shows them while the PIN is typed. After the right PIN it signs this text (UTF-8, lines separated by `\n`, ECDSA with SHA-256, DER):
   `zitro-pay-1`, order number, seller, title, amount in Rappen, currency, end (Unix time)
3. **Charge.** The server builds the same text from its own data, checks the signature and the limits (CHF 50 per purchase, CHF 100 per day in Switzerland) and charges the card through Stripe.

The voice can choose an offer, but never pays.

## What protects what

- **The egg's ordinary key** (`X-Zitro-Egg`) cannot pay and cannot put in another card: both need a signature of the payment key. A new card is signed by the key that counts (`zitro-setup-1`, new public key).
- **Forgotten PIN:** resetting the PIN deletes the payment key. The old card has to be blocked with the lock code before a new one can be stored.
- **Lost egg:** the lock code on `egg-lock.php` blocks paying from any browser. Stripe forgets the card; if Stripe does not answer, the server tries again with the next question.
- **No double charge:** the order number is Stripe's idempotency key. If the answer is missing, the egg says "unclear", the amount keeps counting towards the limit, and asking again never charges twice. After 10 minutes, or once blocked, the server only looks the payment up.
- **Child protection** ("Geld und Codes sperren") also blocks paying.
- **No real money:** the server only accepts a key that starts with `sk_test_` or `rk_test_`, and refuses answers that are not test mode.

In the app the Secure Enclave of the iPhone stands in for the security chip of the egg (ATECC608C). The PIN has four digits and is checked by the egg; wrong tries cost more and more time.

## Setting it up

`secrets.php` needs `EGG_KEYS` (see `EGG_LOCATION.md`) and `EGG_PAY_STRIPE_KEY`, a **test** key. It is not the shop's `STRIPE_SECRET_KEY`. Without it everything answers `not_set_up`. The database is `egg-pay-test.db` beside `secrets.php` (`EGG_PAY_DB` to change it).

Test cards: [docs.stripe.com/testing](https://docs.stripe.com/testing), for example 4242 4242 4242 4242 with any future date.

## Not there yet

- Real tickets: this needs a seller whose tickets our server can order.
- Approval by the bank: if the bank asks for it, nothing is charged and the egg says so.
- TWINT: charging without the phone is only a preview at Stripe.
- Changing the limits, refunds, and a way back for somebody who lost both the PIN and the lock code.
