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

// OXT-Beyond: how far below the pointer a tooltip opens (tooltip-placement.h).
// It used to open 16 pixels below the hot spot, under today's arrow.

// was OXTB7, now XT7-A: OXT-Beyond's GoogleTest cases, run without GoogleTest (the 7
// engine's tree has none) by tests/tools/test_tooltip_placement.py, which
// compiles this file against engine/src and runs it.

#include <stdio.h>

#include "tooltip-placement.h"

static int s_failures = 0;
#define EXPECT_EQ(expected, actual) \
	do { long e_ = (long)(expected), a_ = (long)(actual); \
	     if (e_ != a_) { s_failures++; fprintf(stderr, "%s:%d: expected %ld, got %ld\n", __FILE__, __LINE__, e_, a_); } } while (0)

typedef void (*test_fn)(void);
static test_fn s_tests[16];
static const char *s_names[16];
static int s_test_count = 0;
struct registrar { registrar(const char *n, test_fn f) { s_names[s_test_count] = n; s_tests[s_test_count++] = f; } };
#define TEST(suite, name) \
	static void suite##_##name(void); \
	static registrar suite##_##name##_registrar(#suite "." #name, suite##_##name); \
	static void suite##_##name(void)

TEST(tooltip_placement, unknown_cursor_keeps_the_old_distance)
// A platform that cannot say how large its cursor is (the default
// MCUIDC::getcursorextentbelowhotspot answers 0) keeps the engine's 16.
{
	EXPECT_EQ(16, kMCTooltipLegacyCursorClearance);
	EXPECT_EQ(16, MCTooltipCursorClearance(0, 16));
	EXPECT_EQ(16, MCTooltipCursorClearance(-5, 16));
	EXPECT_EQ(32, MCTooltipCursorClearance(0, 32));
}

TEST(tooltip_placement, opens_just_below_the_cursor)
// The arrow as drawn by each system at its usual size.
{
	EXPECT_EQ(21, MCTooltipCursorClearance(19, 16)); // macOS, 19 points
	EXPECT_EQ(22, MCTooltipCursorClearance(20, 16)); // Windows at 100%
	EXPECT_EQ(26, MCTooltipCursorClearance(24, 16)); // a Linux desktop
	EXPECT_EQ(22, MCTooltipCursorClearance(20, 16)); // a browser
	EXPECT_EQ(78, MCTooltipCursorClearance(76, 16)); // macOS, pointer size 4
}

TEST(tooltip_placement, never_closer_than_before)
// A small cursor, or a scaled stack whose 16 is already further, keeps the
// distance it had: no tooltip opens nearer the pointer than it did.
{
	EXPECT_EQ(16, MCTooltipCursorClearance(5, 16));
	EXPECT_EQ(16, MCTooltipCursorClearance(14, 16));
	EXPECT_EQ(32, MCTooltipCursorClearance(20, 32));
	EXPECT_EQ(17, MCTooltipCursorClearance(15, 16));
}

TEST(tooltip_placement, a_wild_size_is_not_believed)
{
	EXPECT_EQ(kMCTooltipMaximumCursorExtent + kMCTooltipCursorGap, MCTooltipCursorClearance(100000, 16));
	EXPECT_EQ(258, MCTooltipCursorClearance(256, 16));
}

TEST(tooltip_placement, extent_from_rows)
// Windows counts the rows of the cursor's image that show anything.
{
	// A 32-row image whose arrow fills rows 0 to 19, hot spot at row 0:
	// Windows' arrow at 100%.
	bool t_arrow[32] = {};
	for (int i = 0; i < 20; i++)
		t_arrow[i] = true;
	EXPECT_EQ(20, MCTooltipCursorExtentFromRows(t_arrow, 32, 0));
	EXPECT_EQ(17, MCTooltipCursorExtentFromRows(t_arrow, 32, 3));

	// A gap inside the image (an I-beam's thin waist) does not end it.
	bool t_gappy[32] = {};
	t_gappy[2] = true;
	t_gappy[24] = true;
	EXPECT_EQ(17, MCTooltipCursorExtentFromRows(t_gappy, 32, 8));

	// Nothing shows: a hidden cursor, so the old distance is kept.
	bool t_hidden[32] = {};
	EXPECT_EQ(0, MCTooltipCursorExtentFromRows(t_hidden, 32, 0));
	EXPECT_EQ(16, MCTooltipCursorClearance(MCTooltipCursorExtentFromRows(t_hidden, 32, 0), 16));

	// The hot spot at or below the last row that shows.
	EXPECT_EQ(0, MCTooltipCursorExtentFromRows(t_arrow, 32, 20));
	EXPECT_EQ(0, MCTooltipCursorExtentFromRows(t_arrow, 32, 31));

	// No rows at all.
	EXPECT_EQ(0, MCTooltipCursorExtentFromRows(t_arrow, 0, 0));
}

int main(void)
{
	for (int i = 0; i < s_test_count; i++)
	{
		int t_before = s_failures;
		s_tests[i]();
		printf("%s %s\n", s_failures == t_before ? "ok  " : "FAIL", s_names[i]);
	}
	return s_failures == 0 ? 0 : 1;
}
