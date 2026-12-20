// bytes.h — big-endian binary reader/writer + base64 + UTF-8 helpers
//
// The LiveCode stack file format is big-endian throughout. These classes
// provide the primitive read/write operations the decoder and encoder need.
//
// ByteReader is a read-only cursor over a buffer. ByteWriter appends to an
// internal growable buffer. Both are header-only.

#ifndef STACKDECODER_BYTES_H
#define STACKDECODER_BYTES_H

#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <string>
#include <vector>
#include <algorithm>

namespace oxt {

// ---------------------------------------------------------------------------
// ByteReader — big-endian cursor over a const buffer
// ---------------------------------------------------------------------------
class ByteReader {
public:
    ByteReader(const uint8_t* data, size_t length)
        : m_data(data), m_length(length), m_pos(0) {}

    const uint8_t* data() const { return m_data; }
    size_t size() const { return m_length; }
    size_t tell() const { return m_pos; }
    size_t remaining() const { return m_length - m_pos; }
    bool eof() const { return m_pos >= m_length; }

    void seek(size_t pos) {
        if (pos > m_length) throw std::out_of_range("seek past end");
        m_pos = pos;
    }
    void seekCur(intmax_t delta) {
        if (delta < 0 && (size_t)(-delta) > m_pos) throw std::out_of_range("seekCur before start");
        size_t np = m_pos + (size_t)delta;
        if (np > m_length) throw std::out_of_range("seekCur past end");
        m_pos = np;
    }
    // Push back one byte (undo a readU8)
    void pushBack() {
        if (m_pos == 0) throw std::out_of_range("pushBack at start");
        m_pos--;
    }
    // Peek one byte without consuming
    uint8_t peekU8() const {
        if (m_pos >= m_length) throw std::out_of_range("peekU8 eof");
        return m_data[m_pos];
    }

    uint8_t readU8() {
        if (m_pos >= m_length) throw std::out_of_range("readU8 eof");
        return m_data[m_pos++];
    }
    int8_t readS8() { return (int8_t)readU8(); }

    uint16_t readU16() {
        if (m_pos + 2 > m_length) throw std::out_of_range("readU16 eof");
        uint16_t v = (uint16_t)((m_data[m_pos] << 8) | m_data[m_pos + 1]);
        m_pos += 2;
        return v;
    }
    int16_t readS16() { return (int16_t)readU16(); }

    uint32_t readU32() {
        if (m_pos + 4 > m_length) throw std::out_of_range("readU32 eof");
        uint32_t v = ((uint32_t)m_data[m_pos] << 24) | ((uint32_t)m_data[m_pos+1] << 16) |
                     ((uint32_t)m_data[m_pos+2] << 8) | (uint32_t)m_data[m_pos+3];
        m_pos += 4;
        return v;
    }
    int32_t readS32() { return (int32_t)readU32(); }

    // 64-bit float, big-endian IEEE 754
    double readF64() {
        if (m_pos + 8 > m_length) throw std::out_of_range("readF64 eof");
        uint64_t bits = 0;
        for (int i = 0; i < 8; i++) bits = (bits << 8) | m_data[m_pos + i];
        m_pos += 8;
        double d;
        std::memcpy(&d, &bits, 8);
        return d;
    }

    // Read `count` raw bytes, returning a copy.
    std::vector<uint8_t> readBytes(size_t count) {
        if (m_pos + count > m_length) throw std::out_of_range("readBytes eof");
        std::vector<uint8_t> out(m_data + m_pos, m_data + m_pos + count);
        m_pos += count;
        return out;
    }
    // Read a view (no copy) — valid only while the underlying buffer lives.
    const uint8_t* readView(size_t count) {
        if (m_pos + count > m_length) throw std::out_of_range("readView eof");
        const uint8_t* p = m_data + m_pos;
        m_pos += count;
        return p;
    }

    // Variable-length uint: if top bit of first u16 is set, read a second u16
    // and combine as (first & 0x7fff) | (second << 15). Used by v>=7000
    // stringref length prefixes.
    uint32_t readUint2or4() {
        uint16_t first = readU16();
        if ((first & 0x8000) == 0) return first;
        uint16_t second = readU16();
        return ((uint32_t)(first & 0x7fff) | ((uint32_t)second << 15));
    }

    // MCColor: 3 x u16 (red, green, blue), each 0..65535
    struct MCColor { uint16_t red, green, blue; };
    MCColor readMCColor() {
        MCColor c;
        c.red = readU16();
        c.green = readU16();
        c.blue = readU16();
        return c;
    }

    // --- String reference readers ---

    // Legacy stringref: size-byte length + bytes + NUL terminator.
    // `length` includes the NUL. asUnicode => UTF-16BE, else native (Latin-1).
    std::string readStringrefLegacy(bool asUnicode, int size = 2) {
        uint32_t length = readLength(size);
        if (length == 0) return "";
        uint32_t dataLen = length - 1; // exclude NUL
        std::vector<uint8_t> bytes = readBytes(dataLen);
        readU8(); // skip NUL terminator
        if (asUnicode) return utf16beToString(bytes.data(), bytes.size());
        return latin1ToString(bytes.data(), bytes.size());
    }

