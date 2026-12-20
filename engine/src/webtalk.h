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
// WebTalk export functions
//
// Serialises a stack (including substacks) to the WebTalk JSON interchange
// format understood by the webtalk runtime importer (see
// webtalk/js/lcc-oxt-reader.js and webtalk/js/file-operations.js for the
// format that tool produces and consumes).
//
// The output is the 'multi-card' layout: the first card is emitted as a bare
// JSON object, subsequent cards are wrapped in
//   // CARD MARKER START: CARD ID [n] ... // CARD MARKER END: CARD ID [n]
// sections. Substack cards are emitted as extra card sections whose objects
// belong to a 'LiveCode-import-N' group.

#ifndef __MC_WEBTALK__
#define __MC_WEBTALK__

IO_stat webtalk_export(MCExecContext& ctxt, MCStack *p_stack, IO_handle p_stream);

#endif
