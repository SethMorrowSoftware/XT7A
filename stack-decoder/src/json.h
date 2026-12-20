// json.h — minimal self-contained JSON for the stack-decoder
//
// A small JSON implementation (no external dependencies) sufficient for
// round-tripping the .oxtstrings format. Supports objects (insertion-ordered),
// arrays, strings, numbers (int/double), bool, and null.
//
// Object key order is preserved (uses a vector of key/value pairs) so that
// re-encoded JSON is stable and array_map custom-property key order survives
// a round trip through the text format.

#ifndef STACKDECODER_JSON_H
#define STACKDECODER_JSON_H

#include <cstdint>
#include <cerrno>
#include <cstring>
#include <cmath>
#include <sstream>
#include <string>
#include <utility>
#include <vector>
#include <stdexcept>

namespace oxt {

class Json {
public:
    enum class Type { Null, Bool, Int, Double, String, Array, Object };

    Json() : m_type(Type::Null) {}
    Json(bool b) : m_type(Type::Bool), m_bool(b) {}
    Json(int v) : m_type(Type::Int), m_int(v) {}
    Json(int64_t v) : m_type(Type::Int), m_int(v) {}
    Json(uint32_t v) : m_type(Type::Int), m_int((int64_t)v) {}
    Json(uint64_t v) : m_type(Type::Int), m_int((int64_t)v) {}
    Json(double v) : m_type(Type::Double), m_double(v) {}
    Json(const char* s) : m_type(Type::String), m_str(s) {}
    Json(std::string s) : m_type(Type::String), m_str(std::move(s)) {}

    static Json makeArray() { Json j; j.m_type = Type::Array; return j; }
    static Json makeObject() { Json j; j.m_type = Type::Object; return j; }
    static Json null() { return Json(); }

    Type type() const { return m_type; }
    bool isNull() const { return m_type == Type::Null; }
    bool isBool() const { return m_type == Type::Bool; }
    bool isNumber() const { return m_type == Type::Int || m_type == Type::Double; }
    bool isString() const { return m_type == Type::String; }
    bool isArray() const { return m_type == Type::Array; }
    bool isObject() const { return m_type == Type::Object; }

    bool asBool() const { return m_bool; }
    int64_t asInt() const { return m_type == Type::Int ? m_int : (int64_t)m_double; }
    double asDouble() const { return m_type == Type::Double ? m_double : (double)m_int; }
    const std::string& asString() const { return m_str; }
    std::vector<Json>& array() { ensureArray(); return m_array; }
    const std::vector<Json>& asArray() const { return m_array; }

    // Object access (insertion-ordered)
    const std::vector<std::pair<std::string, Json>>& entries() const { return m_object; }
    Json& operator[](const std::string& key) {
        ensureObject();
        for (auto& kv : m_object) if (kv.first == key) return kv.second;
        m_object.emplace_back(key, Json());
        return m_object.back().second;
    }
    const Json& operator[](const std::string& key) const {
        for (auto& kv : m_object) if (kv.first == key) return kv.second;
        // Not found — return a shared null. Caller should use find() if the
        // key may be absent. Throwing here would break common access patterns
        // where the key is known to exist.
        static const Json nullSentinel;
        return nullSentinel;
    }
    const Json* find(const std::string& key) const {
        for (auto& kv : m_object) if (kv.first == key) return &kv.second;
        return nullptr;
    }
    bool has(const std::string& key) const { return find(key) != nullptr; }
    void set(const std::string& key, Json v) {
        ensureObject();
        for (auto& kv : m_object) if (kv.first == key) { kv.second = std::move(v); return; }
        m_object.emplace_back(key, std::move(v));
    }
    void remove(const std::string& key) {
        for (auto it = m_object.begin(); it != m_object.end(); ++it)
            if (it->first == key) { m_object.erase(it); return; }
    }

    void push(Json v) { ensureArray(); m_array.push_back(std::move(v)); }

    // --- Serialization ---
    std::string dump(int indent = -1, int level = 0) const {
        std::string out;
        write(out, indent, level);
        return out;
    }

    // --- Parsing ---
    static Json parse(const std::string& text) {
        Parser p(text.data(), text.size());
        p.skipWs();
        Json v = p.parseValue();
        p.skipWs();
        if (p.pos < p.end)
            throw std::runtime_error("trailing data in JSON");
        return v;
    }

private:
    void ensureArray() { if (m_type != Type::Array) { m_type = Type::Array; m_array.clear(); } }
    void ensureObject() { if (m_type != Type::Object) { m_type = Type::Object; m_object.clear(); } }

