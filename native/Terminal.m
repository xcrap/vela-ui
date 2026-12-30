#import "Host.h"
#import <util.h>
#import <signal.h>
#import <sys/wait.h>
#import <sys/ioctl.h>
#import <unistd.h>
#import <fcntl.h>

// Only explicitly started, local child processes. Never interpret output as
// application commands, links, pasteboard access or executable code.
@interface VUITerminal : NSObject
@property int master, child;
@property dispatch_source_t source;
@property NSMutableData *buffer;
@property NSMutableString *screen;
@property NSUInteger escape;
@property BOOL overwrite;
@property (weak) VUIHost *owner;
@property NSString *key;
@end
@implementation VUITerminal
- (void)shutdown {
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
- (void)consume:(NSString *)part {
    for (NSUInteger i=0; i<part.length; i++) {
        unichar ch = [part characterAtIndex:i];
        if (self.escape) {
            if (self.escape == 1) self.escape = ch == '[' ? 2 : ch == ']' ? 3 : 0;
            else if (self.escape == 2 && ch >= 64 && ch <= 126) {
                if (ch == 'J') [self.screen setString:@""];
                self.escape = 0;
            } else if (self.escape == 3 && (ch == 7 || ch == 27)) self.escape = 0;
            continue;
        }
        if (ch == 27) { self.escape = 1; continue; }
        if (ch == '\r') { self.overwrite = YES; continue; }
        if (self.overwrite && ch != '\n') {
            NSRange end = [self.screen rangeOfString:@"\n" options:NSBackwardsSearch];
            NSUInteger start = end.location == NSNotFound ? 0 : NSMaxRange(end);
            [self.screen deleteCharactersInRange:NSMakeRange(start,self.screen.length-start)];
        }
        self.overwrite = NO;
        if (ch == 8 && self.screen.length)
            [self.screen deleteCharactersInRange:[self.screen rangeOfComposedCharacterSequenceAtIndex:self.screen.length-1]];
        else if (ch >= 32 || ch == 10 || ch == 9) [self.screen appendFormat:@"%C",ch];
    }
    if (self.screen.length > 65536) {
        NSRange trim = [self.screen rangeOfComposedCharacterSequencesForRange:NSMakeRange(0,self.screen.length-65536)];
        [self.screen deleteCharactersInRange:trim];
    }
    [self.owner send:VUIWake key:self.key value:self.screen.copy];
    VUIWakePump();
}
- (void)readable {
    char bytes[8192];
    ssize_t n = read(self.master,bytes,sizeof(bytes));
    if (n < 0 && (errno == EINTR || errno == EAGAIN)) return;
    if (n <= 0) {
        [self consume:@"\n[Session ended]"];
        [self shutdown];
        [self.owner.terminals removeObjectForKey:self.key];
        return;
    }
    [self.buffer appendBytes:bytes length:n];
    NSUInteger size = self.buffer.length;
    for (int i=0; i<4 && size>0; i++,size--) {
        NSString *s = [[NSString alloc] initWithBytes:self.buffer.bytes length:size encoding:NSUTF8StringEncoding];
        if (!s) continue;
        [self consume:s];
        [self.buffer replaceBytesInRange:NSMakeRange(0,size) withBytes:NULL length:0];
        return;
    }
    if (self.buffer.length > 3) {
        [self consume:[[NSString alloc] initWithData:self.buffer encoding:NSISOLatin1StringEncoding]];
        self.buffer.length = 0;
    }
}
@end

void VUIEndTerminal(id session) { [(VUITerminal *)session shutdown]; }
vx_result VUITerminalCommand(NSString *op, NSString *key, NSString *value) {
    NSString *name = key;
    VUITerminal *term = host.terminals[name];
    if ([op isEqual:@"terminal.start"]) {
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
        term.buffer = [NSMutableData new];
        term.screen = [NSMutableString new];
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
        NSData *bytes = [value dataUsingEncoding:NSUTF8StringEncoding];
        if (write(term.master,bytes.bytes,bytes.length) != bytes.length) return vx_error("incomplete terminal write");
    } else if ([op isEqual:@"terminal.resize"]) {
        int cols, rows;
        if (sscanf(value.UTF8String,"%d %d",&cols,&rows)!=2 || cols<1 || rows<1 || cols>4096 || rows>4096)
            return vx_error("invalid terminal size");
        struct winsize size = {.ws_row=rows,.ws_col=cols};
        if (ioctl(term.master,TIOCSWINSZ,&size)) return vx_error("terminal resize failed");
    } else return vx_error("unknown terminal operation");
    return vx_ok("",0);
}
