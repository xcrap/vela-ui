#ifdef VELA_PACKAGE_UI
#import "Host.h"
#import <pthread.h>

// Vela runs on one stack, AppKit on the main thread. Only one side runs
// at a time. The caller retains all borrowed buffers until its reply.
static dispatch_semaphore_t incoming, ready;
static void (^request)(void);
static vx_count event;
static BOOL pumping;

static void callMain(void (^action)(void)) {
    request = action;
    dispatch_semaphore_signal(incoming);
    dispatch_semaphore_wait(ready, DISPATCH_TIME_FOREVER);
}

// A nil request is uiWait. Yield to AppKit until the next event.
static void draw(void) {
    for (;;) {
        dispatch_semaphore_wait(incoming, DISPATCH_TIME_FOREVER);
        if (!request) return;
        @autoreleasepool {
            request();
            request = nil;
        }
        dispatch_semaphore_signal(ready);
    }
}

BOOL VUIReflow(VUIHost *target) {
    if (!pumping || target.rendering || target.closed) return NO;
    pumping = NO;
    host = target;
    target.current = @[@(VUIResize), @"", @""];
    event = (vx_count){VUIResize, NULL};
    dispatch_semaphore_signal(ready);
    draw();
    target.current = nil;
    pumping = YES;
    return YES;
}

extern _Noreturn void VUIRuntimeMain(int, char **, char **);
struct Args { int argc; char **argv, **envp; };
static void *run(void *context) {
    struct Args *args = context;
    VUIRuntimeMain(args->argc, args->argv, args->envp);
}

extern vx_count vx_ext_uiWait(void);
int main(int argc, char **argv, char **envp) {
    struct Args args = {argc, argv, envp};
    incoming = dispatch_semaphore_create(0);
    ready = dispatch_semaphore_create(0);
    pthread_t thread;
    pthread_attr_t attr;
    if (pthread_attr_init(&attr)) return 1;
    int status = pthread_attr_setstacksize(&attr, 32 * 1024 * 1024);
    if (!status) status = pthread_create(&thread, &attr, run, &args);
    pthread_attr_destroy(&attr);
    if (status) return 1;
    for (;;) {
        draw();
        pumping = YES;
        event = vx_ext_uiWait();
        pumping = NO;
        dispatch_semaphore_signal(ready);
    }
}

// AppKit replies outlive autorelease pools. Copy them into Vela's arena
// on the Vela thread only, with the original managed stack still rooted.
extern const char *VUIManagedText(const char *, uint64_t);
static const char *take(const char *text) {
    const char *copy = VUIManagedText(text ?: "", text ? strlen(text) : 0);
    free((void *)text);
    return copy;
}
vx_result vx_ok(const char *bytes, size_t length) {
    if (length && (!bytes || memchr(bytes, 0, length) ||
        ![[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding]))
        return vx_error("expected NUL-free UTF-8 text");
    char *value = length ? strndup(bytes, length) : NULL;
    if (length && !value) abort();
    return (vx_result){value, NULL};
}
vx_result vx_error(const char *message) {
    char *error = strdup(message);
    if (!error) abort();
    return (vx_result){NULL, error};
}
static vx_result managed(vx_result reply) {
    if (reply.error) return (vx_result){NULL, take(reply.error)};
    return (vx_result){take(reply.value), NULL};
}
vx_count VUIBridge_uiWait(void) {
    callMain(nil);
    return (vx_count){event.value, event.error ? take(event.error) : NULL};
}

#define CALL(name, params, args) \
    extern void vx_ext_##name params; \
    void VUIBridge_##name params { callMain(^{ vx_ext_##name args; }); }
#define RETURN(type, convert, name, params, args) \
    extern type vx_ext_##name params; \
    type VUIBridge_##name params { \
        __block type reply; \
        callMain(^{ reply = vx_ext_##name args; }); \
        return convert(reply); \
    }
#define RESULT(name, params, args) RETURN(vx_result, managed, name, params, args)
#define NUMBER(name, params, args) RETURN(uint64_t, , name, params, args)

RESULT(uiCreate, (const char *name, const char *title, uint64_t w, uint64_t h, uint64_t mode), (name, title, w, h, mode))
RESULT(uiOpen, (const char *title, uint64_t w, uint64_t h), (title, w, h))
NUMBER(uiWidth, (void), ())
NUMBER(uiHeight, (void), ())
CALL(uiTheme, (uint64_t theme), (theme))
CALL(uiFocus, (const char *key), (key))
CALL(uiAfter, (const char *key, uint64_t milliseconds), (key, milliseconds))
CALL(uiFullscreen, (void), ())
CALL(uiQuit, (void), ())
CALL(uiBegin, (uint64_t reuse), (reuse))
RESULT(uiMount, (const char *kind, const char *key, const char *parent, const char *label,
                         const char *value, uint64_t x, uint64_t y, uint64_t w, uint64_t h,
                         uint64_t content, const char *tint, const char *fill, const char *shortcut,
                         const char *tip, const char *disabled, const char *options), (kind, key, parent, label, value, x, y, w, h, content, tint, fill, shortcut, tip, disabled, options))
CALL(uiPresent, (void), ())
RESULT(uiKey, (void), ())
RESULT(uiValue, (void), ())
NUMBER(uiClock, (void), ())
NUMBER(uiReduced, (void), ())
RESULT(uiUpload, (const char *key, uint64_t w, uint64_t h, const uint8_t *bytes, uint64_t count), (key, w, h, bytes, count))
RESULT(uiService, (const char *op, const char *key, const char *value), (op, key, value))
NUMBER(uiLabelWidth, (const char *role, const char *value, const char *options, uint64_t size), (role, value, options, size))
#endif
