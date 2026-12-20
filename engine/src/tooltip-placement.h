/* Copyright (C) 2026 OXT-Beyond contributors.

This file is part of OXT-Beyond, and of XT7-A, which carries it.

OXT-Beyond is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation.

OXT-Beyond is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
for more details.

You should have received a copy of the GNU General Public License
along with OXT-Beyond.  If not see <http://www.gnu.org/licenses/>.  */

// OXT-Beyond: how far below the mouse a tooltip opens (tooltip.cpp,
// MCTooltip::opentip). The engine always put a tooltip's top 16 pixels below
// the pointer's hot spot, the height of the cursors of the 1990s. Today's
// arrow reaches further down than that (about 19 points on macOS, 20 pixels
// on Windows, 24 on a Linux desktop, and more with a larger pointer chosen in
// the accessibility settings), so the pointer covered the tooltip's first
// line. Each platform now says how far its cursor reaches below the hot spot
// (MCUIDC::getcursorextentbelowhotspot) and the tooltip opens just under it,
// as the systems' own tooltips do. A platform that cannot say keeps the old 16.
//
// Plain C++ with no platform calls, so that the tests (XT7-A:
// tests/tools/test_tooltip_placement.py, which compiles
// tests/tooltip/test_tooltip_placement.cpp) run it on every platform.

#ifndef TOOLTIP_PLACEMENT_H
#define TOOLTIP_PLACEMENT_H

#include <stdint.h>

// The distance the engine always used, and still the least it uses.
static const int32_t kMCTooltipLegacyCursorClearance = 16;

// Room left between the bottom of the cursor and the tooltip.
static const int32_t kMCTooltipCursorGap = 2;

// A cursor that says it reaches further than this is not believed: the
// largest pointer Windows offers is a 256-pixel image, and macOS's largest is
// 4 times its usual 19 points. Only a value read wrong would be larger.
static const int32_t kMCTooltipMaximumCursorExtent = 256;

// How far below the hot spot the tooltip's top goes, given how far the cursor
// reaches below it (0 or less when the platform cannot say) and the distance
// the engine used before (16, scaled with the stack). Never less than that
// distance, so a tooltip never opens closer to the pointer than it did.
inline int32_t MCTooltipCursorClearance(int32_t p_cursor_extent, int32_t p_legacy_clearance)
{
	if (p_cursor_extent <= 0)
		return p_legacy_clearance;
	if (p_cursor_extent > kMCTooltipMaximumCursorExtent)
		p_cursor_extent = kMCTooltipMaximumCursorExtent;
	int32_t t_clearance = p_cursor_extent + kMCTooltipCursorGap;
	return t_clearance > p_legacy_clearance ? t_clearance : p_legacy_clearance;
}

// How far a cursor image reaches below its hot spot, from which of its rows
// show anything (top row first). 0 when no row shows anything (a hidden
// cursor) or the hot spot is below the last row that does.
inline int32_t MCTooltipCursorExtentFromRows(const bool *p_row_visible, int32_t p_row_count, int32_t p_hot_spot_y)
{
	int32_t t_last = -1;
	for (int32_t i = 0; i < p_row_count; i++)
		if (p_row_visible[i])
			t_last = i;
	if (t_last < 0)
		return 0;
	int32_t t_extent = t_last + 1 - p_hot_spot_y;
	return t_extent > 0 ? t_extent : 0;
}

#endif
