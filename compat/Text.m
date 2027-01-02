#import "Host.h"
#import "../native/Line.h"

bool bloodui_cabi_measure_text(uint64_t e,uint64_t w,const uint8_t *input,size_t length,
                              float size,float wrap,VelaMetrics *out) {
    @autoreleasepool {
        if (!VCFind(e,w) || !out || !extent(size) || !size || !extent(wrap)) return false;
        NSString *text=VCString(input,length);
        if (!text) return false;
        NSFont *font=[NSFont systemFontOfSize:size];
        NSAttributedString *value=[[NSAttributedString alloc] initWithString:text
            attributes:@{NSFontAttributeName:font}];
        CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)value);
        if (!line) return false;
        CGFloat ascent=0,descent=0;
        double width=CTLineGetTypographicBounds(line,&ascent,&descent,NULL);
        CFRelease(line);
        uint64_t lines=1;
        if (wrap>0 && text.length) {
            CTTypesetterRef ts=CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)value);
            if (!ts) return false;
            lines=0;
            for (CFIndex i=0; i<(CFIndex)text.length; ++lines) {
                CFIndex n=CTTypesetterSuggestLineBreak(ts,i,wrap);
                if (!n) n=[text rangeOfComposedCharacterSequenceAtIndex:i].length;
                i+=n;
            }
            CFRelease(ts);
        }
        *out=(VelaMetrics){width,ascent,descent,lines};
        return true;
    }
}

uint64_t bloodui_cabi_shape_text(uint64_t e,uint64_t w,const uint8_t *input,size_t length,
                                float size,VelaGlyph *out,size_t cap) {
    @autoreleasepool {
        if (!VCFind(e,w) || !extent(size) || !size || !length || !input || length>INT_MAX || (cap && !out)) return 0;
        CTLineRef line=VUICreateLine((const char *)input,length,@{NSFontAttributeName:[NSFont systemFontOfSize:size]});
        if (!line) return 0;
        // Core Text gives UTF-16 indices, while callers expect byte offsets.
        size_t *offset=calloc(length+1,sizeof(size_t));
        if (!offset) { CFRelease(line); return 0; }
        size_t units=0, count=0;
        for (size_t i=0; i<length; ++i) {
            if ((input[i]&0xc0)==0x80) continue;
            offset[units++]=i;
            if (input[i]>=0xf0) offset[units++]=i;
        }
        for (id part in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
            CTRunRef run=(__bridge CTRunRef)part;
            for (CFIndex j=0; j<CTRunGetGlyphCount(run); ++j,++count) {
                if (count>=cap) continue;
                CFRange range=CFRangeMake(j,1);
                CGGlyph glyph;
                CGPoint point;
                CGSize advance;
                CFIndex index;
                CTRunGetGlyphs(run,range,&glyph);
                CTRunGetPositions(run,range,&point);
                CTRunGetAdvances(run,range,&advance);
                CTRunGetStringIndices(run,range,&index);
                out[count]=(VelaGlyph){(size_t)index<units?offset[index]:0,glyph,point.x,-point.y,advance.width};
            }
        }
        free(offset);
        CFRelease(line);
        return count;
    }
}
