#pragma once
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
CTLineRef VUICreateLine(const char *input, size_t length, NSDictionary *lineAttributes) CF_RETURNS_RETAINED;
