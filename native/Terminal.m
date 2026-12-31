#import "Host.h"
#import "Screen.h"
#import <util.h>
#import <signal.h>
#import <sys/wait.h>
#import <sys/ioctl.h>
#import <unistd.h>
#import <fcntl.h>

// Explicit local or remote sessions. Never interpret output as
// application commands, links, pasteboard access or executable code.
@interface VUITerminal : NSObject
@property int master, child;
@property dispatch_source_t source;
@property NSURLSessionWebSocketTask *socket;
@property NSURLSession *session;
@property NSURL *url;
@property VUIScreen *grid;
@property NSMutableData *pending;
@property dispatch_source_t writable;
@property NSUInteger queued;
@property BOOL failed;
@property VUITranscript *transcript;
@property BOOL offline;
@property (weak) VUIHost *owner;
@property NSString *key;
@end
@implementation VUITerminal
- (void)shutdown {
    [self.socket cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    [self.session invalidateAndCancel];
    self.socket = nil;
    self.session = nil;
    if (self.writable) dispatch_source_cancel(self.writable);
    self.writable = nil;
    if (!self.source) return;
    dispatch_source_cancel(self.source);
    self.source = nil;
    int pid = self.child;
    self.child = 0;
    if (pid > 0) {
        kill(pid,SIGHUP);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            int status;
            for (int i=0;i<20;i++) {
                if (waitpid(pid,&status,WNOHANG) == pid) return;
                usleep(25000);
            }
            kill(pid,SIGKILL);
            waitpid(pid,&status,0);
        });
    }
}
- (void)dealloc { [self shutdown]; }
- (void)wake:(NSString *)value {
    if (self.owner.terminals[self.key] != self) return;
    [self.owner send:VUIWake key:self.key value:value];
    VUIWakePump();
}
- (void)stop:(NSString *)reason {
    [self wake:reason.length ? reason : self.grid.value.string.copy];
    [self shutdown];
    // Keep the final screen available through the disconnect event.
    // The owner can close it explicitly or release it with the window.
    self.offline = YES;
    self.grid.send = nil;
}
- (void)consume:(NSData *)bytes {
    [self.grid feed:bytes];
    [self wake:self.grid.value.string.copy];
}
- (void)readable {
    char bytes[8192];
    ssize_t n = read(self.master,bytes,sizeof bytes);
    if (n<0 && (errno==EAGAIN || errno==EINTR)) return;
    if (n<=0) { [self stop:@""]; return; }
    [self consume:[NSData dataWithBytes:bytes length:n]];
}
- (void)flush {
    while (self.pending.length) {
        ssize_t n = write(self.master,self.pending.bytes,self.pending.length);
        if (n<0 && errno==EINTR) continue;
        if (n<0 && errno==EAGAIN) {
            if (!self.writable) {
                self.writable = dispatch_source_create(DISPATCH_SOURCE_TYPE_WRITE,self.master,0,dispatch_get_main_queue());
                __weak VUITerminal *weak = self;
                dispatch_source_set_event_handler(self.writable, ^{ [weak flush]; });
                dispatch_resume(self.writable);
            }
            return;
        }
        if (n<=0) { self.failed = YES; break; }
        [self.pending replaceBytesInRange:NSMakeRange(0,n) withBytes:NULL length:0];
    }
    if (self.writable) dispatch_source_cancel(self.writable);
    self.writable = nil;
}
- (void)write:(NSData *)bytes {
    if (bytes.length + self.pending.length + self.queued > 4*1024*1024) { self.failed = YES; return; }
    if (self.socket) {
        NSString *text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
        NSURLSessionWebSocketMessage *msg = text ? [[NSURLSessionWebSocketMessage alloc] initWithString:text] :
                                                  [[NSURLSessionWebSocketMessage alloc] initWithData:bytes];
        self.queued += bytes.length;
        __weak VUITerminal *weak = self;
        [self.socket sendMessage:msg completionHandler:^(NSError *error) {
            VUITerminal *term = weak;
            term.queued -= bytes.length;
            if (error && term.socket) [term stop:@"terminal write failed"];
        }];
    } else {
        [self.pending appendData:bytes];
        [self flush];
    }
}
- (void)receive {
    __weak VUITerminal *weak = self;
    [self.socket receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *msg, NSError *error) {
        VUITerminal *term = weak;
        if (!term.socket) return;
        if (error || !msg) { [term stop:@"remote terminal closed"]; return; }
        NSData *bytes = msg.data ?: [msg.string dataUsingEncoding:NSUTF8StringEncoding];
        // /api/pty/:id/connect reserves NUL-prefixed binary frames for metadata.
        if (bytes.length && !(msg.data && ((const uint8_t *)bytes.bytes)[0]==0 &&
                               [term.url.path hasSuffix:@"/connect"])) [term consume:bytes];
        [term receive];
    }];
}
- (void)remoteSize:(int)cols rows:(int)rows {
    if (![self.url.path hasSuffix:@"/connect"]) return;
    NSURLComponents *url = [NSURLComponents componentsWithURL:self.url.URLByDeletingLastPathComponent
                                      resolvingAgainstBaseURL:NO];
    url.scheme = [url.scheme isEqual:@"wss"] ? @"https" : @"http";
    url.path = [self.url.path stringByDeletingLastPathComponent];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url.URL];
    req.HTTPMethod = @"PUT";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"size":@{@"cols":@(cols),@"rows":@(rows)}} options:0 error:nil];
    __weak VUITerminal *weak = self;
    [[self.session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger code = [(NSHTTPURLResponse *)response statusCode];
        if (error || code<200 || code>=300) [weak wake:@"remote resize failed"];
    }] resume];
}
- (void)prepare {
    self.pending = [NSMutableData new];
    self.grid = [VUIScreen new];
    self.transcript = self.grid;
    __weak VUITerminal *weak = self;
    self.grid.send = ^(NSData *bytes) { [weak write:bytes]; };
}
@end

