#pragma once
#include "settings.hpp"
#include <Limelight.h>
#include <atomic>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <thread>
#include <vector>
#include <functional>
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/hwcontext.h>
#include <libavutil/imgutils.h>
#include <libavutil/pixdesc.h>
#include <libavutil/mastering_display_metadata.h>
#include <libswscale/swscale.h>
#include <opus_multistream.h>
}

class Media {
public:
    using VideoSink=std::function<void(const obs_source_frame*)>;
    using AudioSink=std::function<void(const obs_source_audio*)>;
    explicit Media(obs_source_t *source,VideoSink video={},AudioSink audio={}) : source_(source),videoSink_(std::move(video)),audioSink_(std::move(audio)) {}
    ~Media();
    void configure(const Settings &s);
    int videoSetup(int format, int width, int height, int fps);
    int videoFrame(PDECODE_UNIT unit);
    void videoCleanup();
    int audioSetup(const OPUS_MULTISTREAM_CONFIGURATION *config);
    void audioFrame(char *data, int length);
    void audioCleanup();
    // Buffer and audio offset can change while streaming without reconnecting.
    void setLive(int bufferMs, int audioOffsetMs);
    std::string statistics() const;
    static bool hasCodec(enum AVCodecID codec);
private:
    friend struct MediaTestAccess;
    static enum AVPixelFormat chooseFormat(AVCodecContext *ctx, const enum AVPixelFormat *formats);
    bool openDecoder(const AVCodec *codec, bool hardware);
    void outputFrame(AVFrame *frame);
    // Frame pacing: frames are released on this Mac's clock at a steady
    // offset from the host's capture timestamps (see media.cpp).
    struct PendingFrame { obs_source_frame frame{}; std::vector<uint8_t> data; int64_t due = 0; };
    void deliver(obs_source_frame &frame, int64_t due);
    void emitFrame(const obs_source_frame *frame);
    void startPacer();
    void stopPacer();
    void pacerLoop();
    obs_source_t *source_;
    VideoSink videoSink_;
    AudioSink audioSink_;
    Settings settings_;
    mutable std::mutex videoMutex_;
    std::mutex audioMutex_;
    AVCodecContext *decoder_ = nullptr;
    AVBufferRef *hardware_ = nullptr;
    AVFrame *frame_ = nullptr, *download_ = nullptr;
    SwsContext *scale_ = nullptr;
    enum AVPixelFormat hwFormat_ = AV_PIX_FMT_NONE;
    std::vector<uint8_t> pixels_;
    int format_ = 0, width_ = 0, height_ = 0;
    bool usedHardware_ = false;
    int64_t baseline_ = 0, lastVideo_ = 0;
    bool haveBaseline_ = false;
    std::atomic<int> bufferMs_{50}, audioOffsetMs_{0};
    std::thread pacer_;
    std::mutex paceMutex_;
    std::condition_variable paceWake_;
    std::deque<PendingFrame> pending_;
    std::vector<std::vector<uint8_t>> spare_;
    bool pacerStop_ = false;
    std::atomic<uint64_t> dropped_{0};
    uint64_t decoded_ = 0, failed_ = 0;
    OpusMSDecoder *opus_ = nullptr;
    std::vector<int16_t> pcm_;
    int sampleRate_ = 48000, channels_ = 2;
    int64_t audioEpoch_ = 0;
    uint64_t audioSamples_ = 0;
};
