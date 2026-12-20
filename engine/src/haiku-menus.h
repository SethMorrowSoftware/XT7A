/* Copyright (C) 2024 LiveCode Ltd.

This file is part of LiveCode.

LiveCode is free software; you can redistribute it and/or modify it under
the terms of the GNU General Public License v3 as published by the Free
Software Foundation.

LiveCode is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
for more details.

You should have received a copy of the GNU General Public License
along with LiveCode.  If not see <http://www.gnu.org/licenses/>.

  Entry points for the Haiku-native menu/tooltip bridge
  (libhaiku_menus.so).  All functions are no-ops when the bridge
  library is unavailable.
*/

#ifndef HAIKU_MENUS_H
#define HAIKU_MENUS_H

#if defined(__HAIKU__)

// True when libhaiku_menus.so could be loaded and all symbols resolved.
bool MCHaikuNativeMenusAvailable(void);

// Show/hide the native tooltip window (screen coordinates).
void MCHaikuTooltipShow(int32_t p_x, int32_t p_y, MCStringRef p_text);
void MCHaikuTooltipHide(void);

#endif // __HAIKU__

#endif // HAIKU_MENUS_H
