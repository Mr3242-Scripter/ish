#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include "misc.h"
#import "SceneDelegate.h"
#include "fs/dev.h"
#include "kernel/errno.h"
#include "kernel/calls.h"
#include "kernel/fs.h"
#include "fs/fd.h"

static int browser_open(int major, int minor, struct fd *fd) {
    fd->data = (void *) CFBridgingRetain([NSMutableData data]);
    return 0;
}

static ssize_t browser_write(struct fd *fd, const void *buf, size_t size) {
    NSMutableData *data = (__bridge NSMutableData *) fd->data;
    if (data == nil)
        return _EIO;
    if (data.length > 8192 || size > 8192 - data.length)
        return _ENOSPC;
    [data appendBytes:buf length:size];
    return (ssize_t) size;
}

static int browser_load_wasm(NSString *path, NSString **htmlOut) {
    if (path.length == 0)
        return _EINVAL;

    struct fd *wasm = generic_open(path.UTF8String, O_RDONLY_, 0);
    if (IS_ERR(wasm))
        return (int) PTR_ERR(wasm);

    if (wasm->ops == NULL || wasm->ops->read == NULL) {
        fd_close(wasm);
        return _EINVAL;
    }

    NSMutableData *moduleData = [NSMutableData data];
    unsigned char buffer[16384];
    const size_t maxModuleSize = 32 * 1024 * 1024;
    int err = 0;
    while (true) {
        ssize_t count = wasm->ops->read(wasm, buffer, sizeof(buffer));
        if (count < 0) {
            err = (int) count;
            break;
        }
        if (count == 0)
            break;
        if ((size_t) count > maxModuleSize - moduleData.length) {
            err = _EFBIG;
            break;
        }
        [moduleData appendBytes:buffer length:(NSUInteger) count];
    }
    fd_close(wasm);
    if (err < 0)
        return err;
    if (moduleData.length == 0)
        return _EINVAL;

    NSString *encodedModule = [moduleData base64EncodedStringWithOptions:0];
    *htmlOut = [NSString stringWithFormat:
        @"<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
         @"<title>iSH WebAssembly</title><style>"
         @"body{font:15px -apple-system;padding:18px;background:#111827;color:#f9fafb}"
         @"button,input{font:inherit;padding:8px;margin:4px;border-radius:6px}"
         @"button{background:#2563eb;color:white;border:0}pre{white-space:pre-wrap;overflow-wrap:anywhere;background:#1f2937;padding:12px;border-radius:8px}"
         @".muted{color:#9ca3af}.export{border-top:1px solid #374151;padding:10px 0}"
         @"</style></head><body><h2>WebAssembly module</h2>"
         @"<p class='muted'>Loaded from the iSH filesystem. Select an exported function to execute it.</p>"
         @"<pre id='status'>Loading module…</pre><div id='exports'></div>"
         @"<script>(async()=>{const status=document.getElementById('status');const root=document.getElementById('exports');"
         @"try{const bytes=Uint8Array.from(atob('%@'),c=>c.charCodeAt(0));"
         @"const module=await WebAssembly.compile(bytes);const imports=WebAssembly.Module.imports(module);"
         @"const namespaces=[...new Set(imports.map(x=>x.module))];let instance;let wasiStarted=false;"
         @"if(imports.length===0){instance=await WebAssembly.instantiate(module,{});status.textContent='Module loaded successfully.';}"
         @"else if(namespaces.every(x=>x==='wasi_snapshot_preview1'||x==='wasi_unstable')){"
         @"status.textContent='Loading WASI runtime…';const shim=await import('https://cdn.jsdelivr.net/npm/@bjorn3/browser_wasi_shim@0.4.2/dist/index.js');"
         @"const output=document.createElement('div');document.body.appendChild(output);"
         @"const stdoutView=document.createElement('pre');stdoutView.textContent='stdout:\\n';output.appendChild(stdoutView);"
         @"const stderrView=document.createElement('pre');stderrView.textContent='stderr:\\n';output.appendChild(stderrView);"
         @"const stdoutDecoder=new TextDecoder('utf-8');const stderrDecoder=new TextDecoder('utf-8');"
         @"const stdout=new shim.ConsoleStdout(buffer=>stdoutView.textContent+=stdoutDecoder.decode(buffer,{stream:true}));"
         @"const stderr=new shim.ConsoleStdout(buffer=>stderrView.textContent+=stderrDecoder.decode(buffer,{stream:true}));"
         @"const wasi=new shim.WASI(['module.wasm'],[],[new shim.OpenFile(new shim.File(new Uint8Array())),stdout,stderr,"
         @"new shim.PreopenDirectory('.', [['module.wasm',new shim.File(bytes)]])]);"
         @"const wasiImports={};for(const namespace of namespaces)wasiImports[namespace]=wasi.wasiImport;"
         @"instance=await WebAssembly.instantiate(module,wasiImports);"
         @"if(typeof instance.exports._start==='function'){const exitCode=wasi.start(instance);stdoutView.textContent+=stdoutDecoder.decode();stderrView.textContent+=stderrDecoder.decode();wasiStarted=true;status.textContent='WASI module exited with code '+exitCode;}"
         @"else{wasi.initialize(instance);wasiStarted=true;status.textContent='WASI reactor initialized.';}"
         @"}else{status.textContent='Unsupported imports: '+imports.map(x=>x.module+'.'+x.name+' ('+x.kind+')').join(', ');return;}"
         @"for(const [name,value] of Object.entries(instance.exports)){const row=document.createElement('div');row.className='export';"
         @"const label=document.createElement('strong');label.textContent=name+' ('+(typeof value)+')';row.appendChild(label);"
         @"if(typeof value==='function'){if((name==='_start'||name==='_initialize')&&wasiStarted)continue;const args=document.createElement('div');"
         @"for(let i=0;i<value.length;i++){const input=document.createElement('input');input.type='number';input.step='any';input.placeholder='Argument '+(i+1);args.appendChild(input);}"
         @"row.appendChild(args);const run=document.createElement('button');run.textContent=name==='_start'?'Run module':'Call '+name;"
         @"run.onclick=()=>{try{const result=value(...Array.from(args.querySelectorAll('input')).map(x=>Number(x.value||0)));"
         @"status.textContent=name+' returned: '+String(result);}catch(error){status.textContent=name+' failed: '+error;}};row.appendChild(run);"
         @"}else{const output=document.createElement('pre');try{output.textContent=String(value.value!==undefined?value.value:value);}catch(e){output.textContent=String(value);}row.appendChild(output);}"
         @"root.appendChild(row);}}catch(error){status.textContent='WebAssembly error: '+error;}})();</script></body></html>", encodedModule];
    return 0;
}