    // New stringref (v>=7000): uint2or4 length + UTF-8 bytes (no NUL).
    std::string readStringrefNew(bool supportsUnicode, int size = 2) {
        if (!supportsUnicode) return readStringrefLegacy(false, size);
        if (size == 2) {
            uint32_t length = readUint2or4();
            if (length == 0) return "";
            std::vector<uint8_t> bytes = readBytes(length);
            return utf8ToString(bytes.data(), bytes.size());
        }
        // 4-byte length variant (used by AF_LONG_SCRIPT)
        uint32_t length = readU32();
        if (length == 0) return "";
        std::vector<uint8_t> bytes = readBytes(length);
        return utf8ToString(bytes.data(), bytes.size());
    }

    // Nameref is just a stringref.
    std::string readNamerefNew(bool supportsUnicode, int size = 2) {
        return readStringrefNew(supportsUnicode, size);
    }

    // Legacy cstring: size-byte length + bytes + NUL.
    std::string readCstringLegacy(int size = 2) {
        return readStringrefLegacy(false, size);
    }

    // Legacy UTF-8 stringref (tooltips in v5.5): size-byte length + UTF-8 + NUL.
    std::string readStringrefLegacyUtf8(int size = 2) {
        uint32_t length = readLength(size);
        if (length == 0) return "";
        std::vector<uint8_t> bytes = readBytes(length - 1);
        readU8(); // NUL
        return utf8ToString(bytes.data(), bytes.size());
    }

    // Read raw stringref bytes (no decoding) — for legacy paragraph text.
    std::vector<uint8_t> readStringrefLegacyBytes(int size, bool includesNull) {
        uint32_t length = readLength(size);
        if (length == 0) return {};
        uint32_t dataLen = includesNull ? length - 1 : length;
        std::vector<uint8_t> bytes = readBytes(dataLen);
        if (includesNull) readU8();
        return bytes;
    }

private:
    uint32_t readLength(int size) {
        switch (size) {
            case 1: return readU8();
            case 2: return readU16();
            case 4: return readU32();
            default: return readU16();
        }
    }
    static std::string latin1ToString(const uint8_t* b, size_t n) {
        return std::string((const char*)b, n);
    }
    static std::string utf8ToString(const uint8_t* b, size_t n) {
        return std::string((const char*)b, n);
    }
    static std::string utf16beToString(const uint8_t* b, size_t n) {
        std::string out;
        out.reserve(n / 2);
        for (size_t i = 0; i + 1 < n; i += 2) {
            uint16_t cp = ((uint16_t)b[i] << 8) | b[i + 1];
            // Encode cp as UTF-8
            if (cp < 0x80) out += (char)cp;
            else if (cp < 0x800) {
                out += (char)(0xC0 | (cp >> 6));
                out += (char)(0x80 | (cp & 0x3F));
            } else {
                out += (char)(0xE0 | (cp >> 12));
                out += (char)(0x80 | ((cp >> 6) & 0x3F));
                out += (char)(0x80 | (cp & 0x3F));
            }
        }
        return out;
    }

    const uint8_t* m_data;
    size_t m_length;
    size_t m_pos;
};

// ---------------------------------------------------------------------------
// ByteWriter — appends big-endian primitives to a growable buffer
// ---------------------------------------------------------------------------
class ByteWriter {
public:
    const std::vector<uint8_t>& buffer() const { return m_buf; }
    std::vector<uint8_t>& buffer() { return m_buf; }
    size_t size() const { return m_buf.size(); }

    void writeU8(uint8_t v) { m_buf.push_back(v); }
    void writeS8(int8_t v) { m_buf.push_back((uint8_t)v); }

    void writeU16(uint16_t v) {
        m_buf.push_back((uint8_t)(v >> 8));
        m_buf.push_back((uint8_t)(v & 0xFF));
    }
    void writeS16(int16_t v) { writeU16((uint16_t)v); }

    void writeU32(uint32_t v) {
        m_buf.push_back((uint8_t)(v >> 24));
        m_buf.push_back((uint8_t)(v >> 16));
        m_buf.push_back((uint8_t)(v >> 8));
        m_buf.push_back((uint8_t)(v & 0xFF));
    }
    void writeS32(int32_t v) { writeU32((uint32_t)v); }

    void writeF64(double d) {
        uint64_t bits;
        std::memcpy(&bits, &d, 8);
        for (int i = 7; i >= 0; i--) m_buf.push_back((uint8_t)((bits >> (i * 8)) & 0xFF));
    }

    void writeBytes(const uint8_t* data, size_t count) {
        m_buf.insert(m_buf.end(), data, data + count);
    }
    void writeBytes(const std::vector<uint8_t>& data) {
        m_buf.insert(m_buf.end(), data.begin(), data.end());
    }

