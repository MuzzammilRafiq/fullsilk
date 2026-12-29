// Native macOS image loading, 24 MiB / 32 MP policy, animated GIFs, paste saving & zoom lightbox.
#import "host_shared.h"
#import <ImageIO/ImageIO.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static const uint64_t kMaxImageBytes = 24ULL * 1024ULL * 1024ULL;
static const uint64_t kMaxImageAxis  = 32768ULL;
static const uint64_t kMaxImagePixels = 32000000ULL;
static const NSInteger kMaxConcurrentDownloads = 6;

static BOOL FBIsSupportedImageUTI(NSString *uti) {
    if (!uti) return NO;
    static NSSet *allowed = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        allowed = [NSSet setWithObjects:
            @"public.png", @"public.jpeg", @"org.webmproject.webp", @"public.webp",
            @"com.compuserve.gif", @"com.microsoft.bmp", @"public.avif",
            @"public.heic", @"public.heif", @"public.tiff", nil];
    });
    return [allowed containsObject:uti];
}

static NSString *FBExtensionForUTI(NSString *uti) {
    if ([uti isEqualToString:@"public.png"]) return @"png";
    if ([uti isEqualToString:@"public.jpeg"]) return @"jpg";
    if ([uti isEqualToString:@"com.compuserve.gif"]) return @"gif";
    if ([uti isEqualToString:@"org.webmproject.webp"] || [uti isEqualToString:@"public.webp"]) return @"webp";
    if ([uti isEqualToString:@"com.microsoft.bmp"]) return @"bmp";
    if ([uti isEqualToString:@"public.avif"]) return @"avif";
    if ([uti isEqualToString:@"public.heic"]) return @"heic";
    if ([uti isEqualToString:@"public.heif"]) return @"heif";
    return @"png";
}

static NSData *FBReadRegularFileBoundedNoFollow(NSString *path, uint64_t maxBytes) {
    const char *cpath = path.fileSystemRepresentation;
    if (!cpath) return nil;
    struct stat st;
    if (lstat(cpath, &st) != 0) return nil;
    if (!S_ISREG(st.st_mode)) return nil;
    if ((uint64_t)st.st_size > maxBytes || st.st_size == 0) return nil;
    int fd = open(cpath, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return nil;
    NSMutableData *buf = [NSMutableData dataWithCapacity:(NSUInteger)st.st_size];
    uint8_t chunk[32768];
    ssize_t n = 0;
    while ((n = read(fd, chunk, sizeof(chunk))) > 0) {
        if (buf.length + (NSUInteger)n > maxBytes) {
            close(fd);
            return nil;
        }
        [buf appendBytes:chunk length:(NSUInteger)n];
    }
    close(fd);
    return (n < 0) ? nil : buf;
}

static NSImage *FBDecodeValidatedImage(NSData *data, CGFloat maxPixel) {
    if (!data || data.length == 0 || data.length > kMaxImageBytes) return nil;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return nil;
    NSString *uti = (__bridge NSString *)CGImageSourceGetType(src);
    if (!FBIsSupportedImageUTI(uti)) {
        CFRelease(src);
        return nil;
    }
    NSDictionary *props = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(src, 0, NULL);
    uint64_t w = [props[(__bridge NSString *)kCGImagePropertyPixelWidth] unsignedLongLongValue];
    uint64_t h = [props[(__bridge NSString *)kCGImagePropertyPixelHeight] unsignedLongLongValue];
    if (w == 0 || h == 0 || w > kMaxImageAxis || h > kMaxImageAxis || (w * h) > kMaxImagePixels) {
        CFRelease(src);
        return nil;
    }
    NSDictionary *opts = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(maxPixel),
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES,
    };
    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
    CFRelease(src);
    if (!cg) return nil;
    NSImage *img = [[NSImage alloc] initWithCGImage:cg size:NSMakeSize(CGImageGetWidth(cg), CGImageGetHeight(cg))];
    CGImageRelease(cg);
    return img;
}

@interface FBPicturePanel : NSPanel
@property (nonatomic, strong) NSImage *shownImage;
@end

@implementation FBPicturePanel
- (void)copy:(id)sender {
    if (!self.shownImage) return;
    CGImageRef cg = [self.shownImage CGImageForProposedRect:NULL context:nil hints:nil];
    if (!cg) return;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cg];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (png) {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        [pb clearContents];
        [pb setData:png forType:NSPasteboardTypePNG];
    }
}
@end

@interface FBDownloadItem : NSObject
@property (nonatomic, copy) NSString *urlKey;
@property (nonatomic, strong) NSMutableData *buffer;
@property (nonatomic, copy) void (^callback)(void);
@end
@implementation FBDownloadItem
@end