void VUIEndTerminal(id session) { [(VUITerminal *)session shutdown]; }
vx_result VUITerminalCommand(NSString *op, NSString *key, NSString *value) {
    NSString *name = key;
    VUITerminal *term = host.terminals[name];
    if ([op isEqual:@"terminal.screen"]) {
        if (term && (!term.offline || !term.grid)) return vx_error("expected a recorded screen");
        if (!term) {
            term = [VUITerminal new];
            term.offline = YES;
            term.grid = [VUIScreen new];
            term.transcript = term.grid;
            host.terminals[key] = term;
        }
        [term.grid feed:[value dataUsingEncoding:NSUTF8StringEncoding]];
        return VUIString(term.grid.value.string);
    }
    if ([op isEqual:@"terminal.images"]) {
        if (!term.grid) return vx_error("expected a terminal grid");
        return VUIString(@(term.grid.imageCount).stringValue);
    }
    if ([op isEqual:@"terminal.feed"]) {
        if (term && (!term.offline || term.grid)) return vx_error("expected a transcript key");
        if (!term) {
            term = [VUITerminal new];
            term.offline = YES;
            term.transcript = [VUITranscript new];
            host.terminals[key] = term;
        }
        [term.transcript append:value];
        return VUIString(term.transcript.value.string);
    }
    if ([op isEqual:@"terminal.links"]) {
        if (!term) return vx_error("unknown transcript");
        NSData *data = [NSJSONSerialization dataWithJSONObject:term.transcript.links options:0 error:nil];
        return vx_ok(data.bytes,data.length);
    }
    if (term.offline && ![op isEqual:@"terminal.close"] && ![op isEqual:@"terminal.resize"]) return vx_error("no PTY attached");
    if ([op isEqual:@"terminal.connect"]) {
        NSURL *url = [NSURL URLWithString:value];
        BOOL local = [@[@"localhost",@"127.0.0.1",@"::1"] containsObject:url.host.lowercaseString];
        if (term || !url.host.length || url.user || url.password || url.fragment ||
            !([url.scheme isEqual:@"wss"] || (local && [url.scheme isEqual:@"ws"])))
            return vx_error("expected a new session and a secure WebSocket URL");
        term = [VUITerminal new];
        term.owner = host;
        term.key = key;
        term.url = url;
        [term prepare];
        term.session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration
                                                      delegate:nil delegateQueue:NSOperationQueue.mainQueue];
        term.socket = [term.session webSocketTaskWithURL:url];
        term.socket.maximumMessageSize = 4*1024*1024;
        host.terminals[name] = term;
        [term.socket resume];
        [term receive];
    } else if ([op isEqual:@"terminal.start"]) {
        if (term || !value.isAbsolutePath || ![NSFileManager.defaultManager isExecutableFileAtPath:value])
            return vx_error("expected a new session and executable path");
        const char *path = value.fileSystemRepresentation;
        int fd;
        struct winsize size = {.ws_row=24,.ws_col=80};
        pid_t pid = forkpty(&fd,NULL,NULL,&size);
        if (!pid) {
            char *const argv[] = {(char *)path,NULL};
            execv(path,argv);
            _exit(127);
        }
        if (pid < 0) return vx_error("could not create terminal");
        fcntl(fd,F_SETFL,O_NONBLOCK);
        fcntl(fd,F_SETFD,FD_CLOEXEC);
        term = [VUITerminal new];
        term.master = fd;
        term.child = pid;
        term.key = key;
        term.owner = host;
        [term prepare];
        term.source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ,fd,0,dispatch_get_main_queue());
        __weak VUITerminal *weak = term;
        dispatch_source_set_event_handler(term.source, ^{ [weak readable]; });
        dispatch_source_set_cancel_handler(term.source, ^{ close(fd); });
        host.terminals[name] = term;
        dispatch_resume(term.source);
    } else if (!term) return vx_error("terminal not running");
    else if ([op isEqual:@"terminal.close"]) {
        [term shutdown];
        [host.terminals removeObjectForKey:name];
    } else if ([op isEqual:@"terminal.write"]) {
        [term write:[value dataUsingEncoding:NSUTF8StringEncoding]];
    } else if ([op isEqual:@"terminal.key"]) {
        if (![term.grid key:value]) return vx_error("unknown terminal key");
    } else if ([op isEqual:@"terminal.paste"]) {
        if ([value containsString:@"\033"]) return vx_error("paste includes escape");
        [term.grid paste:value];
    } else if ([op isEqual:@"terminal.resize"]) {
        int cols, rows;
        if (sscanf(value.UTF8String,"%d %d",&cols,&rows)!=2 || cols<1 || rows<1 || cols>4096 || rows>4096 || rows*cols>262144 || !term.grid)
            return vx_error("invalid terminal size");
        struct winsize size = {.ws_row=rows,.ws_col=cols};
        if (term.socket) [term remoteSize:cols rows:rows];
        else if (!term.offline && ioctl(term.master,TIOCSWINSZ,&size)) return vx_error("terminal resize failed");
        [term.grid resize:cols rows:rows];
        return VUIString(term.grid.value.string);
    } else return vx_error("unknown terminal operation");
    if (term.failed) { term.failed = NO; return vx_error("terminal write failed or queue full"); }
    return vx_ok("",0);
}
NSAttributedString *VUITerminalContent(NSString *key) {
    VUITerminal *term = host.terminals[key];
    return term.transcript.value;
}
