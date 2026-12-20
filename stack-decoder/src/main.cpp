// main.cpp — stack-decoder command-line interface
//
// Usage:
//   stack-decoder decode  <input.livecode>  [output.oxtstrings]
//   stack-decoder encode  <input.oxtstrings> [output.livecode]
//   stack-decoder verify  <input.livecode>   (decode -> encode -> byte-compare)
//   stack-decoder info    <input.livecode>   (quick summary)
//
// The tool is self-contained: no LiveCode engine or project dependencies.
// Builds as a single static binary on macOS (x64/arm64), Linux (x64/arm64),
// and Windows (x64).

#include "bytes.h"
#include "json.h"
#include "decoder.h"
#include "encoder.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>

using namespace oxt;

// Local JSON field helpers (mirror Encoder's private statics for read-only use).
static int64_t jInt(const Json& o, const std::string& k, int64_t d = 0) {
    const Json* v = o.find(k); return v ? v->asInt() : d;
}
static std::string jStr(const Json& o, const std::string& k, const std::string& d = "") {
    const Json* v = o.find(k); return v ? v->asString() : d;
}

static std::vector<uint8_t> readFile(const std::string& path) {
    std::ifstream f(path, std::ios::binary);
    if (!f) throw std::runtime_error("cannot open file: " + path);
    std::vector<uint8_t> data((std::istreambuf_iterator<char>(f)),
                               std::istreambuf_iterator<char>());
    return data;
}

static void writeFile(const std::string& path, const std::vector<uint8_t>& data) {
    std::ofstream f(path, std::ios::binary | std::ios::trunc);
    if (!f) throw std::runtime_error("cannot write file: " + path);
    f.write((const char*)data.data(), (std::streamsize)data.size());
    if (!f) throw std::runtime_error("write failed: " + path);
}

static void writeText(const std::string& path, const std::string& text) {
    std::ofstream f(path, std::ios::binary | std::ios::trunc);
    if (!f) throw std::runtime_error("cannot write file: " + path);
    f.write(text.data(), (std::streamsize)text.size());
    if (!f) throw std::runtime_error("write failed: " + path);
}

static std::string replaceExt(const std::string& path, const std::string& newExt) {
    size_t dot = path.find_last_of('.');
    if (dot == std::string::npos) return path + newExt;
    return path.substr(0, dot) + newExt;
}

static int cmdDecode(const std::string& in, const std::string& out) {
    std::vector<uint8_t> buffer = readFile(in);
    Json root = Decoder::decode(buffer);
    std::string json = root.dump(2);
    writeText(out, json);
    std::fprintf(stderr, "Decoded %s -> %s (%zu bytes JSON)\n",
                 in.c_str(), out.c_str(), json.size());
    return 0;
}

static int cmdEncode(const std::string& in, const std::string& out) {
    std::vector<uint8_t> text = readFile(in);
    std::string jsonStr(text.begin(), text.end());
    Json root = Json::parse(jsonStr);
    std::vector<uint8_t> binary = Encoder::encode(root);
    writeFile(out, binary);
    std::fprintf(stderr, "Encoded %s -> %s (%zu bytes binary)\n",
                 in.c_str(), out.c_str(), binary.size());
    return 0;
}

static int cmdVerify(const std::string& in) {
    std::vector<uint8_t> original = readFile(in);
    Json root = Decoder::decode(original);
    std::vector<uint8_t> reencoded = Encoder::encode(root);

    if (original.size() != reencoded.size()) {
        std::fprintf(stderr, "FAIL: size mismatch (original %zu, reencoded %zu)\n",
                     original.size(), reencoded.size());
        // Find first differing byte
        size_t n = std::min(original.size(), reencoded.size());
        for (size_t i = 0; i < n; i++) {
            if (original[i] != reencoded[i]) {
                std::fprintf(stderr, "  first diff at offset %zu: orig 0x%02x, new 0x%02x\n",
                             i, original[i], reencoded[i]);
                size_t end = std::min(n, i + 32);
                std::fprintf(stderr, "  orig: ");
                for (size_t j = i; j < end; j++) std::fprintf(stderr, "%02x ", original[j]);
                std::fprintf(stderr, "\n  new:  ");
                for (size_t j = i; j < end; j++) std::fprintf(stderr, "%02x ", reencoded[j]);
                std::fprintf(stderr, "\n");
                break;
            }
        }
        return 1;
    }
    for (size_t i = 0; i < original.size(); i++) {
        if (original[i] != reencoded[i]) {
            std::fprintf(stderr, "FAIL: byte mismatch at offset %zu (orig 0x%02x, new 0x%02x)\n",
                         i, original[i], reencoded[i]);
            return 1;
        }
    }
    std::fprintf(stderr, "OK: byte-exact round trip (%zu bytes)\n", original.size());
    return 0;
}

