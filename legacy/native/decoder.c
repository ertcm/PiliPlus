/*
 * Minimal MP4 software decoder for devices without a usable AVC High Profile
 * codec. Runs on one Java worker. Network, audio focus and timing live in the
 * Activity process. FFmpeg sees a bounded, seekable byte stream, never a URL.
 */
#include <jni.h>
#include <android/native_window_jni.h>
#include <android/bitmap.h>
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <string.h>
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>
#include <libavutil/channel_layout.h>
#include <libavutil/imgutils.h>
#include <libswresample/swresample.h>
#include <libswscale/swscale.h>

#define IO_BYTES (32 * 1024)
#define AUDIO_SAMPLES 8192
#define AUDIO_BYTES (AUDIO_SAMPLES * 2 * (int)sizeof(int16_t))
#define MAX_PIXELS (1920 * 1088)

typedef struct {
    JNIEnv *env;
    jobject player;
    jmethodID read_at, length, format, action, video, audio;
    jbyteArray input, pcm;
    int64_t offset;
    ANativeWindow *window;
    int width, height;
    jobject canvas;
    jmethodID obtain, publish;
    struct SwsContext *sws;
    SwrContext *swr;
    uint8_t *sound;
    int sample_rate, channels, sample_format;
    int64_t discard_before;
    int rendered;
} Decoder;

static int read_media(void *opaque, uint8_t *buf, int size) {
    Decoder *d = opaque;
    JNIEnv *env = d->env;
    // FFmpeg can call read or seek again while unwinding a failed probe.
    // Leave a Java exception pending for the outer Java catch block, and
    // never make another ordinary JNI call until control returns there.
    if ((*env)->ExceptionCheck(env)) return AVERROR_EXIT;
    size = FFMIN(size, IO_BYTES);
    int got = (*env)->CallIntMethod(env, d->player, d->read_at, (jlong)d->offset, d->input, size);
    if ((*env)->ExceptionCheck(env) || got < -1 || got > size) return AVERROR(EIO);
    if (got <= 0) return AVERROR_EOF;
    (*env)->GetByteArrayRegion(env, d->input, 0, got, (jbyte *)buf);
    if ((*env)->ExceptionCheck(env)) return AVERROR_EXIT;
    d->offset += got;
    return got;
}

static int64_t seek_media(void *opaque, int64_t offset, int whence) {
    Decoder *d = opaque;
    JNIEnv *env = d->env;
    if ((*env)->ExceptionCheck(env)) return AVERROR_EXIT;
    whence &= ~AVSEEK_FORCE;
    int64_t length = (*env)->CallLongMethod(env, d->player, d->length);
    if ((*env)->ExceptionCheck(env)) return AVERROR_EXIT;
    if (whence == AVSEEK_SIZE) return length < 0 ? AVERROR(ENOSYS) : length;
    int64_t base;
    if (whence == SEEK_SET) base = 0;
    else if (whence == SEEK_CUR) base = d->offset;
    else if (whence == SEEK_END && length > 0) base = length;
    else return AVERROR(EINVAL);
    if (offset < -base || offset > INT64_MAX - base) return AVERROR(EINVAL);
    if (length >= 0 && base + offset > length) return AVERROR(EINVAL);
    return d->offset = base + offset;
}

static AVCodecContext *open_codec(AVStream *stream, enum AVCodecID id) {
    if (!stream || stream->codecpar->codec_id != id) return NULL;
    const AVCodec *codec = avcodec_find_decoder(id);
    if (!codec) return NULL;
    AVCodecContext *ctx = avcodec_alloc_context3(codec);
    if (!ctx) return NULL;
    ctx->thread_count = id == AV_CODEC_ID_H264 ? 2 : 1;
    ctx->max_pixels = MAX_PIXELS;
    ctx->pkt_timebase = stream->time_base;
    if (avcodec_parameters_to_context(ctx, stream->codecpar) < 0 ||
        avcodec_open2(ctx, codec, NULL) < 0) {
        avcodec_free_context(&ctx);
    }
    return ctx;
}

