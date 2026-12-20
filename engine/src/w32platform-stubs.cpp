/* Windows stubs for platform player functions not yet implemented.
   These provide no-op implementations so the engine links without
   the DirectShow player (which exists in 9.6.3 but not 7.4.1). */

#include "prefix.h"
#include "globdefs.h"
#include "platform.h"

void MCPlatformCreatePlayer(bool dontuseqt, MCPlatformPlayerRef& r_player)
{
    r_player = nil;
}

void MCPlatformPlayerRetain(MCPlatformPlayerRef player) {}
void MCPlatformPlayerRelease(MCPlatformPlayerRef player) {}

void MCPlatformAttachPlayer(MCPlatformPlayerRef player, MCPlatformWindowRef window) {}
void MCPlatformDetachPlayer(MCPlatformPlayerRef player) {}

bool MCPlatformPlayerIsPlaying(MCPlatformPlayerRef player) { return false; }

void MCPlatformStepPlayer(MCPlatformPlayerRef player, int amount) {}
void MCPlatformStartPlayer(MCPlatformPlayerRef player, double rate) {}
void MCPlatformStopPlayer(MCPlatformPlayerRef player) {}

void MCPlatformLockPlayerBitmap(MCPlatformPlayerRef player, MCImageBitmap*& r_bitmap) { r_bitmap = nil; }
void MCPlatformUnlockPlayerBitmap(MCPlatformPlayerRef player, MCImageBitmap *bitmap) {}

void MCPlatformSetPlayerProperty(MCPlatformPlayerRef player, MCPlatformPlayerProperty property, MCPlatformPropertyType type, void *value) {}
void MCPlatformGetPlayerProperty(MCPlatformPlayerRef player, MCPlatformPlayerProperty property, MCPlatformPropertyType type, void *value) {}

void MCPlatformCountPlayerTracks(MCPlatformPlayerRef player, uindex_t& r_track_count) { r_track_count = 0; }
void MCPlatformGetPlayerTrackProperty(MCPlatformPlayerRef player, uindex_t index, MCPlatformPlayerTrackProperty property, MCPlatformPropertyType type, void *value) {}
void MCPlatformSetPlayerTrackProperty(MCPlatformPlayerRef player, uindex_t index, MCPlatformPlayerTrackProperty property, MCPlatformPropertyType type, void *value) {}
bool MCPlatformFindPlayerTrackWithId(MCPlatformPlayerRef player, uint32_t id, uindex_t& r_index) { return false; }

void MCPlatformCountPlayerNodes(MCPlatformPlayerRef player, uindex_t& r_node_count) { r_node_count = 0; }
void MCPlatformGetPlayerNodeProperty(MCPlatformPlayerRef player, uindex_t index, MCPlatformPlayerNodeProperty property, MCPlatformPropertyType type, void *value) {}
void MCPlatformSetPlayerNodeProperty(MCPlatformPlayerRef player, uindex_t index, MCPlatformPlayerNodeProperty property, MCPlatformPropertyType type, void *value) {}
void MCPlatformFindPlayerNodeWithId(MCPlatformPlayerRef player, uint32_t id, uindex_t& r_index) { r_index = 0; }

void MCPlatformCountPlayerHotSpots(MCPlatformPlayerRef player, uindex_t& r_node_count) { r_node_count = 0; }
void MCPlatformGetPlayerHotSpotProperty(MCPlatformPlayerRef player, uindex_t index, MCPlatformPlayerHotSpotProperty property, MCPlatformPropertyType type, void *value) {}
void MCPlatformSetPlayerHotSpotProperty(MCPlatformPlayerRef player, uindex_t index, MCPlatformPlayerHotSpotProperty property, MCPlatformPropertyType type, void *value) {}
void MCPlatformFindPlayerHotSpotWithId(MCPlatformPlayerRef player, uint32_t id, uindex_t& r_index) { r_index = 0; }

// Sound stubs
void MCPlatformSoundCreateWithData(const void *data, size_t data_size, MCPlatformSoundRef& r_sound) { r_sound = nil; }
void MCPlatformSoundRetain(MCPlatformSoundRef sound) {}
void MCPlatformSoundRelease(MCPlatformSoundRef sound) {}
bool MCPlatformSoundIsPlaying(MCPlatformSoundRef sound) { return false; }
void MCPlatformSoundPlay(MCPlatformSoundRef sound) {}
void MCPlatformSoundPause(MCPlatformSoundRef sound) {}
void MCPlatformSoundResume(MCPlatformSoundRef sound) {}
void MCPlatformSoundStop(MCPlatformSoundRef sound) {}
void MCPlatformSoundSetProperty(MCPlatformSoundRef sound, MCPlatformSoundProperty property, MCPlatformPropertyType type, void *value) {}
void MCPlatformSoundGetProperty(MCPlatformSoundRef sound, MCPlatformSoundProperty property, MCPlatformPropertyType type, void *value) {}

// Sound recorder stubs
void MCPlatformSoundRecorderCreate(MCPlatformSoundRecorderRef& r_recorder) { r_recorder = nil; }
void MCPlatformSoundRecorderRetain(MCPlatformSoundRecorderRef recorder) {}
void MCPlatformSoundRecorderRelease(MCPlatformSoundRecorderRef recorder) {}
bool MCPlatformSoundRecorderIsRecording(MCPlatformSoundRecorderRef recorder) { return false; }
double MCPlatformSoundRecorderGetLoudness(MCPlatformSoundRecorderRef recorder) { return 0.0; }
bool MCPlatformSoundRecorderStart(MCPlatformSoundRecorderRef recorder, MCStringRef filename) { return false; }
void MCPlatformSoundRecorderStop(MCPlatformSoundRecorderRef recorder) {}
void MCPlatformSoundRecorderPause(MCPlatformSoundRecorderRef recorder) {}
void MCPlatformSoundRecorderResume(MCPlatformSoundRecorderRef recorder) {}
bool MCPlatformSoundRecorderListInputs(MCPlatformSoundRecorderRef recorder, MCPlatformSoundRecorderListInputsCallback callback, void *context) { return false; }
bool MCPlatformSoundRecorderListCompressors(MCPlatformSoundRecorderRef recorder, MCPlatformSoundRecorderListCompressorsCallback callback, void *context) { return false; }
void MCPlatformSoundRecorderGetConfiguration(MCPlatformSoundRecorderRef recorder, MCPlatformSoundRecorderConfiguration& r_config) {}
void MCPlatformSoundRecorderSetConfiguration(MCPlatformSoundRecorderRef recorder, const MCPlatformSoundRecorderConfiguration& config) {}
void MCPlatformSoundRecorderBeginConfigurationDialog(MCPlatformSoundRecorderRef recorder) {}
MCPlatformDialogResult MCPlatformSoundRecorderEndConfigurationDialog(MCPlatformSoundRecorderRef recorder) { return kMCPlatformDialogResultCancel; }

// Break wait stub
void MCPlatformBreakWait(void) {}

// Weak link stubs (Mac-only, provide no-op on Windows)
extern "C" int initialise_weak_link_QuickTime(void) { return 0; }
extern "C" int initialise_weak_link_QTKit(void) { return 0; }
extern "C" int initialise_weak_link_QuickDraw(void) { return 0; }

// Event wait stub
bool MCPlatformWaitForEvent(double duration, bool blocking) { return false; }

// System property stubs
void MCPlatformGetSystemProperty(MCPlatformSystemProperty property, MCPlatformPropertyType type, void *value) {}
void MCPlatformSetSystemProperty(MCPlatformSystemProperty property, MCPlatformPropertyType type, void *value) {}
