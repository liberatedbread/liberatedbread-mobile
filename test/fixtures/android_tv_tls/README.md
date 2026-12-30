# Android TV TLS test fixtures

Throwaway self-signed certificates for the Android TV remote tests: the Rust
vectors in `rust/src/protocol/android_tv.rs`, which hash both certificates'
keys into the pairing secret, and `android_tv_control_service_test.dart`, which
pairs and drives a fake television over real TLS on loopback.

| pair | plays |
|---|---|
| `client.*` | this app, in place of the identity it makes for itself |
| `server.*` | the television |

The private keys are committed **on purpose**: they secure nothing and identify
no device. Do not reuse them for anything else. A new pair needs new vectors.

```sh
openssl req -x509 -newkey rsa:2048 -keyout server.key -out server.crt \
  -days 36500 -nodes -subj "/CN=fake-tv"
```

(same for `client`, as `/CN=atvremote`).
