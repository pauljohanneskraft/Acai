#ifndef CODEC_H
#define CODEC_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum { CODEC_FAST, CODEC_SMALL } CodecMode;

struct Codec {
    CodecMode mode;
    unsigned char *buffer;
    size_t length;
};

struct Codec *codec_open(CodecMode mode);
int codec_write(struct Codec *codec, const unsigned char *bytes, size_t length);
void codec_close(struct Codec *codec);

#ifdef __cplusplus
}
#endif

#endif