static int canvas_picture(Decoder *d, AVFrame *f) {
    JNIEnv *env = d->env;
    jobject frame = (*env)->CallObjectMethod(env, d->canvas, d->obtain, f->width, f->height);
    if (!frame || (*env)->ExceptionCheck(env)) return AVERROR(ENOMEM);
    AndroidBitmapInfo info;
    void *pixels = NULL;
    int rc = AVERROR_EXTERNAL;
    if (AndroidBitmap_getInfo(env, frame, &info) == ANDROID_BITMAP_RESULT_SUCCESS &&
            info.format == ANDROID_BITMAP_FORMAT_RGB_565 && info.width == (uint32_t)f->width &&
            info.height == (uint32_t)f->height && info.stride >= info.width * 2 &&
            AndroidBitmap_lockPixels(env, frame, &pixels) == ANDROID_BITMAP_RESULT_SUCCESS) {
        uint8_t *dst[4] = {pixels, NULL, NULL, NULL};
        int lines[4] = {(int)info.stride, 0, 0, 0};
        int rows = sws_scale(d->sws, (const uint8_t *const *)f->data, f->linesize, 0, f->height, dst, lines);
        if (AndroidBitmap_unlockPixels(env, frame) == ANDROID_BITMAP_RESULT_SUCCESS && rows > 0) {
            (*env)->CallVoidMethod(env, d->canvas, d->publish);
            d->rendered = 1;
            rc = 0;
        }
    }
    (*env)->DeleteLocalRef(env, frame);
    return rc;
}

static int picture(Decoder *d, AVFrame *f, int ms) {
    JNIEnv *env = d->env;
    if (f->width <= 0 || f->height <= 0 || (int64_t)f->width * f->height > MAX_PIXELS)
        return AVERROR_INVALIDDATA;
    jboolean render = (*env)->CallBooleanMethod(env, d->player, d->video, ms);
    if ((*env)->ExceptionCheck(env)) return AVERROR_EXTERNAL;
    if (!render) return 0;
    if (d->window && (d->width != f->width || d->height != f->height)) {
        if (ANativeWindow_setBuffersGeometry(d->window, f->width, f->height,
                WINDOW_FORMAT_RGB_565) != 0)
            return AVERROR_EXTERNAL;
        d->width = f->width;
        d->height = f->height;
    }
    d->sws = sws_getCachedContext(d->sws, f->width, f->height, f->format, f->width, f->height,
            AV_PIX_FMT_RGB565LE, SWS_FAST_BILINEAR, NULL, NULL, NULL);
    if (!d->sws) return AVERROR(ENOMEM);
    if (d->canvas) return canvas_picture(d, f);
    ANativeWindow_Buffer out;
    if (ANativeWindow_lock(d->window, &out, NULL) != 0) return AVERROR_EXTERNAL;
    int rows = 0;
    if (out.width >= f->width && out.height >= f->height && out.stride >= f->width &&
            out.format == WINDOW_FORMAT_RGB_565 && out.bits) {
        uint8_t *dst[4] = {out.bits, NULL, NULL, NULL};
        int lines[4] = {out.stride * 2, 0, 0, 0};
        rows = sws_scale(d->sws, (const uint8_t *const *)f->data, f->linesize, 0, f->height, dst, lines);
    }
    int result = ANativeWindow_unlockAndPost(d->window);
    if (rows <= 0 || result != 0) return AVERROR_EXTERNAL;
    d->rendered = 1;
    return 0;
}