@implementation FBImageManager {
    NSCache *_cache;
    NSMutableSet<NSString *> *_pending;
    NSMutableSet<NSString *> *_failed;
    NSMutableDictionary<NSNumber *, FBDownloadItem *> *_tasks;
    NSURLSession *_session;
    FBPicturePanel *_lightbox;
}

+ (instancetype)shared {
    static FBImageManager *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[FBImageManager alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _cache = [[NSCache alloc] init];
        _cache.totalCostLimit = 96 * 1024 * 1024;
        _cache.countLimit = 80;
        _pending = [NSMutableSet set];
        _failed = [NSMutableSet set];
        _tasks = [NSMutableDictionary dictionary];
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForResource = 25.0;
        cfg.HTTPCookieStorage = nil;
        cfg.URLCredentialStorage = nil;
        cfg.URLCache = nil;
        cfg.HTTPShouldSetCookies = NO;
        _session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:[NSOperationQueue mainQueue]];
    }
    return self;
}

- (NSString *)resolveLocalPath:(NSString *)src docPath:(NSString *)docPath {
    if (!src.length) return nil;
    if ([src hasPrefix:@"file://"]) {
        NSURL *u = [NSURL URLWithString:src];
        if (!u || !u.isFileURL) return nil;
        if (u.host.length > 0 && ![u.host isEqualToString:@"localhost"]) return nil;
        return u.path;
    }
    if ([src containsString:@"://"]) return nil;
    if ([src hasPrefix:@"~/"]) return [src stringByExpandingTildeInPath];
    if ([src hasPrefix:@"/"]) return src;
    if (docPath.length > 0) {
        return [[docPath stringByDeletingLastPathComponent] stringByAppendingPathComponent:src];
    }
    return nil;
}

- (NSImage *)imageForSource:(NSString *)src
                   docPath:(NSString *)docPath
                autoRemote:(BOOL)autoRemote
                 onUpdated:(void (^)(void))onUpdated {
    if (!src.length) return nil;
    BOOL isRemote = ([src hasPrefix:@"https://"] || [src hasPrefix:@"http://"]);
    if (isRemote) {
        if (fb_silk_validate_image_url(src.UTF8String) == 0) return nil;
        NSImage *cached = [_cache objectForKey:src];
        if (cached) return cached;
        if (autoRemote && ![_pending containsObject:src] && ![_failed containsObject:src]) {
            [self requestRemoteLoad:src onUpdated:onUpdated];
        }
        return nil;
    }
    NSString *localPath = [self resolveLocalPath:src docPath:docPath];
    if (!localPath.length) return nil;
    struct stat st;
    if (lstat(localPath.fileSystemRepresentation, &st) != 0 || !S_ISREG(st.st_mode)) return nil;
    NSString *key = [NSString stringWithFormat:@"local:%llu:%ld:%lld:%@",
                     (unsigned long long)st.st_ino, st.st_mtimespec.tv_sec, st.st_size, localPath];
    NSImage *cached = [_cache objectForKey:key];
    if (cached) return cached;
    NSData *data = FBReadRegularFileBoundedNoFollow(localPath, kMaxImageBytes);
    if (!data) return nil;
    NSImage *img = FBDecodeValidatedImage(data, 4096.0);
    if (img) {
        [_cache setObject:img forKey:key cost:data.length];
    }
    return img;
}

- (void)requestRemoteLoad:(NSString *)urlStr onUpdated:(void (^)(void))onUpdated {
    if (!urlStr.length || fb_silk_validate_image_url(urlStr.UTF8String) == 0) return;
    if ([_pending containsObject:urlStr] || (NSInteger)_tasks.count >= kMaxConcurrentDownloads) return;
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) return;
    [_failed removeObject:urlStr];
    [_pending addObject:urlStr];
    NSURLSessionDataTask *task = [_session dataTaskWithURL:url];
    FBDownloadItem *item = [[FBDownloadItem alloc] init];
    item.urlKey = urlStr;
    item.buffer = [NSMutableData data];
    item.callback = onUpdated;
    _tasks[@(task.taskIdentifier)] = item;
    [task resume];
}

- (NSString *)placeholderLabelForSource:(NSString *)src alt:(NSString *)alt {
    NSString *title = alt.length ? alt : @"Image";
    NSURL *u = [NSURL URLWithString:src];
    NSString *host = u.host ?: @"";
    if ([_pending containsObject:src]) {
        return [NSString stringWithFormat:@"%@ · Loading…", title];
    }
    if ([_failed containsObject:src]) {
        return host.length ? [NSString stringWithFormat:@"%@ · Retry (%@)", title, host] : [NSString stringWithFormat:@"%@ · Retry", title];
    }
    return host.length ? [NSString stringWithFormat:@"%@ · Load image (%@)", title, host] : [NSString stringWithFormat:@"%@ · Load image", title];
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    NSString *nextUrl = request.URL.absoluteString ?: @"";
    if (fb_silk_validate_image_url(nextUrl.UTF8String) == 0) {
        completionHandler(nil);
        return;
    }
    completionHandler(request);
}

