// decoder.h — LiveCode v7000 binary stack -> .oxtstrings JSON
//
// The decoder reads a REVO7000 binary stack file (.livecode / .livecodestack /
// .oxtstack) and produces a faithful JSON representation. Editable fields
// (scripts, names, rects, custom properties, fonts, colors, flags) are fully
// parsed; binary or rarely-edited parts (image compressed data, the
// extended-data TLV blob, unknown object types) are preserved as base64
// "opaque" fields so the encoder can reproduce them byte-for-byte.

#ifndef STACKDECODER_DECODER_H
#define STACKDECODER_DECODER_H

#include "bytes.h"
#include "json.h"
#include "format.h"
#include <string>
#include <vector>

namespace oxt {

class Decoder {
public:
    // Decode a buffer holding a complete stack file into JSON.
    static Json decode(const std::vector<uint8_t>& buffer);

private:
    Decoder(ByteReader& r) : m_r(r), m_version(0) {}

    Json run();
    bool supportsUnicode() const { return m_version >= VER_7_0; }

    // --- Header ---
    void readHeader();

    // --- Value references (custom property values) ---
    Json readValueRef();
    void skipValueRef(); // unused but available

    // --- Propsets (OT_CUSTOM custom property sets) ---
    Json readPropsets();

    // --- Font table ---
    Json readFontTable();

    // --- Base object (MCObject::load) ---
    Json loadObject();

    // --- Type-specific loaders ---
    Json loadStack();
    Json loadCard();
    Json loadButton();
    Json loadField();
    Json loadImage();
    Json loadGraphic();
    Json loadGroup();
    Json loadScrollbar();
    Json loadPlayer();
    Json loadAudioClip();
    Json loadVideoClip();
    // Field styled text
    Json loadCdata();
    Json loadParagraph(bool isExt);
    Json loadBlock(bool isExt);

    // Unknown / unsupported object type: record the raw bytes that follow the
    // type tag as a base64 blob. `typeTag` is the tag byte already consumed.
    Json loadRawObject(uint8_t typeTag);

    // Helpers
    Json colorToJson(const ByteReader::MCColor& c);
    std::string readStringref() { return m_r.readStringrefNew(supportsUnicode()); }
    std::string readNameref() { return m_r.readNamerefNew(supportsUnicode()); }

    ByteReader& m_r;
    uint32_t m_version;
};

} // namespace oxt

#endif // STACKDECODER_DECODER_H
