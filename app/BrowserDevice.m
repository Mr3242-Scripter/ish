#import <Foundation/Foundation.h>
#import "SceneDelegate.h"
#include "fs/dev.h"
#include "kernel/errno.h"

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

static int browser_close(struct fd *fd) {
    NSMutableData *data = CFBridgingRelease(fd->data);
    if (data == nil)
        return 0;

    NSString *value = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *address = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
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