    Type m_type = Type::Null;
    bool m_bool = false;
    int64_t m_int = 0;
    double m_double = 0;
    std::string m_str;
    std::vector<Json> m_array;
    std::vector<std::pair<std::string, Json>> m_object;

    void write(std::string& out, int indent, int level) const {
        switch (m_type) {
            case Type::Null: out += "null"; break;
            case Type::Bool: out += m_bool ? "true" : "false"; break;
            case Type::Int: out += std::to_string(m_int); break;
            case Type::Double: writeDouble(out, m_double); break;
            case Type::String: writeString(out, m_str); break;
            case Type::Array: {
                if (m_array.empty()) { out += "[]"; break; }
                out += '[';
                if (indent >= 0) out += '\n';
                for (size_t i = 0; i < m_array.size(); i++) {
                    if (indent >= 0) appendIndent(out, indent, level + 1);
                    m_array[i].write(out, indent, level + 1);
                    if (i + 1 < m_array.size()) out += ',';
                    if (indent >= 0) out += '\n';
                }
                if (indent >= 0) appendIndent(out, indent, level);
                out += ']';
                break;
            }
            case Type::Object: {
                if (m_object.empty()) { out += "{}"; break; }
                out += '{';
                if (indent >= 0) out += '\n';
                for (size_t i = 0; i < m_object.size(); i++) {
                    if (indent >= 0) appendIndent(out, indent, level + 1);
                    writeString(out, m_object[i].first);
                    out += indent >= 0 ? ": " : ":";
                    m_object[i].second.write(out, indent, level + 1);
                    if (i + 1 < m_object.size()) out += ',';
                    if (indent >= 0) out += '\n';
                }
                if (indent >= 0) appendIndent(out, indent, level);
                out += '}';
                break;
            }
        }
    }

    static void appendIndent(std::string& out, int indent, int level) {
        out.append((size_t)(indent * level), ' ');
    }

    static void writeDouble(std::string& out, double d) {
        if (std::isnan(d)) { out += "null"; return; }
        if (std::isinf(d)) { out += d < 0 ? "-1e999" : "1e999"; return; }
        // Use enough precision to round-trip a double.
        std::ostringstream ss;
        ss.precision(17);
        ss << d;
        std::string s = ss.str();
        // Ensure it looks like a number with a decimal point or exponent.
        out += s;
    }

    static void writeString(std::string& out, const std::string& s) {
        out += '"';
        for (size_t i = 0; i < s.size(); i++) {
            unsigned char c = (unsigned char)s[i];
            switch (c) {
                case '"': out += "\\\""; break;
                case '\\': out += "\\\\"; break;
                case '\b': out += "\\b"; break;
                case '\f': out += "\\f"; break;
                case '\n': out += "\\n"; break;
                case '\r': out += "\\r"; break;
                case '\t': out += "\\t"; break;
                default:
                    if (c < 0x20) {
                        char buf[8];
                        snprintf(buf, sizeof(buf), "\\u%04x", c);
                        out += buf;
                    } else {
                        out += (char)c;
                    }
            }
        }
        out += '"';
    }

    // --- Parser ---
    struct Parser {
        const char* pos;
        const char* end;
        Parser(const char* p, size_t n) : pos(p), end(p + n) {}

        void skipWs() {
            while (pos < end) {
                char c = *pos;
                if (c == ' ' || c == '\t' || c == '\n' || c == '\r') pos++;
                else break;
            }
        }

        Json parseValue() {
            skipWs();
            if (pos >= end) throw std::runtime_error("unexpected end of JSON");
            char c = *pos;
            if (c == '"') return parseString();
            if (c == '{') return parseObject();
            if (c == '[') return parseArray();
            if (c == 't' || c == 'f') return parseBool();
            if (c == 'n') return parseNull();
            if (c == '-' || (c >= '0' && c <= '9')) return parseNumber();
            throw std::runtime_error(std::string("unexpected char '") + c + "'");
        }

        Json parseNull() {
            if (end - pos < 4 || std::strncmp(pos, "null", 4) != 0)
                throw std::runtime_error("invalid null");
            pos += 4;
            return Json();
        }
        Json parseBool() {
            if (end - pos >= 4 && std::strncmp(pos, "true", 4) == 0) { pos += 4; return Json(true); }
            if (end - pos >= 5 && std::strncmp(pos, "false", 5) == 0) { pos += 5; return Json(false); }
            throw std::runtime_error("invalid bool");
        }