static int cmdInfo(const std::string& in) {
    std::vector<uint8_t> buffer = readFile(in);
    Json root = Decoder::decode(buffer);
    const Json& stack = root["stack"];
    std::printf("File:          %s\n", in.c_str());
    std::printf("Format:        %s\n", jStr(root, "format").c_str());
    std::printf("Stack version: %d\n", (int)jInt(root, "stackFileVersion", 0));
    std::printf("Stack name:    %s\n", jStr(stack, "name").c_str());
    std::printf("Stack id:      %lld\n", (long long)jInt(stack, "id", 0));
    const Json& rect = stack["rect"];
    std::printf("Rect:          %lld,%lld,%lld,%lld\n",
                (long long)jInt(rect, "x", 0), (long long)jInt(rect, "y", 0),
                (long long)jInt(rect, "width", 0), (long long)jInt(rect, "height", 0));
    const Json* cards = stack.find("cards");
    const Json* controls = stack.find("controls");
    std::printf("Cards:         %zu\n", cards ? cards->asArray().size() : 0);
    std::printf("Controls:      %zu\n", controls ? controls->asArray().size() : 0);
    const Json* subs = root.find("substacks");
    std::printf("Substacks:     %zu\n", subs ? subs->asArray().size() : 0);
    const Json* ft = stack.find("fontTable");
    std::printf("Font entries:  %zu\n", ft ? ft->asArray().size() : 0);
    int scripts = 0;
    if (stack.has("script") && !stack["script"].asString().empty()) scripts++;
    if (cards) for (const auto& c : cards->asArray())
        if (c.has("script") && !c["script"].asString().empty()) scripts++;
    if (controls) for (const auto& c : controls->asArray())
        if (c.has("script") && !c["script"].asString().empty()) scripts++;
    std::printf("Scripts:       %d\n", scripts);
    return 0;
}

static void usage() {
    std::fprintf(stderr,
        "stack-decoder — LiveCode v7000 stack <-> .oxtstrings JSON\n"
        "\n"
        "Usage:\n"
        "  stack-decoder decode  <input.livecode>  [output.oxtstrings]\n"
        "  stack-decoder encode  <input.oxtstrings> [output.livecode]\n"
        "  stack-decoder verify  <input.livecode>\n"
        "  stack-decoder info    <input.livecode>\n"
        "\n"
        "Supported input extensions: .livecode, .livecodestack, .oxtstack, .rev\n"
        "(only REVO7000-format files are supported).\n");
}

int main(int argc, char** argv) {
    if (argc < 3) { usage(); return 2; }
    std::string cmd = argv[1];
    std::string in = argv[2];
    try {
        if (cmd == "decode") {
            std::string out = argc >= 4 ? argv[3] : replaceExt(in, ".oxtstrings");
            return cmdDecode(in, out);
        } else if (cmd == "encode") {
            std::string out = argc >= 4 ? argv[3] : replaceExt(in, ".livecode");
            return cmdEncode(in, out);
        } else if (cmd == "verify") {
            return cmdVerify(in);
        } else if (cmd == "info") {
            return cmdInfo(in);
        } else {
            usage();
            return 2;
        }
    } catch (const std::exception& e) {
        std::fprintf(stderr, "Error: %s\n", e.what());
        return 1;
    }
}
