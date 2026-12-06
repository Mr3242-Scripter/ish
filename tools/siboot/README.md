# siboot compatibility for iSH

This integration lets the upstream FrizzleM/siboot package use iSH's existing
browser, clipboard, networking, and iOS app-launch facilities. It does not
replace or modify the upstream siboot package.

## Install

1. Enable iSH's APK package manager and make sure the iSH app has Local Network permission.
2. Run `siboot-install` in iSH.
3. Start it with `siboot`.

The installer adds Python 3, cryptography, curl, CA certificates, and OpenSSL
when needed. Full siboot pairing requires Python 3.11 or later and OpenSSL 3. The runtime
implements its TLS-PSK handshake directly, so it does not need Python 3.13's
standard-library PSK callbacks (those are used by upstream's test harness).
The installer checks the runtime requirements before finishing.

## iSH integration

- `internalbrowser` opens siboot's local web interface in iSH's built-in browser.
- `pbcopy` provides the clipboard integration already present in this fork.
- `ish-openurl` forwards app URL schemes to iOS through the existing browser device.
- The browser explicitly enables WebKit Picture-in-Picture playback for siboot's
  user-initiated pairing/status canvas.
- iSH sessions export `TERM_PROGRAM=iSH`. A small Python import hook adapts
  only `siboot.ashell`: it identifies the host as iSH, labels it correctly,
  and maps the upstream `openurl` command to `ish-openurl`.

The adapter remains active when siboot downloads a newer package because it is
loaded by Python before the package is imported. It also maps iSH's Linux-style
network interfaces to the route-selected local address because siboot's a-Shell
network check expects the iOS `en0` interface. Upstream updates remain enabled.

## Pairing requirements

Use the same iOS, Developer Mode, Wi-Fi, and LocalDevVPN requirements as
upstream siboot. Allow iSH's Local Network access prompt, keep the pairing
Picture-in-Picture window visible while switching to Settings, and return to
iSH when pairing finishes.

This compatibility layer does not bypass Apple's pairing checks or change
LocalDevVPN. The source-level tests can verify the adapter, but a real pairing
run still needs to be tested on an iPhone or iPad with the required iOS setup.