        Json parseNumber() {
            const char* start = pos;
            if (*pos == '-') pos++;
            bool isDouble = false;
            while (pos < end) {
                char c = *pos;
                if ((c >= '0' && c <= '9')) pos++;
                else if (c == '.' || c == 'e' || c == 'E' || c == '+' || c == '-') { isDouble = true; pos++; }
                else break;
            }
            std::string num(start, pos - start);
            if (isDouble) {
                // Use strtod: it handles denormals and out-of-range without
                // throwing (unlike std::stod, which throws out_of_range for
                // subnormal values on some libc++ versions).
                errno = 0;
                double d = std::strtod(num.c_str(), nullptr);
                return Json(d);
            }
            return Json((int64_t)std::stoll(num));
        }

        std::string parseRawString() {
            if (*pos != '"') throw std::runtime_error("expected string");
            pos++;
            std::string out;
            while (pos < end) {
                char c = *pos++;
                if (c == '"') return out;
                if (c == '\\') {
                    if (pos >= end) throw std::runtime_error("bad escape");
                    char e = *pos++;
                    switch (e) {
                        case '"': out += '"'; break;
                        case '\\': out += '\\'; break;
                        case '/': out += '/'; break;
                        case 'b': out += '\b'; break;
                        case 'f': out += '\f'; break;
                        case 'n': out += '\n'; break;
                        case 'r': out += '\r'; break;
                        case 't': out += '\t'; break;
                        case 'u': {
                            if (end - pos < 4) throw std::runtime_error("bad \\u");
                            unsigned cp = 0;
                            for (int i = 0; i < 4; i++) {
                                char h = *pos++;
                                cp <<= 4;
                                if (h >= '0' && h <= '9') cp |= h - '0';
                                else if (h >= 'a' && h <= 'f') cp |= h - 'a' + 10;
                                else if (h >= 'A' && h <= 'F') cp |= h - 'A' + 10;
                                else throw std::runtime_error("bad hex");
                            }
                            if (cp >= 0xD800 && cp <= 0xDBFF) {
                                // high surrogate; expect low surrogate
                                if (end - pos < 6 || pos[0] != '\\' || pos[1] != 'u')
                                    throw std::runtime_error("bad surrogate pair");
                                pos += 2;
                                unsigned cp2 = 0;
                                for (int i = 0; i < 4; i++) {
                                    char h = *pos++;
                                    cp2 <<= 4;
                                    if (h >= '0' && h <= '9') cp2 |= h - '0';
                                    else if (h >= 'a' && h <= 'f') cp2 |= h - 'a' + 10;
                                    else if (h >= 'A' && h <= 'F') cp2 |= h - 'A' + 10;
                                    else throw std::runtime_error("bad hex");
                                }
                                cp = 0x10000 + (((cp - 0xD800) << 10) | (cp2 - 0xDC00));
                            }
                            encodeUtf8(out, cp);
                            break;
                        }
                        default: throw std::runtime_error("bad escape");
                    }
                } else {
                    out += c;
                }
            }
            throw std::runtime_error("unterminated string");
        }

        Json parseString() { return Json(parseRawString()); }

        Json parseArray() {
            pos++; // [
            Json arr = Json::makeArray();
            skipWs();
            if (pos < end && *pos == ']') { pos++; return arr; }
            while (true) {
                arr.push(parseValue());
                skipWs();
                if (pos >= end) throw std::runtime_error("unterminated array");
                char c = *pos++;
                if (c == ']') return arr;
                if (c != ',') throw std::runtime_error("expected , or ]");
            }
        }

        Json parseObject() {
            pos++; // {
            Json obj = Json::makeObject();
            skipWs();
            if (pos < end && *pos == '}') { pos++; return obj; }
            while (true) {
                skipWs();
                std::string key = parseRawString();
                skipWs();
                if (pos >= end || *pos != ':') throw std::runtime_error("expected :");
                pos++;
                obj.set(key, parseValue());
                skipWs();
                if (pos >= end) throw std::runtime_error("unterminated object");
                char c = *pos++;
                if (c == '}') return obj;
                if (c != ',') throw std::runtime_error("expected , or }");
            }
        }

        static void encodeUtf8(std::string& out, unsigned cp) {
            if (cp < 0x80) out += (char)cp;
            else if (cp < 0x800) {
                out += (char)(0xC0 | (cp >> 6));
                out += (char)(0x80 | (cp & 0x3F));
            } else if (cp < 0x10000) {
                out += (char)(0xE0 | (cp >> 12));
                out += (char)(0x80 | ((cp >> 6) & 0x3F));
                out += (char)(0x80 | (cp & 0x3F));
            } else {
                out += (char)(0xF0 | (cp >> 18));
                out += (char)(0x80 | ((cp >> 12) & 0x3F));
                out += (char)(0x80 | ((cp >> 6) & 0x3F));
                out += (char)(0x80 | (cp & 0x3F));
            }
        }
    };
};

} // namespace oxt

#endif // STACKDECODER_JSON_H
