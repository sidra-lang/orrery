// Minimal opt-in macOS AVAudioEngine host shim for Orrery (`orrery.view.audio`).
// Zero game logic or mixing policy: accepts pre-verified gain/pitch/pan events from pure Sidra.

#import <AVFoundation/AVFoundation.h>

static AVAudioEngine *gEngine = nil;
static AVAudioPlayerNode *gPlayer = nil;
static AVAudioFormat *gFormat = nil;

void orrery_audio_init(void) {
    if (gEngine != nil) return;
    gEngine = [[AVAudioEngine alloc] init];
    gPlayer = [[AVAudioPlayerNode alloc] init];
    gFormat = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000.0 channels:2];
    [gEngine attachNode:gPlayer];
    [gEngine connect:gPlayer to:gEngine.mainMixerNode format:gFormat];
    [gEngine startAndReturnError:nil];
}

void orrery_audio_set_master(double gain) {
    if (gEngine == nil) return;
    float g = (float)(gain < 0.0 ? 0.0 : (gain > 2.0 ? 2.0 : gain));
    gEngine.mainMixerNode.outputVolume = g;
}

void orrery_audio_play_tone(double freqHz, double gain, double pan, double durationSec) {
    if (gEngine == nil || gPlayer == nil || gain <= 0.0) return;
    AVAudioFrameCount frames = (AVAudioFrameCount)(48000.0 * (durationSec > 0.01 ? durationSec : 0.08));
    AVAudioPCMBuffer *buf = [[AVAudioPCMBuffer alloc] initWithPCMFormat:gFormat frameCapacity:frames];
    buf.frameLength = frames;
    float *l = buf.floatChannelData[0];
    float *r = buf.floatChannelData[1];
    float p = (float)(pan < -1.0 ? -1.0 : (pan > 1.0 ? 1.0 : pan));
    float gl = (float)gain * (1.0f - p) * 0.5f;
    float gr = (float)gain * (1.0f + p) * 0.5f;
    for (AVAudioFrameCount i = 0; i < frames; i++) {
        float env = 1.0f - ((float)i / (float)frames);
        float s = sinf((float)(2.0 * M_PI * freqHz * (double)i / 48000.0)) * env;
        l[i] = s * gl;
        r[i] = s * gr;
    }
    [gPlayer scheduleBuffer:buf completionHandler:nil];
    if (!gPlayer.playing) [gPlayer play];
}

void orrery_audio_stop_all(void) {
    if (gPlayer != nil) [gPlayer stop];
}
