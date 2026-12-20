// decoder.cpp — LiveCode v7000 binary stack -> .oxtstrings JSON
//
// See decoder.h for design notes. Field order mirrors the LiveCode Community
// 7.x engine (engine/src/object.cpp, stack.cpp, card.cpp, button.cpp,
// field.cpp, image.cpp, graphic.cpp, group.cpp) and the existing
// lcc-oxt-reader.js, restricted to the v7000 code path.

#include "decoder.h"
#include "bytes.h"
#include "format.h"
#include <sstream>
#include <stdexcept>

namespace oxt {

Json Decoder::decode(const std::vector<uint8_t>& buffer) {
    ByteReader r(buffer.data(), buffer.size());
    Decoder d(r);
    return d.run();
}

Json Decoder::run() {
    readHeader();

    Json root = Json::makeObject();
    root.set("format", "oxtstrings");
    root.set("formatVersion", 1);
    root.set("stackFileVersion", (int64_t)m_version);

    // charset (u8), type (u8), discarded cstring (2-byte length prefix)
    uint8_t charset = m_r.readU8();
    uint8_t firstType = m_r.readU8();
    m_r.readCstringLegacy(2); // obsolete stackfiles string
    if (firstType == OT_HOME) {
        m_r.readCstringLegacy(2);
        m_r.readCstringLegacy(2);
    }
    root.set("charset", (int)charset);
    root.set("saveType", (int)firstType); // OT_NOTHOME (2) for normal stacks

    // OT_STACK tag
    uint8_t tag = m_r.readU8();
    if (tag != OT_STACK && tag != OT_ENCRYPT_STACK)
        throw std::runtime_error("expected OT_STACK tag, got " + std::to_string(tag));
    if (tag == OT_ENCRYPT_STACK)
        throw std::runtime_error("encrypted stacks are not supported");

    root.set("stack", loadStack());

    // Substacks
    Json substacks = Json::makeArray();
    while (!m_r.eof()) {
        uint8_t t = m_r.readU8();
        if (t == OT_STACK || t == OT_ENCRYPT_STACK) {
            if (t == OT_ENCRYPT_STACK)
                throw std::runtime_error("encrypted substacks are not supported");
            substacks.push(loadStack());
        } else if (t == OT_END) {
            break;
        } else {
            m_r.pushBack();
            break;
        }
    }
    root.set("substacks", substacks);

    return root;
}

// --- Header ---
void Decoder::readHeader() {
    if (m_r.remaining() < 8)
        throw std::runtime_error("file too small to be a stack");
    // Peek the first 8 bytes (don't consume yet — consume after validating).
    const uint8_t* base = m_r.data();
    char hdr[9];
    std::memcpy(hdr, base, 8);
    hdr[8] = 0;
    m_r.seekCur(8); // consume the 8-byte header

    if (std::memcmp(hdr, "REVO", 4) == 0) {
        // Parse 4-char version after "REVO"
        uint32_t version = 0;
        for (int i = 4; i < 8; i++) {
            version *= 10;
            char c = hdr[i];
            if (c >= '0' && c <= '9') version += c - '0';
            else if (c >= 'A' && c <= 'Z') version += c - 'A' + 10;
            else if (c >= 'a' && c <= 'z') version += c - 'a' + 36;
            else throw std::runtime_error("invalid version char in header");
        }
        m_version = version;
        if (m_version != SUPPORTED_VERSION)
            throw std::runtime_error("unsupported stack file version " +
                std::to_string(m_version) + " (only REVO7000 is supported)");
        return;
    }

    // MetaCard 255-byte header — not supported in this v7000-only tool.
    throw std::runtime_error("not a REVO7000 stack file (legacy MetaCard headers are unsupported)");
}

// --- Value reference ---
Json Decoder::readValueRef() {
    uint8_t type = m_r.readU8();
    Json v = Json::makeObject();
    v.set("vr", (int)type);
    switch (type) {
        case VR_NULL:
        case VR_BOOLEAN_FALSE:
        case VR_BOOLEAN_TRUE:
        case VR_NAME_EMPTY:
        case VR_STRING_EMPTY:
        case VR_DATA_EMPTY:
        case VR_ARRAY_EMPTY:
        case VR_LIST_EMPTY:
            return v;
        case VR_NUMBER_INTEGER:
            v.set("value", (int64_t)m_r.readS32());
            return v;
        case VR_NUMBER_DOUBLE:
            v.set("value", m_r.readF64());
            return v;
        case VR_NAME_ANY:
            v.set("value", m_r.readNamerefNew(true));
            return v;
        case VR_STRING_ANY:
            v.set("value", m_r.readStringrefNew(true));
            return v;
        case VR_DATA_ANY: {
            uint32_t len = m_r.readU32();
            std::vector<uint8_t> bytes = m_r.readBytes(len);
            v.set("value", base64Encode(bytes));
            return v;
        }
        case VR_ARRAY_SEQUENCE:
        case VR_LIST_ANY: {
            uint32_t len = m_r.readU32();
            Json arr = Json::makeArray();
            for (uint32_t i = 0; i < len; i++) arr.push(readValueRef());
            v.set("value", arr);
            return v;
        }
        case VR_ARRAY_MAP: {
            uint32_t len = m_r.readU32();
            Json map = Json::makeObject();
            for (uint32_t i = 0; i < len; i++) {
                std::string key = m_r.readNamerefNew(true);
                map.set(key, readValueRef());
            }
            v.set("value", map);
            return v;
        }
        default:
            throw std::runtime_error("unknown valueref type " + std::to_string(type));
    }
}

// --- Propsets (sequence of OT_CUSTOM tags) ---
Json Decoder::readPropsets() {
    Json propsets = Json::makeObject();
    while (true) {
        uint8_t type = m_r.readU8();
        if (type == OT_CUSTOM) {
            std::string setName = m_r.readNamerefNew(supportsUnicode());
            Json value = readValueRef();
            propsets.set(setName, value);
        } else {
            m_r.pushBack();
            break;
        }
    }
    return propsets;
}

// --- Font table ---
Json Decoder::readFontTable() {
    uint16_t count = m_r.readU16();
    Json table = Json::makeArray();
    for (uint16_t i = 0; i < count; i++) {
        Json entry = Json::makeObject();
        entry.set("textSize", (int)m_r.readU16());
        entry.set("textStyle", (int)m_r.readU16());
        entry.set("textFont", m_r.readStringrefNew(supportsUnicode()));
        table.push(entry);
    }
    return table;
}

Json Decoder::colorToJson(const ByteReader::MCColor& c) {
    Json j = Json::makeObject();
    j.set("red", (int)c.red);
    j.set("green", (int)c.green);
    j.set("blue", (int)c.blue);
    return j;
}

// --- Base object (MCObject::load) ---
Json Decoder::loadObject() {
    Json obj = Json::makeObject();

    obj.set("id", (int64_t)m_r.readU32());
    obj.set("name", m_r.readNamerefNew(supportsUnicode()));
    obj.set("flags", (int64_t)(uint64_t)m_r.readU32());

    // Font record (F_FONT). v7000 always uses the font-index form.
    if (true) {} // no-op to keep structure clear
    Json flags = obj["flags"];
    uint32_t flagsVal = (uint32_t)flags.asInt();
    if (flagsVal & F_FONT) {
        // v > VER_1_3 => font index + height
        obj.set("fontIndex", (int)m_r.readU16());
        obj.set("fontHeight", (int)m_r.readU16());
    }

    // Script (F_SCRIPT)
    if (flagsVal & F_SCRIPT) {
        obj.set("script", m_r.readStringrefNew(supportsUnicode()));
    }

    // dflags (u16)
    obj.set("dflags", (int)m_r.readU16());

    // ncolors (u16) + colors
    uint16_t ncolors = m_r.readU16();
    obj.set("ncolors", (int)ncolors);
    if (ncolors > 0) {
        Json colors = Json::makeArray();
        for (uint16_t i = 0; i < ncolors; i++) {
            Json entry = Json::makeObject();
            entry.set("color", colorToJson(m_r.readMCColor()));
            entry.set("colorname", m_r.readStringrefNew(supportsUnicode()));
            colors.push(entry);
        }
        obj.set("colors", colors);
    }

    // npatterns (u16) — upper 12 bits are addflags
    uint16_t npatternsRaw = m_r.readU16();
    uint16_t addflags = npatternsRaw & 0xFFF0;
    uint16_t npatterns = npatternsRaw & 0x0F;
    obj.set("addflags", (int)addflags);
    if (npatterns > 0) {
        Json patterns = Json::makeArray();
        for (uint16_t i = 0; i < npatterns; i++)
            patterns.push((int64_t)(uint64_t)m_r.readU32());
        obj.set("patterns", patterns);
    }

    // rect (4 x s16/u16)
    Json rect = Json::makeObject();
    rect.set("x", (int)m_r.readS16());
    rect.set("y", (int)m_r.readS16());
    rect.set("width", (int)m_r.readU16());
    rect.set("height", (int)m_r.readU16());
    obj.set("rect", rect);

    // v < 7000 unnamed propset via AF_CUSTOM_PROPS — not present in v7000.

    if (addflags & AF_BORDER_WIDTH) obj.set("borderWidth", (int)m_r.readU8());
    if (addflags & AF_SHADOW_OFFSET) obj.set("shadowOffset", (int)m_r.readS8());
    if (addflags & AF_TOOL_TIP)
        obj.set("tooltip", m_r.readStringrefNew(true)); // v>=7000
    if (addflags & AF_ALT_ID) obj.set("altId", (int)m_r.readU16());
    if (addflags & AF_INK) obj.set("ink", (int)m_r.readU8());
    // AF_CANT_SELECT / AF_NO_FOCUS_BORDER are flag bits only, no data.

    // Extended data (AF_EXTENDED) — preserve as base64 blob for byte-exact
    // round-trip. The blob is `length` bytes read from the main stream and
    // contains the TLV extended property record (parent script, bitmap
    // effects, layer mode, font flags).
    if (addflags & AF_EXTENDED) {
        uint32_t length = m_r.readU32();
        std::vector<uint8_t> blob = m_r.readBytes(length);
        Json ext = Json::makeObject();
        ext.set("length", (int64_t)length);
        ext.set("data", base64Encode(blob));
        obj.set("extendedData", ext);
    } else if (addflags & AF_LONG_SCRIPT) {
        // Alternative: a 4-byte-length stringref script.
        obj.set("script", m_r.readStringrefNew(supportsUnicode(), 4));
    }

    if (addflags & AF_BLEND_LEVEL)
        obj.set("blendlevel", (int)m_r.readU8());

    // Restrictions byte (v >= 2.7) — discarded but must be consumed.
    if (m_version >= VER_2_7) {
        obj.set("_restrictions", (int)m_r.readU8());
    }

    return obj;
}

// --- Stack ---
Json Decoder::loadStack() {
    Json stack = loadObject();
    uint32_t flagsVal = (uint32_t)stack["flags"].asInt();

    // reserved u32
    m_r.readU32();
    // iconid
    stack.set("iconid", (int64_t)(uint64_t)m_r.readU32());

    // Title (F_TITLE)
    if (flagsVal & F_TITLE)
        stack.set("title", m_r.readStringrefNew(true));

    // Decorations (F_DECORATIONS)
    if (flagsVal & F_DECORATIONS) {
        uint16_t decorations = m_r.readU16();
        stack.set("decorations", (int)decorations);
        if (!(decorations & WD_WDEF) && (decorations & WD_SHAPE))
            stack.set("windowshapeid", (int64_t)(uint64_t)m_r.readU32());
    }

    // Resizable bounds (F_RESIZABLE)
    if (flagsVal & F_RESIZABLE) {
        Json rb = Json::makeObject();
        rb.set("minwidth", (int)m_r.readU16());
        rb.set("minheight", (int)m_r.readU16());
        rb.set("maxwidth", (int)m_r.readU16());
        rb.set("maxheight", (int)m_r.readU16());
        stack.set("resizableBounds", rb);
    }

    // externalfiles (stringref)
    stack.set("externalfiles", m_r.readStringrefNew(supportsUnicode()));

    // Font table (v > 1.3)
    stack.set("fontTable", readFontTable());

    // Stack files (F_STACK_FILES)
    if (flagsVal & F_STACK_FILES)
        stack.set("stackfiles", m_r.readStringrefNew(supportsUnicode()));

    // Menu bar (F_MENU_BAR)
    if (flagsVal & F_MENU_BAR)
        stack.set("menubar", m_r.readNamerefNew(supportsUnicode()));

    // Link attributes (F_LINK_ATTS)
    if (flagsVal & F_LINK_ATTS) {
        Json la = Json::makeObject();
        la.set("linkColor", colorToJson(m_r.readMCColor()));
        la.set("linkColorName", m_r.readStringrefNew(supportsUnicode()));
        la.set("hiliteColor", colorToJson(m_r.readMCColor()));
        la.set("hiliteColorName", m_r.readStringrefNew(supportsUnicode()));
        la.set("visitedColor", colorToJson(m_r.readMCColor()));
        la.set("visitedColorName", m_r.readStringrefNew(supportsUnicode()));
        la.set("underline", (int)m_r.readU8());
        stack.set("linkAtts", la);
    }

    // Propsets
    stack.set("customProperties", readPropsets());

    // Cards and controls loop
    Json cards = Json::makeArray();
    Json controls = Json::makeArray();
    while (true) {
        uint8_t type = m_r.readU8();
        switch (type) {
            case OT_CARD:    cards.push(loadCard()); break;
            case OT_GROUP:   controls.push(loadGroup()); break;
            case OT_BUTTON:  controls.push(loadButton()); break;
            case OT_FIELD:   controls.push(loadField()); break;
            case OT_IMAGE:   controls.push(loadImage()); break;
            case OT_SCROLLBAR: controls.push(loadScrollbar()); break;
            case OT_GRAPHIC: controls.push(loadGraphic()); break;
            case OT_PLAYER:   controls.push(loadPlayer()); break;
            case OT_AUDIO_CLIP: controls.push(loadAudioClip()); break;
            case OT_VIDEO_CLIP: controls.push(loadVideoClip()); break;
            case OT_CUSTOM: {
                // Stack-level custom propset in the control loop
                std::string setName = m_r.readNamerefNew(supportsUnicode());
                Json value = readValueRef();
                stack["customProperties"].set(setName, value);
                break;
            }
            case OT_COLORS:
            case OT_MAGNIFY: {
                // MCColors and MCMagnify: just MCObject::load (+ propsets for
                // MCColors; MCMagnify has no propsets but reading them is
                // harmless — the engine's loadpropsets returns immediately
                // if the next byte isn't OT_CUSTOM).
                Json obj = loadObject();
                obj.set("type", type == OT_COLORS ? "colors" : "magnify");
                obj.set("customProperties", readPropsets());
                controls.push(obj);
                break;
            }
            case OT_MCEPS:
                throw std::runtime_error("unsupported object type " +
                    std::to_string(type) + " at offset " +
                    std::to_string(m_r.tell() - 1) +
                    " — parser not yet implemented for this type");
            default:
                m_r.pushBack();
                stack.set("cards", cards);
                stack.set("controls", controls);
                return stack;
        }
    }
}

// --- Card ---
Json Decoder::loadCard() {
    Json card = loadObject();
    card.set("type", "card");
    card.set("customProperties", readPropsets());

    // OT_PTR list (object IDs referenced by this card)
    Json objptrs = Json::makeArray();
    while (true) {
        uint8_t type = m_r.readU8();
        if (type == OT_PTR) {
            objptrs.push((int64_t)(uint64_t)m_r.readU32());
        } else {
            m_r.pushBack();
            break;
        }
    }
    card.set("objptrs", objptrs);
    return card;
}

// --- Button ---
Json Decoder::loadButton() {
    Json btn = loadObject();
    btn.set("type", "button");
    uint32_t flagsVal = (uint32_t)btn["flags"].asInt();

    // Icons — v > 2.3 uses the F_HAS_ICONS array (5 icons: armed..dragged)
    if (flagsVal & F_HAS_ICONS) {
        Json icons = Json::makeArray();
        for (int i = 1; i < 6; i++) icons.push((int64_t)(uint64_t)m_r.readU32());
        btn.set("icons", icons);
    }

    if (flagsVal & F_LABEL)
        btn.set("label", m_r.readStringrefNew(true));
    if (flagsVal & F_LABEL_WIDTH)
        btn.set("labelwidth", (int)m_r.readU16());

    if (!(flagsVal & F_NO_MARGINS)) {
        Json m = Json::makeObject();
        m.set("left", (int)m_r.readS16());
        m.set("right", (int)m_r.readS16());
        m.set("top", (int)m_r.readS16());
        m.set("bottom", (int)m_r.readS16());
        btn.set("margins", m);
    }

    btn.set("menuname", m_r.readNamerefNew(supportsUnicode()));
    if (flagsVal & F_MENU_STRING)
        btn.set("menustring", m_r.readStringrefNew(true));

    uint8_t mb = m_r.readU8();
    btn.set("family", (int)(mb >> 4));
    btn.set("menubutton", (int)(mb & 0x0F));
    btn.set("menumode", (int)m_r.readU8());

    if ((btn["menumode"].asInt() == WM_OPTION ||
         btn["menumode"].asInt() == WM_TOP_LEVEL) &&
        (!btn["menuname"].asString().empty() || (flagsVal & F_MENU_STRING))) {
        btn.set("menuhistory", (int)m_r.readU16());
    }

    if (flagsVal & F_MENU_LINES)
        btn.set("menulines", (int)m_r.readU16());

    btn.set("acceltext", m_r.readStringrefNew(true));
    btn.set("accelkey", (int)m_r.readU16());
    btn.set("accelmods", (int)m_r.readU8());
    btn.set("mnemonic", (int)m_r.readU8());

    btn.set("customProperties", readPropsets());

    // OT_BDATA entries
    Json bdata = Json::makeArray();
    while (true) {
        uint8_t type = m_r.readU8();
        if (type == OT_BDATA) {
            Json entry = Json::makeObject();
            entry.set("id", (int64_t)(uint64_t)m_r.readU32());
            entry.set("set", (int)m_r.readU8());
            bdata.push(entry);
        } else {
            m_r.pushBack();
            break;
        }
    }
    btn.set("buttonData", bdata);
    return btn;
}

// --- Field ---
Json Decoder::loadField() {
    Json fld = loadObject();
    fld.set("type", "field");

    Json m = Json::makeObject();
    m.set("left", (int)m_r.readS16());
    m.set("right", (int)m_r.readS16());
    m.set("top", (int)m_r.readS16());
    m.set("bottom", (int)m_r.readS16());
    fld.set("margins", m);
    fld.set("indent", (int)m_r.readS16());

    uint32_t flagsVal = (uint32_t)fld["flags"].asInt();
    if (flagsVal & F_TABS) {
        uint16_t ntabs = m_r.readU16();
        Json tabs = Json::makeArray();
        for (uint16_t i = 0; i < ntabs; i++) tabs.push((int)m_r.readU16());
        fld.set("tabs", tabs);
    }

    fld.set("customProperties", readPropsets());

    // OT_FDATA / OT_SCROLLBAR entries
    Json fdata = Json::makeArray();
    while (true) {
        uint8_t type = m_r.readU8();
        if (type == OT_FDATA) {
            fdata.push(loadCdata());
        } else if (type == OT_SCROLLBAR) {
            // Embedded scrollbar — parse and attach
            Json sb = loadScrollbar();
            // Store as a side entry; preserve for re-encode
            Json wrap = Json::makeObject();
            wrap.set("kind", "scrollbar");
            wrap.set("scrollbar", sb);
            fdata.push(wrap);
        } else {
            m_r.pushBack();
            break;
        }
    }
    fld.set("fdata", fdata);
    return fld;
}

// --- Field cdata (styled text) ---
Json Decoder::loadCdata() {
    Json cdata = Json::makeObject();
    uint32_t id = m_r.readU32();
    cdata.set("id", (int64_t)(uint64_t)id);

    if (id & COMPACT_PARAGRAPHS) {
        // Compact: single legacy cstring (1-byte length)
        cdata.set("compactText", m_r.readCstringLegacy(1));
        cdata.set("compact", true);
        return cdata;
    }

    cdata.set("compact", false);
    Json paragraphs = Json::makeArray();
    while (true) {
        uint8_t type = m_r.readU8();
        if (type == OT_PARAGRAPH || type == OT_PARAGRAPH_EXT) {
            paragraphs.push(loadParagraph(type == OT_PARAGRAPH_EXT));
        } else {
            m_r.pushBack();
            break;
        }
    }
    cdata.set("paragraphs", paragraphs);
    return cdata;
}

Json Decoder::loadParagraph(bool isExt) {
    Json para = Json::makeObject();
    para.set("isExt", isExt);

    // v>=7000: stringref (UTF-8) text
    para.set("text", m_r.readStringrefNew(true));

    // Extended attrs
    if (isExt) {
        uint32_t size = m_r.readUint2or4();
        std::vector<uint8_t> attrs = m_r.readBytes(size);
        para.set("extAttrs", base64Encode(attrs));
    }

    Json blocks = Json::makeArray();
    while (true) {
        uint8_t type = m_r.readU8();
        if (type == OT_BLOCK || type == OT_BLOCK_EXT) {
            blocks.push(loadBlock(type == OT_BLOCK_EXT));
        } else {
            m_r.pushBack();
            break;
        }
    }
    para.set("blocks", blocks);
    return para;
}

Json Decoder::loadBlock(bool isExt) {
    Json block = Json::makeObject();
    block.set("isExt", isExt);

    // Extended block: the attr section is length-prefixed. We capture it as a
    // verbatim base64 blob for byte-exact round-trip (the attr layout is
    // intricate and rarely edited). index/size follow the attr section.
    if (isExt) {
        uint32_t size = m_r.readUint2or4();
        std::vector<uint8_t> attrs = m_r.readBytes(size);
        block.set("extAttrs", base64Encode(attrs));
        // index and size (v7000 < 8.1 => u16)
        block.set("index", (int)m_r.readU16());
        block.set("size", (int)m_r.readU16());
        return block;
    }

    // Non-extended block: inline attr fields, then index/size.
    uint32_t flags = m_r.readU32();
    block.set("flags", (int64_t)(uint64_t)flags);

    if (flags & F_FONT) {
        // v > 1.3 => font index only
        block.set("fontIndex", (int)m_r.readU16());
    }
    if (flags & F_HAS_COLOR) {
        block.set("color", colorToJson(m_r.readMCColor()));
        if (flags & F_HAS_COLOR_NAME)
            m_r.readCstringLegacy(2); // color name (legacy) — discard
    }
    if (flags & F_HAS_BACK_COLOR) {
        block.set("backColor", colorToJson(m_r.readMCColor()));
        if (m_version < VER_2_0 || (flags & F_HAS_BACK_COLOR_NAME))
            m_r.readCstringLegacy(2);
    }
    if (flags & F_HAS_SHIFT)
        block.set("shift", (int)m_r.readS16());
    if (flags & F_HAS_LINK)
        block.set("linktext", m_r.readStringrefNew(true));
    if (flags & F_HAS_IMAGE)
        block.set("imagesource", m_r.readStringrefNew(true));
    if (flags & F_HAS_METADATA)
        block.set("metadata", m_r.readStringrefNew(true));

    // index and size (byte offsets into paragraph text)
    if (m_version >= VER_8_1) {
        block.set("index", (int64_t)(uint64_t)m_r.readU32());
        block.set("size", (int64_t)(uint64_t)m_r.readU32());
    } else {
        block.set("index", (int)m_r.readU16());
        block.set("size", (int)m_r.readU16());
    }
    return block;
}

// --- Image ---
Json Decoder::loadImage() {
    Json img = loadObject();
    img.set("type", "image");
    uint32_t flagsVal = (uint32_t)img["flags"].asInt();

    if (flagsVal & F_HAS_FILENAME) {
        img.set("filename", m_r.readStringrefNew(supportsUnicode()));
    } else if (img["ncolors"].asInt() != 0 || (flagsVal & F_COMPRESSION) || (flagsVal & F_TRUE_COLOR)) {
        // Compressed bitmap data
        Json comp = Json::makeObject();
        comp.set("compression", (int64_t)(uint64_t)(flagsVal & F_COMPRESSION));

        int ncolors = img["ncolors"].asInt();
        if (ncolors > (int)MAX_PLANES || (flagsVal & F_COMPRESSION) || (flagsVal & F_TRUE_COLOR)) {
            // Single compressed data block
            if (flagsVal & F_REPEAT_COUNT)
                comp.set("repeatcount", (int)m_r.readS16());
            uint32_t size = m_r.readU32();
            comp.set("size", (int64_t)size);
            comp.set("data", base64Encode(m_r.readBytes(size)));
        } else {
            // Per-plane data (RLE with <= 16 colors)
            comp.set("color_count", ncolors);
            Json planeSizes = Json::makeArray();
            Json planes = Json::makeArray();
            for (int i = 0; i < ncolors; i++) {
                uint32_t planeSize = m_r.readU32();
                planeSizes.push((int64_t)planeSize);
                if (planeSize != 0)
                    planes.push(base64Encode(m_r.readBytes(planeSize)));
                else
                    planes.push(Json()); // null
            }
            comp.set("planeSizes", planeSizes);
            comp.set("planes", planes);
        }

        // mask
        uint32_t maskSize = m_r.readU32();
        comp.set("maskSize", (int64_t)maskSize);
        if (maskSize > 0)
            comp.set("mask", base64Encode(m_r.readBytes(maskSize)));

        if (flagsVal & F_SAVE_SIZE) {
            comp.set("width", (int)m_r.readU16());
            comp.set("height", (int)m_r.readU16());
        }
        img.set("compressed", comp);
    }

    // xhot/yhot/angle are always read, even for F_HAS_FILENAME images
    // (engine image.cpp MCImage::load reads them unconditionally).
    img.set("xhot", (int)m_r.readS16());
    img.set("yhot", (int)m_r.readS16());
    if (flagsVal & F_ANGLE)
        img.set("angle", (int)m_r.readU16());

    img.set("customProperties", readPropsets());
    return img;
}

// --- Graphic ---
Json Decoder::loadGraphic() {
    Json g = loadObject();
    g.set("type", "graphic");
    uint32_t flagsVal = (uint32_t)g["flags"].asInt();

    g.set("angle", (int)m_r.readU16());
    g.set("linesize", (int)m_r.readU16());

    uint32_t style = flagsVal & F_STYLE;
    switch (style) {
        case F_G_RECTANGLE:
            break;
        case F_ROUNDRECT:
            g.set("roundradius", (int)m_r.readU16());
            break;
        case F_REGULAR:
            g.set("nsides", (int)m_r.readU16());
            break;
        case F_OVAL:
            g.set("startangle", (int)m_r.readU16());
            g.set("arcangle", (int)m_r.readU16());
            break;
        case F_POLYGON:
            g.set("markerlsize", (int)m_r.readU16());
            g.set("nmarkerpoints", (int)m_r.readU16());
            if (g["nmarkerpoints"].asInt() > 0) {
                Json pts = Json::makeArray();
                for (int i = 0; i < g["nmarkerpoints"].asInt(); i++) {
                    Json p = Json::makeObject();
                    p.set("x", (int)m_r.readS16());
                    p.set("y", (int)m_r.readS16());
                    pts.push(p);
                }
                g.set("markerpoints", pts);
            }
            // fall through to line/curve
            [[fallthrough]];
        case F_LINE:
        case F_CURVE: {
            g.set("arrowsize", (int)m_r.readU16());
            uint16_t nrealpoints = m_r.readU16();
            g.set("nrealpoints", (int)nrealpoints);
            if (nrealpoints > 0) {
                Json pts = Json::makeArray();
                for (uint16_t i = 0; i < nrealpoints; i++) {
                    Json p = Json::makeObject();
                    p.set("x", (int)m_r.readS16());
                    p.set("y", (int)m_r.readS16());
                    pts.push(p);
                }
                g.set("realpoints", pts);
            }
            break;
        }
    }

    // Dashes (v < 1.4 or F_DASHES)
    if ((m_version < VER_1_4) || (flagsVal & F_DASHES)) {
        uint16_t ndashes = m_r.readU16();
        g.set("ndashes", (int)ndashes);
        if (ndashes > 0) {
            Json dashes = Json::makeArray();
            for (uint16_t i = 0; i < ndashes; i++) dashes.push((int)m_r.readU8());
            g.set("dashes", dashes);
        }
    }

    if (flagsVal & F_G_LABEL)
        g.set("label", m_r.readStringrefNew(true));

    g.set("customProperties", readPropsets());
    return g;
}

// --- Group ---
Json Decoder::loadGroup() {
    Json group = loadObject();
    group.set("type", "group");
    uint32_t flagsVal = (uint32_t)group["flags"].asInt();

    if (flagsVal & F_LABEL)
        group.set("label", m_r.readStringrefNew(true));
    if (flagsVal & F_MARGINS) {
        Json m = Json::makeObject();
        m.set("left", (int)m_r.readS16());
        m.set("right", (int)m_r.readS16());
        m.set("top", (int)m_r.readS16());
        m.set("bottom", (int)m_r.readS16());
        group.set("margins", m);
    }
    if (flagsVal & F_BOUNDING_RECT) {
        Json br = Json::makeObject();
        br.set("x", (int)m_r.readS16());
        br.set("y", (int)m_r.readS16());
        br.set("width", (int)m_r.readU16());
        br.set("height", (int)m_r.readU16());
        group.set("minRect", br);
    }

    group.set("customProperties", readPropsets());

    // Nested controls
    Json controls = Json::makeArray();
    while (true) {
        uint8_t type = m_r.readU8();
        switch (type) {
            case OT_GROUP:    controls.push(loadGroup()); break;
            case OT_BUTTON:   controls.push(loadButton()); break;
            case OT_FIELD:    controls.push(loadField()); break;
            case OT_IMAGE:    controls.push(loadImage()); break;
            case OT_SCROLLBAR: controls.push(loadScrollbar()); break;
            case OT_GRAPHIC:  controls.push(loadGraphic()); break;
            case OT_PLAYER:   controls.push(loadPlayer()); break;
            case OT_COLORS:
            case OT_MAGNIFY: {
                Json obj = loadObject();
                obj.set("type", type == OT_COLORS ? "colors" : "magnify");
                obj.set("customProperties", readPropsets());
                controls.push(obj);
                break;
            }
            case OT_AUDIO_CLIP: controls.push(loadAudioClip()); break;
            case OT_VIDEO_CLIP: controls.push(loadVideoClip()); break;
            case OT_MCEPS:
                throw std::runtime_error("unsupported object type " +
                    std::to_string(type) + " at offset " +
                    std::to_string(m_r.tell() - 1) + " (inside group)");
            case OT_GROUPEND:
                group.set("controls", controls);
                return group;
            default:
                m_r.pushBack();
                group.set("controls", controls);
                return group;
        }
    }
}

// --- Scrollbar ---
Json Decoder::loadScrollbar() {
    Json sb = loadObject();
    sb.set("type", "scrollbar");
    uint32_t flagsVal = (uint32_t)sb["flags"].asInt();

    if (flagsVal & F_SAVE_ATTS) {
        sb.set("thumbpos", (int)m_r.readU16());
        sb.set("thumbsize", (int)m_r.readU16());
        sb.set("lineinc", (int)m_r.readU16());
        sb.set("pageinc", (int)m_r.readU16());
        if (flagsVal & F_HAS_VALUES) {
            sb.set("startstring", m_r.readStringrefNew(supportsUnicode()));
            sb.set("endstring", m_r.readStringrefNew(supportsUnicode()));
            sb.set("nffw", (int)m_r.readU16());
            sb.set("nftrailing", (int)m_r.readU16());
            sb.set("nfforce", (int)m_r.readU16());
        }
    }

    sb.set("customProperties", readPropsets());
    return sb;
}

// --- Player ---
// MCPlayer::load (player-legacy.cpp / player-platform.cpp — identical format):
//   MCObject::load, filename (stringref), starttime (u32), endtime (u32),
//   rate (int32, stored as rate / 10.0 * MAXINT4), userCallbackStr (stringref),
//   loadpropsets.
Json Decoder::loadPlayer() {
    Json player = loadObject();
    player.set("type", "player");

    player.set("filename", m_r.readStringrefNew(supportsUnicode()));
    player.set("starttime", (int64_t)(uint64_t)m_r.readU32());
    player.set("endtime", (int64_t)(uint64_t)m_r.readU32());
    // rate is stored as int32 = rate / 10.0 * MAXINT4
    int32_t storedRate = m_r.readS32();
    player.set("rateRaw", (int64_t)storedRate);
    player.set("userCallback", m_r.readStringrefNew(supportsUnicode()));

    player.set("customProperties", readPropsets());
    return player;
}

// --- Audio clip ---
// MCAudioClip::load (aclip.cpp): MCObject::load, u32 size + sample bytes,
// u16 format (AF_SLINEAR=0/AF_MULAW=1/AF_ULINEAR=2), u16 nchannels, u16 swidth
// (bytes per sample), u16 rate, u16 loudness if F_LOUDNESS, then propsets.
// The raw sample data is preserved as a base64 opaque field.
Json Decoder::loadAudioClip() {
    Json clip = loadObject();
    clip.set("type", "audioclip");
    uint32_t flagsVal = (uint32_t)clip["flags"].asInt();

    uint32_t size = m_r.readU32();
    clip.set("size", (int64_t)size);
    if (size != 0)
        clip.set("samples", base64Encode(m_r.readBytes(size)));

    clip.set("sampleFormat", (int)m_r.readU16());
    clip.set("nchannels", (int)m_r.readU16());
    clip.set("swidth", (int)m_r.readU16());
    clip.set("rate", (int)m_r.readU16());
    if (flagsVal & F_LOUDNESS)
        clip.set("loudness", (int)m_r.readU16());

    clip.set("customProperties", readPropsets());
    return clip;
}

// --- Video clip ---
// MCVideoClip::load (vclip.cpp): MCObject::load, u32 size + frame bytes
// (embedded QuickTime movie data), u16 framerate if F_FRAME_RATE,
// s32 scale if F_SCALE_FACTOR, then propsets.
// The frame data is preserved as a base64 opaque field.
Json Decoder::loadVideoClip() {
    Json clip = loadObject();
    clip.set("type", "videoclip");
    uint32_t flagsVal = (uint32_t)clip["flags"].asInt();

    uint32_t size = m_r.readU32();
    clip.set("size", (int64_t)size);
    if (size != 0)
        clip.set("frames", base64Encode(m_r.readBytes(size)));

    if (flagsVal & F_FRAME_RATE)
        clip.set("framerate", (int)m_r.readU16());
    if (flagsVal & F_SCALE_FACTOR)
        clip.set("scaleRaw", (int64_t)m_r.readS32());

    clip.set("customProperties", readPropsets());
    return clip;
}

} // namespace oxt
