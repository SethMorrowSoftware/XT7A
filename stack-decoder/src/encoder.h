// encoder.h — .oxtstrings JSON -> LiveCode v7000 binary stack
//
// The encoder is the exact inverse of the decoder: it walks the JSON tree and
// emits bytes in the same field order the decoder read them, producing a
// REVO7000 binary stack file. Opaque base64 fields (extended-data blobs, image
// compressed data, paragraph extAttrs) are written verbatim, guaranteeing a
// byte-exact round trip for parts of the format that aren't fully re-serialized.

#ifndef STACKDECODER_ENCODER_H
#define STACKDECODER_ENCODER_H

#include "bytes.h"
#include "json.h"
#include "format.h"
#include <string>
#include <vector>

namespace oxt {

class Encoder {
public:
    // Encode a .oxtstrings JSON tree into a binary stack buffer.
    static std::vector<uint8_t> encode(const Json& root);

private:
    Encoder() {}

    void writeValueRef(ByteWriter& w, const Json& v);
    void writePropsets(ByteWriter& w, const Json& propsets);
    void writeFontTable(ByteWriter& w, const Json& table);
    void writeObject(ByteWriter& w, const Json& obj);
    void writeStack(ByteWriter& w, const Json& stack);
    void writeCard(ByteWriter& w, const Json& card);
    void writeButton(ByteWriter& w, const Json& btn);
    void writeField(ByteWriter& w, const Json& fld);
    void writeImage(ByteWriter& w, const Json& img);
    void writeGraphic(ByteWriter& w, const Json& g);
    void writeGroup(ByteWriter& w, const Json& group);
    void writeScrollbar(ByteWriter& w, const Json& sb);
    void writePlayer(ByteWriter& w, const Json& player);
    void writeAudioClip(ByteWriter& w, const Json& clip);
    void writeVideoClip(ByteWriter& w, const Json& clip);
    void writeCdata(ByteWriter& w, const Json& cdata);
    void writeParagraph(ByteWriter& w, const Json& para);
    void writeBlock(ByteWriter& w, const Json& block);

    void writeColor(ByteWriter& w, const Json& c);
    std::vector<uint8_t> b64(const std::string& s) { return base64Decode(s); }

    // Helpers to read optional fields with defaults.
    static uint32_t u32(const Json& obj, const std::string& key, uint32_t def = 0) {
        const Json* v = obj.find(key);
        return v ? (uint32_t)v->asInt() : def;
    }
    static uint16_t u16(const Json& obj, const std::string& key, uint16_t def = 0) {
        const Json* v = obj.find(key);
        return v ? (uint16_t)v->asInt() : def;
    }
    static int16_t s16(const Json& obj, const std::string& key, int16_t def = 0) {
        const Json* v = obj.find(key);
        return v ? (int16_t)v->asInt() : def;
    }
    static uint8_t u8(const Json& obj, const std::string& key, uint8_t def = 0) {
        const Json* v = obj.find(key);
        return v ? (uint8_t)v->asInt() : def;
    }
    static int8_t s8(const Json& obj, const std::string& key, int8_t def = 0) {
        const Json* v = obj.find(key);
        return v ? (int8_t)v->asInt() : def;
    }
    static std::string str(const Json& obj, const std::string& key,
                           const std::string& def = "") {
        const Json* v = obj.find(key);
        return v ? v->asString() : def;
    }
    static bool has(const Json& obj, const std::string& key) {
        return obj.find(key) != nullptr;
    }
};

} // namespace oxt

#endif // STACKDECODER_ENCODER_H