static int browser_close(struct fd *fd) {
    NSMutableData *data = CFBridgingRelease(fd->data);
    if (data == nil)
        return 0;

    NSString *value = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *address = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([address hasPrefix:@"openurl:"]) {
        NSString *target = [address substringFromIndex:8];
        NSURLComponents *externalComponents = [NSURLComponents componentsWithString:target];
        if (externalComponents.scheme.length == 0 || externalComponents.URL == nil)
            return _EINVAL;

        NSURL *externalURL = externalComponents.URL;
        dispatch_semaphore_t completed = dispatch_semaphore_create(0);
        __block BOOL opened = NO;
        dispatch_async(dispatch_get_main_queue(), ^{
            [[UIApplication sharedApplication] openURL:externalURL options:@{} completionHandler:^(BOOL success) {
                opened = success;
                if (!success)
                    NSLog(@"iSH could not open external URL: %@", externalURL);
                dispatch_semaphore_signal(completed);
            }];
        });

        // Do not report a successful handoff to the shell until iOS has
        // completed the request. The kernel command runs off the main thread.
        long waitResult = dispatch_semaphore_wait(
            completed,
            dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)
        );
        if (waitResult != 0) {
            NSLog(@"iSH timed out opening external URL: %@", externalURL);
            return _EIO;
        }
        return opened ? 0 : _EIO;
    }

    if ([address hasPrefix:@"wasm:"]) {
        NSString *path = [address substringFromIndex:5];
        NSString *html = nil;
        int err = browser_load_wasm(path, &html);
        if (err < 0)
            return err;
        TerminalViewController *target = currentTerminalViewController;
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:@"ISHOpenBrowserURLNotification"
                                                                object:target
                                                              userInfo:@{@"html": html}];
        });
        return 0;
    }

    NSURLComponents *components = [NSURLComponents componentsWithString:address];
    NSString *scheme = components.scheme.lowercaseString;
    if ((![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) ||
        components.host.length == 0 || components.URL == nil)
        return _EINVAL;

    TerminalViewController *target = currentTerminalViewController;
    NSURL *url = components.URL;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"ISHOpenBrowserURLNotification"
                                                            object:target
                                                          userInfo:@{@"url": url}];
    });
    return 0;
}

struct dev_ops browser_dev = {
    .open = browser_open,
    .fd.write = browser_write,
    .fd.close = browser_close,
};