static int samples(Decoder *d, AVFrame *f, int ms) {
    if (f->sample_rate < 8000 || f->sample_rate > 192000 ||
        f->ch_layout.nb_channels < 1 || f->ch_layout.nb_channels > 8) return AVERROR_INVALIDDATA;
    if (!d->swr || d->sample_rate != f->sample_rate ||
            d->channels != f->ch_layout.nb_channels || d->sample_format != f->format) {
        swr_free(&d->swr);
        AVChannelLayout stereo = AV_CHANNEL_LAYOUT_STEREO;
        int rc = swr_alloc_set_opts2(&d->swr, &stereo, AV_SAMPLE_FMT_S16, 44100,
                &f->ch_layout, f->format, f->sample_rate, 0, NULL);
        if (rc < 0 || swr_init(d->swr) < 0) return AVERROR_INVALIDDATA;
        d->sample_rate = f->sample_rate;
        d->channels = f->ch_layout.nb_channels;
        d->sample_format = f->format;
    }
    int n = swr_convert(d->swr, &d->sound, AUDIO_SAMPLES,
            (const uint8_t **)f->extended_data, f->nb_samples);
    if (n <= 0) return n;
    JNIEnv *env = d->env;
    (*env)->SetByteArrayRegion(env, d->pcm, 0, n * 4, (const jbyte *)d->sound);
    if ((*env)->ExceptionCheck(env)) return AVERROR_EXTERNAL;
    (*env)->CallVoidMethod(env, d->player, d->audio, d->pcm, n * 4, ms);
    return 0;
}

static int decode_packet(Decoder *d, AVCodecContext *ctx, AVStream *stream, AVPacket *pkt, AVFrame *f) {
    int rc = avcodec_send_packet(ctx, pkt);
    if (rc < 0 && rc != AVERROR_EOF) return rc;
    while ((rc = avcodec_receive_frame(ctx, f)) == 0) {
        int64_t stamp = f->best_effort_timestamp;
        if (stamp != AV_NOPTS_VALUE) {
            int64_t time = av_rescale_q(stamp, stream->time_base, (AVRational){1, 1000});
            if (time >= d->discard_before && time <= INT_MAX)
                rc = ctx->codec_type == AVMEDIA_TYPE_VIDEO ?
                    picture(d, f, (int)time) : samples(d, f, (int)time);
        }
        av_frame_unref(f);
        if (rc < 0 || (*d->env)->ExceptionCheck(d->env)) return AVERROR_EXTERNAL;
    }
    return rc == AVERROR(EAGAIN) || rc == AVERROR_EOF ? 0 : rc;
}

