# WebAssembly in iSH

iSH can open local WebAssembly modules in its built-in WebKit browser:

```sh
wasm ./module.wasm
```

The runner reads the module from the iSH filesystem and opens a browser view.

## Supported modules

- Modules with no imports can be instantiated directly by WebKit. Their exported functions are shown in the runner and can be called from its interface.
- Modules importing `wasi_snapshot_preview1` or `wasi_unstable` use the browser WASI shim `@bjorn3/browser_wasi_shim` version `0.4.2`. WASI command modules and reactor modules are initialized in the browser view, with stdout and stderr displayed.
- Ordinary web applications can use WebAssembly through the existing `internalbrowser https://example.com` command and WebKit.

## Current limitations

This is an initial browser runner, not a complete native WASI environment. The WASI shim implements only a subset of WASI Preview 1. Modules with custom non-WASI imports are not supported. The WASI shim is loaded from jsDelivr, so first-time WASI execution requires an internet connection. The module is exposed to the WASI program in a small virtual directory containing that module; it does not grant access to the rest of the iSH filesystem. Local modules are limited to 32 MiB.

A module that requires unsupported WASI calls, custom imports, additional files, networking, or a full command-line environment may not run correctly.
