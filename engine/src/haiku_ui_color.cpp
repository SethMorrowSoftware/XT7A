/* Copyright (C) 2024 LiveCode Ltd.

This file is part of LiveCode.

LiveCode is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation.

LiveCode is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
more details.

You should have received a copy of the GNU General Public License
along with LiveCode.  If not see <http://www.gnu.org/licenses/>.

  This file provides a helper function to detect Haiku's current UI
  background color (panel background), which changes between light and
  dark mode.  The engine uses this to set window backgrounds so that
  newly-exposed areas match the system theme instead of showing the
  Xlibe default (magenta).
*/

#if defined(__HAIKU__)

#include <stdio.h>
#include <stdint.h>
#include <InterfaceDefs.h>

// Returns the Haiku panel background color as a 32-bit pixel value
// in 0xAARRGGBB format (alpha=255, RGB from ui_color).
extern "C" uint32_t haiku_get_panel_background_pixel(void)
{
    rgb_color c = ui_color(B_PANEL_BACKGROUND_COLOR);
    return (uint32_t)0xFF000000
         | ((uint32_t)c.red << 16)
         | ((uint32_t)c.green << 8)
         | ((uint32_t)c.blue);
}

// Returns 1 if Haiku is in dark mode (panel background red < 128),
// 0 otherwise.
extern "C" int haiku_is_dark_mode(void)
{
    rgb_color c = ui_color(B_PANEL_BACKGROUND_COLOR);
    return (c.red < 128 && c.green < 128 && c.blue < 128) ? 1 : 0;
}

#endif // __HAIKU__