JNIEXPORT jint JNICALL
Java_com_example_piliplus_tv_legacy_SoftwarePlayer_decode(JNIEnv *env, jobject player, jobject surface, jobject canvas) {
    Decoder d = {.env = env, .player = player, .canvas = canvas};
    if (canvas) {
        jclass view = (*env)->GetObjectClass(env, canvas);
        if (!view) return -1;
        d.obtain = (*env)->GetMethodID(env, view, "obtain", "(II)Landroid/graphics/Bitmap;");
        if (!d.obtain) return -1;
        d.publish = (*env)->GetMethodID(env, view, "publish", "()V");
        if ((*env)->ExceptionCheck(env)) return -1;
    }
    jclass klass = (*env)->GetObjectClass(env, player);
    if (!klass) return -1;
    d.read_at = (*env)->GetMethodID(env, klass, "readAt", "(J[BI)I");
    if (!d.read_at) return -1;
    d.length = (*env)->GetMethodID(env, klass, "size", "()J");
    if (!d.length) return -1;
    d.format = (*env)->GetMethodID(env, klass, "format", "(IIIZ)V");
    if (!d.format) return -1;
    d.action = (*env)->GetMethodID(env, klass, "nextAction", "()I");
    if (!d.action) return -1;
    d.video = (*env)->GetMethodID(env, klass, "video", "(I)Z");
    if (!d.video) return -1;
    d.audio = (*env)->GetMethodID(env, klass, "audio", "([BII)V");
    if ((*env)->ExceptionCheck(env)) return -1;
    d.input = (*env)->NewByteArray(env, IO_BYTES);
    if (!d.input) return -1;
    d.pcm = (*env)->NewByteArray(env, AUDIO_BYTES);
    if (!d.pcm) return -1;

    int rc = AVERROR(ENOMEM);
    AVFormatContext *fmt = avformat_alloc_context();
    AVCodecContext *video = NULL, *audio = NULL;
    AVPacket *packet = av_packet_alloc();
    AVFrame *frame = av_frame_alloc();
    if (!canvas) d.window = ANativeWindow_fromSurface(env, surface);
    d.sound = av_malloc(AUDIO_BYTES);
    uint8_t *buffer = av_malloc(IO_BYTES);
    AVIOContext *io = buffer ? avio_alloc_context(buffer, IO_BYTES, 0, &d, read_media, NULL, seek_media) : NULL;
    if (!io) av_free(buffer);
    if (!fmt || !packet || !frame || !io || (!canvas && !d.window) || !d.sound ||
            (*env)->ExceptionCheck(env)) goto done;
    fmt->pb = io;
    fmt->flags |= AVFMT_FLAG_CUSTOM_IO;
    fmt->max_streams = 16;
    fmt->probesize = 1024 * 1024;
    const AVInputFormat *mov = av_find_input_format("mov");
    if (!mov) goto done;
    rc = avformat_open_input(&fmt, NULL, mov, NULL);
    if (rc < 0 || (*env)->ExceptionCheck(env)) goto done;
    int v = av_find_best_stream(fmt, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    int a = av_find_best_stream(fmt, AVMEDIA_TYPE_AUDIO, -1, v, NULL, 0);
    rc = AVERROR_DECODER_NOT_FOUND;
    if (v < 0 || !(video = open_codec(fmt->streams[v], AV_CODEC_ID_H264))) goto done;
    if (a >= 0 && !(audio = open_codec(fmt->streams[a], AV_CODEC_ID_AAC))) goto done;
    if (video->width <= 0 || video->height <= 0 ||
        (int64_t)video->width * video->height > MAX_PIXELS) goto done;
    int length = fmt->duration > 0 ? (int)FFMIN(INT_MAX, fmt->duration / 1000) : 0;
    (*env)->CallVoidMethod(env, player, d.format, video->width, video->height, length, (jboolean)(audio != NULL));
    if ((*env)->ExceptionCheck(env)) goto done;

    for (;;) {
        int action = (*env)->CallIntMethod(env, player, d.action);
        if (action == -1 || (*env)->ExceptionCheck(env)) { rc = AVERROR_EXIT; break; }
        if (action >= 0) {
            int64_t stamp = av_rescale_q(action, (AVRational){1, 1000}, fmt->streams[v]->time_base);
            rc = av_seek_frame(fmt, v, stamp, AVSEEK_FLAG_BACKWARD);
            if (rc < 0 || (*env)->ExceptionCheck(env)) break;
            avcodec_flush_buffers(video);
            if (audio) avcodec_flush_buffers(audio);
            swr_free(&d.swr);
            d.discard_before = action;
        }
        rc = av_read_frame(fmt, packet);
        if ((*env)->ExceptionCheck(env)) break;
        if (rc == AVERROR_EOF) {
            rc = decode_packet(&d, video, fmt->streams[v], NULL, frame);
            if (rc == 0 && audio) rc = decode_packet(&d, audio, fmt->streams[a], NULL, frame);
            if (!d.rendered) rc = AVERROR_INVALIDDATA;
            break;
        }
        if (rc < 0) break;
        if (packet->stream_index == v)
            rc = decode_packet(&d, video, fmt->streams[v], packet, frame);
        else if (packet->stream_index == a && audio)
            rc = decode_packet(&d, audio, fmt->streams[a], packet, frame);
        av_packet_unref(packet);
        if (rc < 0) break;
    }

done:
    if (d.window) ANativeWindow_release(d.window);
    sws_freeContext(d.sws);
    swr_free(&d.swr);
    av_free(d.sound);
    avcodec_free_context(&video);
    avcodec_free_context(&audio);
    av_frame_free(&frame);
    av_packet_free(&packet);
    avformat_close_input(&fmt);
    if (io) av_freep(&io->buffer);
    avio_context_free(&io);
    return rc;
}
