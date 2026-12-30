#import "Host.h"
#import <Security/Security.h>
#import <UserNotifications/UserNotifications.h>
#import <Carbon/Carbon.h>

// A registration owns only its requested chord, never a keyboard monitor.
@interface VUIHotKey : NSObject
@property EventHotKeyRef token;
@property UInt32 index;
@property (weak) VUIHost *owner;
@property NSString *key;
@end
@implementation VUIHotKey
- (void)dealloc { if (_token) UnregisterEventHotKey(_token); }
@end

static OSStatus hotkey(EventHandlerCallRef handler, EventRef event, void *user) {
    EventHotKeyID id;
    if (GetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,NULL,sizeof(id),NULL,&id) != noErr ||
        id.signature != 'Vela') return eventNotHandledErr;
    for (VUIHost *window in windows.allValues) {
        for (VUIHotKey *registration in window.hotkeys.allValues) {
            if (registration.index == id.id) {
                [window send:VUIKey key:registration.key value:@"global"];
                VUIWakePump();
                return noErr;
            }
        }
    }
    return eventNotHandledErr;
}

static vx_result registerKey(NSString *key, NSString *value) {
    static EventHandlerRef handler;
    static UInt32 next;
    if (!handler) {
        EventTypeSpec type = {kEventClassKeyboard,kEventHotKeyPressed};
        if (InstallApplicationEventHandler(hotkey,1,&type,NULL,&handler) != noErr)
            return vx_error("hotkey handler unavailable");
    }
    if (!key.length || value.integerValue < 0 || value.integerValue > 127)
        return vx_error("invalid virtual key");
    VUIHotKey *registration = [VUIHotKey new];
    registration.key = key;
    registration.index = ++next;
    EventHotKeyID id = {'Vela',next};
    EventHotKeyRef ref;
    NSArray *parts = [value componentsSeparatedByString:@" "];
    NSInteger bits = parts.count > 1 ? [parts[1] integerValue] : 3;
    if (bits < 1 || bits > 15) return vx_error("invalid modifiers");
    UInt32 modifiers = ((bits&1) ? cmdKey : 0) | ((bits&2) ? optionKey : 0) | ((bits&4) ? controlKey : 0) | ((bits&8) ? shiftKey : 0);
    if (RegisterEventHotKey(value.intValue, modifiers, id, GetApplicationEventTarget(),0,&ref) != noErr)
        return vx_error("hotkey unavailable");
    registration.token = ref;
    if (!host.hotkeys) host.hotkeys = [NSMutableDictionary new];
    host.hotkeys[key] = registration;
    return vx_ok("",0);
}

static vx_result secret(NSString *op, NSString *key, NSString *value, NSString *bundle) {
    if (!key.length) return vx_error("missing application account");
    NSMutableDictionary *query = [@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService:[bundle stringByAppendingString:@".vela-ui"],
        (__bridge id)kSecAttrAccount:key} mutableCopy];
    OSStatus status;
    if ([op isEqual:@"secret.get"]) {
        query[(__bridge id)kSecReturnData] = @YES;
        CFTypeRef found = NULL;
        status = SecItemCopyMatching((__bridge CFDictionaryRef)query,&found);
        NSData *bytes = CFBridgingRelease(found);
        if (!status) {
            NSString *text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
            return text ? VUIString(text) : vx_error("expected text in application keychain");
        }
    } else if ([op isEqual:@"secret.put"]) {
        NSDictionary *data = @{(__bridge id)kSecValueData:[value dataUsingEncoding:NSUTF8StringEncoding]};
        status = SecItemUpdate((__bridge CFDictionaryRef)query,(__bridge CFDictionaryRef)data);
        if (status == errSecItemNotFound) {
            [query addEntriesFromDictionary:data];
            status = SecItemAdd((__bridge CFDictionaryRef)query,NULL);
        }
    } else if ([op isEqual:@"secret.remove"]) status = SecItemDelete((__bridge CFDictionaryRef)query);
    else return vx_error("unknown keychain operation");
    if (status == errSecItemNotFound) return vx_error("application account not found");
    return status ? vx_error("keychain operation failed") : vx_ok("",0);
}

vx_result VUIPlatform(NSString *op, NSString *key, NSString *value) {
    if ([op isEqual:@"hotkey"]) return registerKey(key,value);
    if ([op isEqual:@"unregister"]) [host.hotkeys removeObjectForKey:key];
    else if ([op isEqual:@"chrome"]) {
        host.window.titlebarAppearsTransparent = value.boolValue;
        host.window.titleVisibility = value.boolValue ? NSWindowTitleHidden : NSWindowTitleVisible;
    } else if ([op isEqual:@"dock"]) {
        [NSApp setActivationPolicy:value.boolValue ? NSApplicationActivationPolicyRegular : NSApplicationActivationPolicyAccessory];
    } else {
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
        if (!bundle.length) return vx_error("service requires a bundled application");
        if ([op hasPrefix:@"secret."]) return secret(op,key,value,bundle);
        if (![op isEqual:@"notify"] || !key.length) return vx_error("unknown platform operation");
        VUIHost *target = host;
        UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
        UNMutableNotificationContent *content = [UNMutableNotificationContent new];
        content.title = host.window.title;
        content.body = value;
        void (^finish)(NSString *) = ^(NSString *status) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [target send:VUIWake key:key value:status];
                VUIWakePump();
            });
        };
        [center requestAuthorizationWithOptions:UNAuthorizationOptionAlert completionHandler:^(BOOL granted,NSError *error) {
            if (!granted) { finish(@"denied"); return; }
            UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:key content:content trigger:nil];
            [center addNotificationRequest:request withCompletionHandler:^(NSError *err) {
                finish(err ? @"failed" : @"scheduled");
            }];
        }];
    }
    return vx_ok("",0);
}