- (void)URLSession:(NSURLSession *)session
          dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        NSInteger code = ((NSHTTPURLResponse *)response).statusCode;
        if (code < 200 || code >= 300) {
            completionHandler(NSURLSessionResponseCancel);
            return;
        }
    }
    if (response.expectedContentLength > (int64_t)kMaxImageBytes) {
        completionHandler(NSURLSessionResponseCancel);
        return;
    }
    completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    FBDownloadItem *item = _tasks[@(dataTask.taskIdentifier)];
    if (!item) return;
    if (item.buffer.length + data.length > kMaxImageBytes) {
        [dataTask cancel];
        return;
    }
    [item.buffer appendData:data];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    FBDownloadItem *item = _tasks[@(task.taskIdentifier)];
    [_tasks removeObjectForKey:@(task.taskIdentifier)];
    if (!item) return;
    [_pending removeObject:item.urlKey];
    NSImage *img = (!error && item.buffer.length > 0) ? FBDecodeValidatedImage(item.buffer, 4096.0) : nil;
    if (img) {
        [_cache setObject:img forKey:item.urlKey cost:item.buffer.length];
    } else {
        [_failed addObject:item.urlKey];
    }
    if (item.callback) item.callback();
}

- (void)showLightboxForImage:(NSImage *)img title:(NSString *)title {
    if (!img) return;
    if (!_lightbox) {
        _lightbox = [[FBPicturePanel alloc] initWithContentRect:NSMakeRect(0, 0, 760, 560)
                                                      styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable)
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
        _lightbox.releasedWhenClosed = NO;
    }
    _lightbox.title = title.length ? title : @"Image";
    _lightbox.shownImage = img;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:_lightbox.contentView.bounds];
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    scroll.hasVerticalScroller = YES;
    scroll.hasHorizontalScroller = YES;
    scroll.allowsMagnification = YES;
    scroll.minMagnification = 0.05;
    scroll.maxMagnification = 8.0;
    NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, img.size.width, img.size.height)];
    iv.image = img;
    iv.imageScaling = NSImageScaleProportionallyUpOrDown;
    scroll.documentView = iv;
    _lightbox.contentView = scroll;
    [_lightbox center];
    [_lightbox makeKeyAndOrderFront:nil];
}

- (NSString *)savePastedImageData:(NSData *)data docPath:(NSString *)docPath {
    if (!data || data.length == 0 || data.length > kMaxImageBytes) return nil;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return nil;
    NSString *uti = (__bridge NSString *)CGImageSourceGetType(src);
    if (!FBIsSupportedImageUTI(uti)) {
        CFRelease(src);
        return nil;
    }
    NSDictionary *props = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(src, 0, NULL);
    uint64_t w = [props[(__bridge NSString *)kCGImagePropertyPixelWidth] unsignedLongLongValue];
    uint64_t h = [props[(__bridge NSString *)kCGImagePropertyPixelHeight] unsignedLongLongValue];
    if (w == 0 || h == 0 || w > kMaxImageAxis || h > kMaxImageAxis || (w * h) > kMaxImagePixels) {
        CFRelease(src);
        return nil;
    }

    NSData *payload = data;
    NSString *ext = FBExtensionForUTI(uti);
    // Convert TIFF screenshots to PNG
    if ([uti isEqualToString:@"public.tiff"]) {
        NSImage *decoded = FBDecodeValidatedImage(data, 4096.0);
        CGImageRef cg = [decoded CGImageForProposedRect:NULL context:nil hints:nil];
        if (!cg) { CFRelease(src); return nil; }
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cg];
        payload = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        ext = @"png";
    }
    CFRelease(src);
    if (!payload.length) return nil;

    NSString *dir = nil;
    BOOL savedRelative = NO;
    if (docPath.length > 0) {
        dir = [docPath stringByDeletingLastPathComponent];
        savedRelative = YES;
    } else {
        dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Pictures/FullBleed"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    NSString *nonce = [[NSUUID UUID].UUIDString substringToIndex:8].lowercaseString;
    NSString *fileName = [NSString stringWithFormat:@"pasted-%@.%@", nonce, ext];
    NSString *fullPath = [dir stringByAppendingPathComponent:fileName];
    int fd = open(fullPath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) return nil;
    ssize_t written = write(fd, payload.bytes, payload.length);
    close(fd);
    if (written != (ssize_t)payload.length) {
        unlink(fullPath.fileSystemRepresentation);
        return nil;
    }
    if (savedRelative) {
        return [NSString stringWithFormat:@"![Pasted image](%@)", fileName];
    }
    NSURL *fileUrl = [NSURL fileURLWithPath:fullPath];
    return [NSString stringWithFormat:@"![Pasted image](%@)", fileUrl.absoluteString];
}

@end
