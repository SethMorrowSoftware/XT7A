/* Copyright (C) 2003-2015 LiveCode Ltd.

This file is part of LiveCode.

LiveCode is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation.

LiveCode is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
for more details.

You should have received a copy of the GNU General Public License
along with LiveCode.  If not see <http://www.gnu.org/licenses/>.  */

//
// ODT (OpenDocument Text) export functions
//
// Serialises a stack (including substacks) to a LibreOffice-compatible
// OpenDocument Text document that visually replicates the stack: each card
// becomes a page sized to the card, and each control becomes an individual,
// selectable draw shape (rect shape, bitmap-filled shape or native draw
// shape) positioned where it is drawn in the stack. An object's script and
// custom properties are stored in the object's <svg:desc> (the 'Alt Text'
// field of the LibreOffice object description dialog).
//
// The output is a standard ODF package (zip): a stored 'mimetype' entry
// followed by META-INF/manifest.xml, content.xml, styles.xml, meta.xml and
// any embedded Pictures/*.png.
//

#ifndef __MC_ODT__
#define __MC_ODT__

IO_stat odt_export(MCExecContext& ctxt, MCStack *p_stack, IO_handle p_stream);

#endif
