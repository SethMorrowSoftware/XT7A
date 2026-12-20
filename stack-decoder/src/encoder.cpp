// encoder.cpp — .oxtstrings JSON -> LiveCode v7000 binary stack
//
// Mirror of decoder.cpp. Field order and conditionals must match the decoder
// exactly for a byte-exact round trip.

#include "encoder.h"
#include "bytes.h"
#include "format.h"
#include <stdexcept>

namespace oxt {

std::vector<uint8_t> Encoder::encode(const Json& root) {
    Encoder e;
    ByteWriter w;

    // Header
    uint32_t version = (uint32_t)u32(root, "stackFileVersion", SUPPORTED_VERSION);
    if (version != SUPPORTED_VERSION)
        throw std::runtime_error("JSON stackFileVersion is not 7000");
    const char* header = "REVO7000";
    w.writeBytes((const uint8_t*)header, 8);

    // charset, saveType, obsolete cstring (u16(0))
    w.writeU8((uint8_t)u8(root, "charset", 0));
    uint8_t saveType = (uint8_t)u8(root, "saveType", OT_NOTHOME);
    w.writeU8(saveType);
    w.writeU16(0); // empty obsolete stackfiles cstring
    if (saveType == OT_HOME) {
        w.writeU16(0);
        w.writeU16(0);
    }

    // OT_STACK
    w.writeU8(OT_STACK);
    e.writeStack(w, root["stack"]);

    // Substacks
    const Json* subs = root.find("substacks");
    if (subs && subs->isArray()) {
        for (const auto& sub : subs->asArray()) {
            w.writeU8(OT_STACK);
            e.writeStack(w, sub);
        }
    }

    // OT_END
    w.writeU8(OT_END);
    return w.buffer();
}

void Encoder::writeColor(ByteWriter& w, const Json& c) {
    ByteReader::MCColor col;
    col.red = (uint16_t)u16(c, "red", 0);
    col.green = (uint16_t)u16(c, "green", 0);
    col.blue = (uint16_t)u16(c, "blue", 0);
    w.writeMCColor(col);
}

void Encoder::writeValueRef(ByteWriter& w, const Json& v) {
    uint8_t type = (uint8_t)u8(v, "vr", 0);
    w.writeU8(type);
    switch (type) {
        case VR_NULL:
        case VR_BOOLEAN_FALSE:
        case VR_BOOLEAN_TRUE:
        case VR_NAME_EMPTY:
        case VR_STRING_EMPTY:
        case VR_DATA_EMPTY:
        case VR_ARRAY_EMPTY:
        case VR_LIST_EMPTY:
            return;
        case VR_NUMBER_INTEGER:
            w.writeS32((int32_t)v["value"].asInt());
            return;
        case VR_NUMBER_DOUBLE:
            w.writeF64(v["value"].asDouble());
            return;
        case VR_NAME_ANY:
            w.writeNamerefNew(v["value"].asString());
            return;
        case VR_STRING_ANY:
            w.writeStringrefNew(v["value"].asString());
            return;
        case VR_DATA_ANY: {
            std::vector<uint8_t> bytes = b64(v["value"].asString());
            w.writeU32((uint32_t)bytes.size());
            w.writeBytes(bytes);
            return;
        }
        case VR_ARRAY_SEQUENCE:
        case VR_LIST_ANY: {
            const Json& arr = v["value"];
            w.writeU32((uint32_t)arr.asArray().size());
            for (const auto& item : arr.asArray()) writeValueRef(w, item);
            return;
        }
        case VR_ARRAY_MAP: {
            const Json& map = v["value"];
            w.writeU32((uint32_t)map.entries().size());
            for (const auto& kv : map.entries()) {
                w.writeNamerefNew(kv.first);
                writeValueRef(w, kv.second);
            }
            return;
        }
        default:
            throw std::runtime_error("unknown valueref type " + std::to_string(type));
    }
}

void Encoder::writePropsets(ByteWriter& w, const Json& propsets) {
    if (!propsets.isObject()) return;
    for (const auto& kv : propsets.entries()) {
        w.writeU8(OT_CUSTOM);
        w.writeNamerefNew(kv.first);
        writeValueRef(w, kv.second);
    }
}

void Encoder::writeFontTable(ByteWriter& w, const Json& table) {
    if (!table.isArray()) {
        w.writeU16(0);
        return;
    }
    w.writeU16((uint16_t)table.asArray().size());
    for (const auto& entry : table.asArray()) {
        w.writeU16((uint16_t)u16(entry, "textSize", 0));
        w.writeU16((uint16_t)u16(entry, "textStyle", 0));
        w.writeStringrefNew(str(entry, "textFont", ""));
    }
}

void Encoder::writeObject(ByteWriter& w, const Json& obj) {
    w.writeU32((uint32_t)u32(obj, "id", 0));
    w.writeNamerefNew(str(obj, "name", ""));
    uint32_t flags = u32(obj, "flags", 0);
    w.writeU32(flags);

    // Font record (F_FONT) — v>1.3 form: font index + height
    if (flags & F_FONT) {
        w.writeU16((uint16_t)u16(obj, "fontIndex", 0));
        w.writeU16((uint16_t)u16(obj, "fontHeight", 0));
    }

    // Script (F_SCRIPT)
    if (flags & F_SCRIPT) {
        w.writeStringrefNew(str(obj, "script", ""));
    }

    w.writeU16((uint16_t)u16(obj, "dflags", 0));

    // ncolors + colors
    uint16_t ncolors = (uint16_t)u16(obj, "ncolors", 0);
    w.writeU16(ncolors);
    if (ncolors > 0) {
        const Json& colors = obj["colors"];
        for (const auto& entry : colors.asArray()) {
            writeColor(w, entry["color"]);
            w.writeStringrefNew(str(entry, "colorname", ""));
        }
    }

    // npatterns (with addflags in upper 12 bits)
    uint16_t addflags = (uint16_t)u16(obj, "addflags", 0);
    uint16_t npatterns = 0;
    const Json* patterns = obj.find("patterns");
    if (patterns && patterns->isArray()) npatterns = (uint16_t)patterns->asArray().size();
    w.writeU16((uint16_t)(addflags | (npatterns & 0x0F)));
    if (npatterns > 0) {
        for (const auto& p : patterns->asArray())
            w.writeU32((uint32_t)p.asInt());
    }

    // rect
    const Json& rect = obj["rect"];
    w.writeS16(s16(rect, "x", 0));
    w.writeS16(s16(rect, "y", 0));
    w.writeU16(u16(rect, "width", 0));
    w.writeU16(u16(rect, "height", 0));

    if (addflags & AF_BORDER_WIDTH) w.writeU8(u8(obj, "borderWidth", 0));
    if (addflags & AF_SHADOW_OFFSET) w.writeS8(s8(obj, "shadowOffset", 0));
    if (addflags & AF_TOOL_TIP) w.writeStringrefNew(str(obj, "tooltip", ""));
    if (addflags & AF_ALT_ID) w.writeU16(u16(obj, "altId", 0));
    if (addflags & AF_INK) w.writeU8(u8(obj, "ink", 0));

    // Extended data (AF_EXTENDED) — write the verbatim blob.
    if (addflags & AF_EXTENDED) {
        const Json& ext = obj["extendedData"];
        std::vector<uint8_t> blob = b64(str(ext, "data", ""));
        w.writeU32((uint32_t)blob.size());
        w.writeBytes(blob);
    } else if (addflags & AF_LONG_SCRIPT) {
        // 4-byte-length stringref script
        const std::string& script = str(obj, "script", "");
        w.writeU32((uint32_t)script.size());
        w.writeBytes((const uint8_t*)script.data(), script.size());
    }

    if (addflags & AF_BLEND_LEVEL) w.writeU8(u8(obj, "blendlevel", 0));

    // Restrictions byte (v >= 2.7)
    w.writeU8(u8(obj, "_restrictions", 0));
}

void Encoder::writeStack(ByteWriter& w, const Json& stack) {
    writeObject(w, stack);
    uint32_t flags = u32(stack, "flags", 0);

    // reserved u32
    w.writeU32(0);
    // iconid
    w.writeU32(u32(stack, "iconid", 0));

    if (flags & F_TITLE) w.writeStringrefNew(str(stack, "title", ""));

    if (flags & F_DECORATIONS) {
        uint16_t decorations = u16(stack, "decorations", 0);
        w.writeU16(decorations);
        if (!(decorations & WD_WDEF) && (decorations & WD_SHAPE))
            w.writeU32(u32(stack, "windowshapeid", 0));
    }

    if (flags & F_RESIZABLE) {
        const Json& rb = stack["resizableBounds"];
        w.writeU16(u16(rb, "minwidth", 0));
        w.writeU16(u16(rb, "minheight", 0));
        w.writeU16(u16(rb, "maxwidth", 0));
        w.writeU16(u16(rb, "maxheight", 0));
    }

    w.writeStringrefNew(str(stack, "externalfiles", ""));
    writeFontTable(w, stack["fontTable"]);

    if (flags & F_STACK_FILES) w.writeStringrefNew(str(stack, "stackfiles", ""));
    if (flags & F_MENU_BAR) w.writeNamerefNew(str(stack, "menubar", ""));

    if (flags & F_LINK_ATTS) {
        const Json& la = stack["linkAtts"];
        writeColor(w, la["linkColor"]);
        w.writeStringrefNew(str(la, "linkColorName", ""));
        writeColor(w, la["hiliteColor"]);
        w.writeStringrefNew(str(la, "hiliteColorName", ""));
        writeColor(w, la["visitedColor"]);
        w.writeStringrefNew(str(la, "visitedColorName", ""));
        w.writeU8(u8(la, "underline", 0));
    }

    writePropsets(w, stack["customProperties"]);

    // Engine save order (stack3.cpp MCStack::save_stack): cards first, then
    // background controls. The decoder reads them in this same stream order
    // into separate arrays, so we emit cards then controls to match.
    const Json* cards = stack.find("cards");
    if (cards && cards->isArray()) {
        for (const auto& card : cards->asArray()) {
            w.writeU8(OT_CARD);
            writeCard(w, card);
        }
    }

    const Json* controls = stack.find("controls");
    if (controls && controls->isArray()) {
        for (const auto& c : controls->asArray()) {
            const std::string& type = str(c, "type", "");
            w.writeU8(type == "group" ? OT_GROUP :
                      type == "button" ? OT_BUTTON :
                      type == "field" ? OT_FIELD :
                      type == "image" ? OT_IMAGE :
                      type == "graphic" ? OT_GRAPHIC :
                      type == "scrollbar" ? OT_SCROLLBAR :
                      type == "player" ? OT_PLAYER :
                      type == "audioclip" ? OT_AUDIO_CLIP :
                      type == "videoclip" ? OT_VIDEO_CLIP :
                      type == "colors" ? OT_COLORS :
                      type == "magnify" ? OT_MAGNIFY : 0);
            if (type == "group") writeGroup(w, c);
            else if (type == "button") writeButton(w, c);
            else if (type == "field") writeField(w, c);
            else if (type == "image") writeImage(w, c);
            else if (type == "graphic") writeGraphic(w, c);
            else if (type == "scrollbar") writeScrollbar(w, c);
            else if (type == "player") writePlayer(w, c);
            else if (type == "audioclip") writeAudioClip(w, c);
            else if (type == "videoclip") writeVideoClip(w, c);
            else if (type == "colors" || type == "magnify") {
                writeObject(w, c);
                writePropsets(w, c["customProperties"]);
            }
            else throw std::runtime_error("unknown control type in stack: " + type);
        }
    }
}

void Encoder::writeCard(ByteWriter& w, const Json& card) {
    writeObject(w, card);
    writePropsets(w, card["customProperties"]);
    const Json* objptrs = card.find("objptrs");
    if (objptrs && objptrs->isArray()) {
        for (const auto& id : objptrs->asArray()) {
            w.writeU8(OT_PTR);
            w.writeU32((uint32_t)id.asInt());
        }
    }
}

void Encoder::writeButton(ByteWriter& w, const Json& btn) {
    writeObject(w, btn);
    uint32_t flags = u32(btn, "flags", 0);

    if (flags & F_HAS_ICONS) {
        const Json& icons = btn["icons"];
        for (const auto& ic : icons.asArray()) w.writeU32((uint32_t)ic.asInt());
    }
    if (flags & F_LABEL) w.writeStringrefNew(str(btn, "label", ""));
    if (flags & F_LABEL_WIDTH) w.writeU16(u16(btn, "labelwidth", 0));

    if (!(flags & F_NO_MARGINS)) {
        const Json& m = btn["margins"];
        w.writeS16(s16(m, "left", 0));
        w.writeS16(s16(m, "right", 0));
        w.writeS16(s16(m, "top", 0));
        w.writeS16(s16(m, "bottom", 0));
    }

    w.writeNamerefNew(str(btn, "menuname", ""));
    if (flags & F_MENU_STRING) w.writeStringrefNew(str(btn, "menustring", ""));

    uint8_t family = u8(btn, "family", 0);
    uint8_t menubutton = u8(btn, "menubutton", 0);
    w.writeU8((uint8_t)((family << 4) | (menubutton & 0x0F)));
    w.writeU8(u8(btn, "menumode", 0));

    int menumode = u8(btn, "menumode", 0);
    bool hasMenuName = !str(btn, "menuname", "").empty() || (flags & F_MENU_STRING);
    if ((menumode == WM_OPTION || menumode == WM_TOP_LEVEL) && hasMenuName)
        w.writeU16(u16(btn, "menuhistory", 0));

    if (flags & F_MENU_LINES) w.writeU16(u16(btn, "menulines", 0));

    w.writeStringrefNew(str(btn, "acceltext", ""));
    w.writeU16(u16(btn, "accelkey", 0));
    w.writeU8(u8(btn, "accelmods", 0));
    w.writeU8(u8(btn, "mnemonic", 0));

    writePropsets(w, btn["customProperties"]);

    const Json* bdata = btn.find("buttonData");
    if (bdata && bdata->isArray()) {
        for (const auto& entry : bdata->asArray()) {
            w.writeU8(OT_BDATA);
            w.writeU32(u32(entry, "id", 0));
            w.writeU8(u8(entry, "set", 0));
        }
    }
}

void Encoder::writeField(ByteWriter& w, const Json& fld) {
    writeObject(w, fld);
    uint32_t flags = u32(fld, "flags", 0);

    const Json& m = fld["margins"];
    w.writeS16(s16(m, "left", 0));
    w.writeS16(s16(m, "right", 0));
    w.writeS16(s16(m, "top", 0));
    w.writeS16(s16(m, "bottom", 0));
    w.writeS16(s16(fld, "indent", 0));

    if (flags & F_TABS) {
        const Json& tabs = fld["tabs"];
        w.writeU16((uint16_t)tabs.asArray().size());
        for (const auto& t : tabs.asArray()) w.writeU16((uint16_t)t.asInt());
    }

    writePropsets(w, fld["customProperties"]);

    const Json* fdata = fld.find("fdata");
    if (fdata && fdata->isArray()) {
        for (const auto& entry : fdata->asArray()) {
            const Json* kind = entry.find("kind");
            if (kind && kind->asString() == "scrollbar") {
                w.writeU8(OT_SCROLLBAR);
                writeScrollbar(w, entry["scrollbar"]);
            } else {
                w.writeU8(OT_FDATA);
                writeCdata(w, entry);
            }
        }
    }
}

void Encoder::writeCdata(ByteWriter& w, const Json& cdata) {
    uint32_t id = u32(cdata, "id", 0);
    w.writeU32(id);

    bool compact = has(cdata, "compact") && cdata["compact"].asBool();
    if (compact) {
        // Compact: 1-byte-length legacy cstring
        const std::string& text = str(cdata, "compactText", "");
        w.writeU8((uint8_t)(text.size() + 1));
        w.writeBytes((const uint8_t*)text.data(), text.size());
        w.writeU8(0);
        return;
    }

    const Json* paragraphs = cdata.find("paragraphs");
    if (paragraphs && paragraphs->isArray()) {
        for (const auto& para : paragraphs->asArray()) {
            bool isExt = para["isExt"].asBool();
            w.writeU8(isExt ? OT_PARAGRAPH_EXT : OT_PARAGRAPH);
            writeParagraph(w, para);
        }
    }
}

void Encoder::writeParagraph(ByteWriter& w, const Json& para) {
    bool isExt = para["isExt"].asBool();
    const std::string& text = str(para, "text", "");
    w.writeStringrefNew(text);

    if (isExt) {
        std::vector<uint8_t> attrs = b64(str(para, "extAttrs", ""));
        w.writeUint2or4((uint32_t)attrs.size());
        w.writeBytes(attrs);
    }

    const Json* blocks = para.find("blocks");
    if (blocks && blocks->isArray()) {
        for (const auto& block : blocks->asArray()) {
            bool bExt = block["isExt"].asBool();
            w.writeU8(bExt ? OT_BLOCK_EXT : OT_BLOCK);
            writeBlock(w, block);
        }
    }
}

void Encoder::writeBlock(ByteWriter& w, const Json& block) {
    bool isExt = block["isExt"].asBool();
    if (isExt) {
        // Extended block: write the verbatim attr blob + index/size.
        std::vector<uint8_t> attrs = b64(str(block, "extAttrs", ""));
        w.writeUint2or4((uint32_t)attrs.size());
        w.writeBytes(attrs);
        w.writeU16(u16(block, "index", 0));
        w.writeU16(u16(block, "size", 0));
        return;
    }

    // Non-extended block: inline attr fields, then index/size.
    uint32_t flags = u32(block, "flags", 0);
    w.writeU32(flags);

    if (flags & F_FONT) w.writeU16(u16(block, "fontIndex", 0));
    if (flags & F_HAS_COLOR) {
        writeColor(w, block["color"]);
        if (flags & F_HAS_COLOR_NAME) {
            // legacy cstring (2-byte length) — write empty
            w.writeU16(0);
        }
    }
    if (flags & F_HAS_BACK_COLOR) {
        writeColor(w, block["backColor"]);
        // v<2.0 or F_HAS_BACK_COLOR_NAME => cstring; v7000 only if flag set
        if (flags & F_HAS_BACK_COLOR_NAME) w.writeU16(0);
    }
    if (flags & F_HAS_SHIFT) w.writeS16(s16(block, "shift", 0));
    if (flags & F_HAS_LINK) w.writeStringrefNew(str(block, "linktext", ""));
    if (flags & F_HAS_IMAGE) w.writeStringrefNew(str(block, "imagesource", ""));
    if (flags & F_HAS_METADATA) w.writeStringrefNew(str(block, "metadata", ""));

    // index and size (v7000 < 8.1 => u16)
    w.writeU16(u16(block, "index", 0));
    w.writeU16(u16(block, "size", 0));
}

void Encoder::writeImage(ByteWriter& w, const Json& img) {
    writeObject(w, img);
    uint32_t flags = u32(img, "flags", 0);
    int ncolors = u16(img, "ncolors", 0);

    if (flags & F_HAS_FILENAME) {
        w.writeStringrefNew(str(img, "filename", ""));
    } else if (ncolors != 0 || (flags & F_COMPRESSION) || (flags & F_TRUE_COLOR)) {
        const Json& comp = img["compressed"];
        if (ncolors > (int)MAX_PLANES || (flags & F_COMPRESSION) || (flags & F_TRUE_COLOR)) {
            if (flags & F_REPEAT_COUNT) w.writeS16(s16(comp, "repeatcount", 0));
            std::vector<uint8_t> data = b64(str(comp, "data", ""));
            w.writeU32((uint32_t)data.size());
            w.writeBytes(data);
        } else {
            const Json& planeSizes = comp["planeSizes"];
            const Json& planes = comp["planes"];
            for (size_t i = 0; i < planeSizes.asArray().size(); i++) {
                uint32_t ps = (uint32_t)planeSizes.asArray()[i].asInt();
                w.writeU32(ps);
                if (ps != 0) {
                    const Json& p = planes.asArray()[i];
                    if (!p.isNull()) {
                        std::vector<uint8_t> bytes = b64(p.asString());
                        w.writeBytes(bytes);
                    }
                }
            }
        }
        uint32_t maskSize = u32(comp, "maskSize", 0);
        w.writeU32(maskSize);
        if (maskSize > 0) {
            std::vector<uint8_t> mask = b64(str(comp, "mask", ""));
            w.writeBytes(mask);
        }
        if (flags & F_SAVE_SIZE) {
            w.writeU16(u16(comp, "width", 0));
            w.writeU16(u16(comp, "height", 0));
        }
    }

    // xhot/yhot/angle are always written, even for F_HAS_FILENAME images
    // (engine image.cpp MCImage::load reads them unconditionally).
    w.writeS16(s16(img, "xhot", 0));
    w.writeS16(s16(img, "yhot", 0));
    if (flags & F_ANGLE) w.writeU16(u16(img, "angle", 0));

    writePropsets(w, img["customProperties"]);
}

void Encoder::writeGraphic(ByteWriter& w, const Json& g) {
    writeObject(w, g);
    uint32_t flags = u32(g, "flags", 0);

    w.writeU16(u16(g, "angle", 0));
    w.writeU16(u16(g, "linesize", 0));

    uint32_t style = flags & F_STYLE;
    switch (style) {
        case F_G_RECTANGLE:
            break;
        case F_ROUNDRECT:
            w.writeU16(u16(g, "roundradius", 0));
            break;
        case F_REGULAR:
            w.writeU16(u16(g, "nsides", 0));
            break;
        case F_OVAL:
            w.writeU16(u16(g, "startangle", 0));
            w.writeU16(u16(g, "arcangle", 0));
            break;
        case F_POLYGON:
            w.writeU16(u16(g, "markerlsize", 0));
            w.writeU16(u16(g, "nmarkerpoints", 0));
            if (u16(g, "nmarkerpoints", 0) > 0) {
                const Json& pts = g["markerpoints"];
                for (const auto& p : pts.asArray()) {
                    w.writeS16(s16(p, "x", 0));
                    w.writeS16(s16(p, "y", 0));
                }
            }
            [[fallthrough]];
        case F_LINE:
        case F_CURVE: {
            w.writeU16(u16(g, "arrowsize", 0));
            uint16_t nrealpoints = u16(g, "nrealpoints", 0);
            w.writeU16(nrealpoints);
            if (nrealpoints > 0) {
                const Json& pts = g["realpoints"];
                for (const auto& p : pts.asArray()) {
                    w.writeS16(s16(p, "x", 0));
                    w.writeS16(s16(p, "y", 0));
                }
            }
            break;
        }
    }

    if (flags & F_DASHES) {
        uint16_t ndashes = u16(g, "ndashes", 0);
        w.writeU16(ndashes);
        if (ndashes > 0) {
            const Json& dashes = g["dashes"];
            for (const auto& d : dashes.asArray()) w.writeU8((uint8_t)d.asInt());
        }
    }

    if (flags & F_G_LABEL) w.writeStringrefNew(str(g, "label", ""));

    writePropsets(w, g["customProperties"]);
}

void Encoder::writeGroup(ByteWriter& w, const Json& group) {
    writeObject(w, group);
    uint32_t flags = u32(group, "flags", 0);

    if (flags & F_LABEL) w.writeStringrefNew(str(group, "label", ""));
    if (flags & F_MARGINS) {
        const Json& m = group["margins"];
        w.writeS16(s16(m, "left", 0));
        w.writeS16(s16(m, "right", 0));
        w.writeS16(s16(m, "top", 0));
        w.writeS16(s16(m, "bottom", 0));
    }
    if (flags & F_BOUNDING_RECT) {
        const Json& br = group["minRect"];
        w.writeS16(s16(br, "x", 0));
        w.writeS16(s16(br, "y", 0));
        w.writeU16(u16(br, "width", 0));
        w.writeU16(u16(br, "height", 0));
    }

    writePropsets(w, group["customProperties"]);

    const Json* controls = group.find("controls");
    if (controls && controls->isArray()) {
        for (const auto& c : controls->asArray()) {
            const std::string& type = str(c, "type", "");
            w.writeU8(type == "group" ? OT_GROUP :
                      type == "button" ? OT_BUTTON :
                      type == "field" ? OT_FIELD :
                      type == "image" ? OT_IMAGE :
                      type == "graphic" ? OT_GRAPHIC :
                      type == "scrollbar" ? OT_SCROLLBAR :
                      type == "player" ? OT_PLAYER :
                      type == "audioclip" ? OT_AUDIO_CLIP :
                      type == "videoclip" ? OT_VIDEO_CLIP :
                      type == "colors" ? OT_COLORS :
                      type == "magnify" ? OT_MAGNIFY : 0);
            if (type == "group") writeGroup(w, c);
            else if (type == "button") writeButton(w, c);
            else if (type == "field") writeField(w, c);
            else if (type == "image") writeImage(w, c);
            else if (type == "graphic") writeGraphic(w, c);
            else if (type == "scrollbar") writeScrollbar(w, c);
            else if (type == "player") writePlayer(w, c);
            else if (type == "audioclip") writeAudioClip(w, c);
            else if (type == "videoclip") writeVideoClip(w, c);
            else if (type == "colors" || type == "magnify") {
                writeObject(w, c);
                writePropsets(w, c["customProperties"]);
            }
            else throw std::runtime_error("unknown control type in group: " + type);
        }
    }
    w.writeU8(OT_GROUPEND);
}

void Encoder::writeScrollbar(ByteWriter& w, const Json& sb) {
    writeObject(w, sb);
    uint32_t flags = u32(sb, "flags", 0);

    if (flags & F_SAVE_ATTS) {
        w.writeU16(u16(sb, "thumbpos", 0));
        w.writeU16(u16(sb, "thumbsize", 0));
        w.writeU16(u16(sb, "lineinc", 0));
        w.writeU16(u16(sb, "pageinc", 0));
        if (flags & F_HAS_VALUES) {
            w.writeStringrefNew(str(sb, "startstring", ""));
            w.writeStringrefNew(str(sb, "endstring", ""));
            w.writeU16(u16(sb, "nffw", 0));
            w.writeU16(u16(sb, "nftrailing", 0));
            w.writeU16(u16(sb, "nfforce", 0));
        }
    }

    writePropsets(w, sb["customProperties"]);
}

void Encoder::writePlayer(ByteWriter& w, const Json& player) {
    writeObject(w, player);

    w.writeStringrefNew(str(player, "filename", ""));
    w.writeU32(u32(player, "starttime", 0));
    w.writeU32(u32(player, "endtime", 0));
    // rate is stored as int32 = rate / 10.0 * MAXINT4; write back the raw int.
    w.writeS32((int32_t)(int64_t)u32(player, "rateRaw", 0));
    w.writeStringrefNew(str(player, "userCallback", ""));

    writePropsets(w, player["customProperties"]);
}

void Encoder::writeAudioClip(ByteWriter& w, const Json& clip) {
    writeObject(w, clip);
    uint32_t flags = u32(clip, "flags", 0);

    std::vector<uint8_t> samples = b64(str(clip, "samples", ""));
    w.writeU32((uint32_t)samples.size());
    w.writeBytes(samples);
    w.writeU16(u16(clip, "sampleFormat", 0));
    w.writeU16(u16(clip, "nchannels", 0));
    w.writeU16(u16(clip, "swidth", 0));
    w.writeU16(u16(clip, "rate", 0));
    if (flags & F_LOUDNESS) w.writeU16(u16(clip, "loudness", 0));

    writePropsets(w, clip["customProperties"]);
}

void Encoder::writeVideoClip(ByteWriter& w, const Json& clip) {
    writeObject(w, clip);
    uint32_t flags = u32(clip, "flags", 0);

    std::vector<uint8_t> frames = b64(str(clip, "frames", ""));
    w.writeU32((uint32_t)frames.size());
    w.writeBytes(frames);
    if (flags & F_FRAME_RATE) w.writeU16(u16(clip, "framerate", 0));
    if (flags & F_SCALE_FACTOR)
        w.writeS32((int32_t)(int64_t)u32(clip, "scaleRaw", 0));

    writePropsets(w, clip["customProperties"]);
}

} // namespace oxt
