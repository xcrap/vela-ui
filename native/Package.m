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
CALL(uiLayoutStart, (void), ())
uint64_t VUIBridge_uiNanoseconds(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
uint64_t VUIBridge_uiThreadNanoseconds(void) { return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); }
extern void vx_ext_uiBegin(uint64_t);
static size_t used;
void VUIBridge_uiBegin(uint64_t reuse) {
    used = 0;
    callMain(^{ vx_ext_uiBegin(reuse); });
}
RESULT(uiMount, (const char *kind, const char *key, const char *parent, const char *label,
                         const char *value, uint64_t x, uint64_t y, uint64_t w, uint64_t h,
                         uint64_t content, const char *tint, const char *fill, const char *shortcut,
                         const char *tip, const char *disabled, const char *options), (kind, key, parent, label, value, x, y, w, h, content, tint, fill, shortcut, tip, disabled, options))
CALL(uiPresent, (void), ())

// A frame has one producer. Retain bytes, never borrowed Vela pointers,
// across calls that may collect the managed arena. An aligned record plus
// eleven terminated strings is replayed synchronously on the main thread.
typedef struct {
    uint64_t x, y, w, h, content;
    size_t offsets[11], next;
} Mount;
static char *batch;
static size_t capacity;
vx_result VUIBridge_uiStage(const char *kind, const char *key, const char *parent,
        const char *label, const char *value, uint64_t x, uint64_t y, uint64_t w,
        uint64_t h, uint64_t content, const char *tint, const char *fill,
        const char *shortcut, const char *tip, const char *disabled, const char *options) {
    const char *strings[] = {kind,key,parent,label,value,tint,fill,shortcut,tip,disabled,options};
    Mount record = {.x=x,.y=y,.w=w,.h=h,.content=content};
    size_t end = used + sizeof record;
    size_t lengths[11];
    for (size_t i=0; i<11; i++) {
        lengths[i] = strlen(strings[i])+1;
        record.offsets[i] = end;
        if (__builtin_add_overflow(end,lengths[i],&end) || end > SIZE_MAX/2-8)
            return managed(vx_error("UI frame too large"));
    }
    record.next = (end+7) & ~(size_t)7;
    if (record.next > capacity) {
        char *larger = realloc(batch, record.next * 2);
        if (!larger) return managed(vx_error("cannot allocate UI frame"));
        batch = larger;
        capacity = record.next * 2;
    }
    memcpy(batch+used,&record,sizeof record);
    for (size_t i=0; i<11; i++) memcpy(batch+record.offsets[i],strings[i],lengths[i]);
    used = record.next;
    return managed(vx_ok("",0));
}

vx_result VUIBridge_uiCommit(void) {
    __block vx_result result = {0};
    callMain(^{
        for (size_t i=0; i<used;) {
            const Mount *m = (const Mount *)(batch+i);
            const size_t *s = m->offsets;
            result = vx_ext_uiMount(batch+s[0], batch+s[1], batch+s[2], batch+s[3], batch+s[4],
                m->x, m->y, m->w, m->h, m->content, batch+s[5], batch+s[6], batch+s[7],
                batch+s[8], batch+s[9], batch+s[10]);
            if (result.error) { host.rendering = NO; return; }
            free((void *)result.value);
            result.value = NULL;
            i = m->next;
        }
        vx_ext_uiPresent();
    });
    used = 0;
    if (capacity > 8 * 1024 * 1024) { free(batch); batch = NULL; capacity = 0; }
    return managed(result);
}
RESULT(uiKey, (void), ())
RESULT(uiValue, (void), ())
NUMBER(uiClock, (void), ())
NUMBER(uiReduced, (void), ())
RESULT(uiUpload, (const char *key, uint64_t w, uint64_t h, const uint8_t *bytes, uint64_t count), (key, w, h, bytes, count))
extern vx_result vx_ext_uiService(const char *, const char *, const char *);
vx_result VUIBridge_uiService(const char *op, const char *key, const char *value) {
    // Pure Core Text calls own all input and touch no host or mounted views.
    // Keep them on the caller, including the thread-local paragraph cache.
    if (!strncmp(op, "text.lines.", 11) || !strcmp(op, "text.shape") || !strcmp(op, "text.carets")) {
        @autoreleasepool { return managed(VUITextOperation(@(op), @(key), @(value))); }
    }
    __block vx_result reply;
    callMain(^{ reply = vx_ext_uiService(op, key, value); });
    if (!strcmp(op, "text.register") && !reply.error) {
        NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
        [thread removeObjectForKey:@"vela.text.paragraph"];
        [thread removeObjectForKey:@"vela.text.style"];
    }
    return managed(reply);
}
NUMBER(uiLabelWidth, (const char *role, const char *value, const char *options, uint64_t size), (role, value, options, size))
#endif