    // Variable-length uint (inverse of readUint2or4)
    void writeUint2or4(uint32_t value) {
        // The LiveCode engine uses 16384 (0x4000) as the threshold, not
        // 0x8000. Values < 16384 fit in 14 bits (15-bit field minus the
        // top-bit marker), so they use 2 bytes; anything >= 16384 uses 4.
        if (value < 16384) {
            writeU16((uint16_t)value);
        } else {
            // Split into two u16: first gets top bit set + low 15 bits,
            // second gets the upper bits shifted by 15.
            uint16_t first = (uint16_t)(0x8000 | (value & 0x7FFF));
            uint16_t second = (uint16_t)(value >> 15);
            writeU16(first);
            writeU16(second);
        }
    }

    void writeMCColor(const ByteReader::MCColor& c) {
        writeU16(c.red);
        writeU16(c.green);
        writeU16(c.blue);
    }

    // --- String writers ---

    // New stringref (v>=7000): uint2or4 length + UTF-8 bytes (no NUL).
    void writeStringrefNew(const std::string& s) {
        writeUint2or4((uint32_t)s.size());
        writeBytes((const uint8_t*)s.data(), s.size());
    }
    void writeNamerefNew(const std::string& s) { writeStringrefNew(s); }

    // Legacy stringref: u16 length (incl NUL) + bytes + NUL.
    void writeStringrefLegacy(const std::string& s) {
        writeU16((uint16_t)(s.size() + 1));
        writeBytes((const uint8_t*)s.data(), s.size());
        writeU8(0);
    }
    void writeCstringLegacy(const std::string& s, int size = 2) {
        if (size == 1) writeU8((uint8_t)(s.size() + 1));
        else if (size == 4) writeU32((uint32_t)(s.size() + 1));
        else writeU16((uint16_t)(s.size() + 1));
        writeBytes((const uint8_t*)s.data(), s.size());
        writeU8(0);
    }

    // Patch a u32 at a previously-recorded offset (used for back-patching
    // lengths). Returns the offset to restore later.
    size_t reserveU32() {
        size_t off = m_buf.size();
        m_buf.push_back(0); m_buf.push_back(0); m_buf.push_back(0); m_buf.push_back(0);
        return off;
    }
    void patchU32(size_t off, uint32_t value) {
        m_buf[off]   = (uint8_t)(value >> 24);
        m_buf[off+1] = (uint8_t)(value >> 16);
        m_buf[off+2] = (uint8_t)(value >> 8);
        m_buf[off+3] = (uint8_t)(value & 0xFF);
    }
    void patchU16(size_t off, uint16_t value) {
        m_buf[off]   = (uint8_t)(value >> 8);
        m_buf[off+1] = (uint8_t)(value & 0xFF);
    }

private:
    std::vector<uint8_t> m_buf;
};

// ---------------------------------------------------------------------------
// base64 encode/decode
// ---------------------------------------------------------------------------
inline std::string base64Encode(const uint8_t* data, size_t length) {
    static const char* table =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    out.reserve(((length + 2) / 3) * 4);
    size_t i = 0;
    for (; i + 2 < length; i += 3) {
        uint32_t n = ((uint32_t)data[i] << 16) | ((uint32_t)data[i+1] << 8) | data[i+2];
        out += table[(n >> 18) & 0x3F];
        out += table[(n >> 12) & 0x3F];
        out += table[(n >> 6) & 0x3F];
        out += table[n & 0x3F];
    }
    if (i < length) {
        uint32_t n = (uint32_t)data[i] << 16;
        if (i + 1 < length) n |= (uint32_t)data[i+1] << 8;
        out += table[(n >> 18) & 0x3F];
        out += table[(n >> 12) & 0x3F];
        out += (i + 1 < length) ? table[(n >> 6) & 0x3F] : '=';
        out += '=';
    }
    return out;
}

inline std::string base64Encode(const std::vector<uint8_t>& data) {
    return base64Encode(data.data(), data.size());
}

inline std::vector<uint8_t> base64Decode(const std::string& s) {
    static int8_t decodeTab[256];
    static bool init = false;
    if (!init) {
        std::fill(decodeTab, decodeTab + 256, (int8_t)-1);
        const char* chars =
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        for (int i = 0; i < 64; i++) decodeTab[(unsigned char)chars[i]] = (int8_t)i;
        init = true;
    }
    std::vector<uint8_t> out;
    out.reserve((s.size() / 4) * 3);
    uint32_t accum = 0;
    int bits = 0;
    for (char c : s) {
        if (c == '=') break;
        int8_t v = decodeTab[(unsigned char)c];
        if (v < 0) continue; // skip whitespace / invalid
        accum = (accum << 6) | (uint32_t)v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out.push_back((uint8_t)((accum >> bits) & 0xFF));
        }
    }
    return out;
}

} // namespace oxt

#endif // STACKDECODER_BYTES_H
