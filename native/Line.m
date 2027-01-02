#import "Line.h"
CTLineRef VUICreateLine(const char *input, size_t length, NSDictionary *lineAttributes) {
    CFStringRef s = CFStringCreateWithBytes(NULL, (const UInt8 *)input,length,kCFStringEncodingUTF8,false);
    if (!s) return NULL;
    CFAttributedStringRef source = CFAttributedStringCreate(NULL,s,(__bridge CFDictionaryRef)lineAttributes);
    CFRelease(s);
    if (!source) return NULL;
    CTLineRef line = CTLineCreateWithAttributedString(source);
    CFRelease(source);
    return line;
}
