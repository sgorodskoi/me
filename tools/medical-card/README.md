# Medical Card requirements tools

These scripts sign `apps/medical-card/requirements.json`. The Medical Card app downloads this file
from `https://gorodskoi.me/apps/medical-card/requirements.json` and checks the signature.

Run both scripts with `swift` from the repository root. On a machine where `xcode-select` points at
the Command Line Tools, set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` first.

Both scripts read the Keychain service name from `MEDICAL_CARD_KEYCHAIN_SERVICE`
(default `medical-card-requirements`). Set it to a throwaway name when you test the scripts.

## make-keys.swift

```sh
swift tools/medical-card/make-keys.swift
```

Run it once. It creates two Ed25519 key pairs and stores each private key (base64, raw) in the login
Keychain as a generic password with accounts `primary` and `backup`. It prints only the two public
keys (base64, raw). It refuses to run when either Keychain item exists. Copy the public keys into
`UpdateGateConfig.publicKeys` in the app. Back up the Keychain items; a lost key cannot be recovered.

## sign.swift

```sh
swift tools/medical-card/sign.swift --min-major 2 --seq 2
swift tools/medical-card/sign.swift --min-major 2 --seq 3 --key backup
```

| Argument | Meaning |
| --- | --- |
| `--min-major N` | The lowest app major version that may run. |
| `--seq N` | A number above the `seq` in the current file. The script refuses anything else. |
| `--key primary\|backup` | The signing key. Default `primary`. |
| `--output PATH` | Write to another path. Default `apps/medical-card/requirements.json`. |
| `--confirm` | Allow a `--min-major` more than 1 above the current one. |

The script prints the `minMajor` and `seq` of the current file. It refuses a `--min-major` more
than 1 above the current one unless you add `--confirm`. Without a current file, the current value
is 1. The app never lowers `minMajor`, so a wrong value locks old versions out for good.

The script reads the private key with `security find-generic-password -w`, signs the exact payload
bytes and writes `{"payload": <base64>, "signature": <base64>}`. The payload is
`{"format":1,"app":"medical-card","minMajor":N,"seq":N,"issuedAt":"<ISO 8601 UTC>"}`.

## Each release

With each app release, set `UpdateGateConfig.minimumAcceptedSeq` in the app to the `seq` of the
current file. A fresh install then rejects any older file that someone replays.

## 90 day re-sign rule

Sign a new file (a higher `seq`) at least every 90 days, even when nothing changes. An older file
still raises `minMajor`, but the app no longer counts it as fresh proof of a recent check.
Commit and publish the new file after each run.
