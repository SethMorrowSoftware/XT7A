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

  Haiku-native menus and tooltips for the Haiku port.

  Menus and tooltips rendered as engine stack windows via xlibe show a
  black pre-fill frame before their content arrives (a window-reveal vs
  first-update race in Haiku's app_server that cannot be fixed client-
  side).  This file mirrors the Mac port's approach: menustring-based
  menus (WM_PULLDOWN / WM_POPUP / WM_OPTION) are diverted to native
  BPopUpMenu tracking, and tooltips are drawn in a small native
  borderless BWindow.

  The Haiku Interface Kit headers conflict with the engine's prefix.h,
  so the actual BMenu/BWindow code lives in the separately-compiled
  shared library libhaiku_menus.so (haiku_menu_bridge.cpp) which is
  loaded here via dlopen/dlsym - the same pattern as
  libhaiku_file_dialog.so.
*/

#include "prefix.h"

#include "globdefs.h"
#include "filedefs.h"
#include "objdefs.h"
#include "parsedef.h"
#include "mcio.h"

#include "util.h"
#include "dispatch.h"
#include "stack.h"
#include "card.h"
#include "button.h"
#include "stacklst.h"
#include "mcerror.h"
#include "mode.h"
#include "globals.h"
#include "menuparse.h"

#include "exec.h"

#include "haiku-menus.h"

#if defined(__HAIKU__)

#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

////////////////////////////////////////////////////////////////////////////////

// C API exported by libhaiku_menus.so
typedef void (*haiku_menu_begin_t)(void);
typedef void (*haiku_menu_add_item_t)(int32_t depth, const char *label, const char *tag,
									  int32_t disabled, int32_t marked,
									  int32_t shortcut_char, uint32_t shortcut_mods);
typedef int32_t (*haiku_menu_go_t)(float x, float y,
								   char *tag_out, int32_t tag_len,
								   char *label_out, int32_t label_len,
								   int32_t *index_out,
								   int32_t *switch_out);
typedef void (*haiku_menu_discard_t)(void);
typedef void (*haiku_tooltip_show_t)(float x, float y, const char *utf8_text);
typedef void (*haiku_tooltip_hide_t)(void);
typedef void (*haiku_menu_set_open_rect_t)(float x, float y, float w, float h);
typedef void (*haiku_menu_set_switch_rects_t)(const float *rects, int32_t count);
typedef int32_t (*haiku_menu_dismiss_info_t)(float *x_out, float *y_out,
											 uint64_t *age_us_out);
typedef void (*haiku_menu_pointer_query_t)(float *x_out, float *y_out,
										   uint32_t *buttons_out);
typedef void (*haiku_menu_set_pointer_query_t)(haiku_menu_pointer_query_t fn);

static haiku_menu_begin_t s_haiku_menu_begin = NULL;
static haiku_menu_add_item_t s_haiku_menu_add_item = NULL;
static haiku_menu_go_t s_haiku_menu_go = NULL;
static haiku_menu_discard_t s_haiku_menu_discard = NULL;
static haiku_tooltip_show_t s_haiku_tooltip_show = NULL;
static haiku_tooltip_hide_t s_haiku_tooltip_hide = NULL;
static haiku_menu_set_open_rect_t s_haiku_menu_set_open_rect = NULL;
static haiku_menu_set_switch_rects_t s_haiku_menu_set_switch_rects = NULL;
static haiku_menu_dismiss_info_t s_haiku_menu_dismiss_info = NULL;
static haiku_menu_set_pointer_query_t s_haiku_menu_set_pointer_query = NULL;
static bool s_haiku_bridge_tried = false;
static bool s_haiku_bridge_loaded = false;

// Live pointer source for the bridge's watcher.  BeOS get_mouse() reports
// stale coordinates for this process while the native menu tracks (xlibe
// quirk), so the bridge asks the engine, which queries the pointer through
// the X compatibility layer instead.
static void haiku_menu_pointer_query_cb(float *x_out, float *y_out,
										uint32_t *buttons_out)
{
	int2 t_x = 0, t_y = 0;
	if (MCscreen != NULL)
		MCscreen->querymouse(t_x, t_y);
	if (x_out != NULL)
		*x_out = (float)t_x;
	if (y_out != NULL)
		*y_out = (float)t_y;
	if (buttons_out != NULL)
		*buttons_out = (uint32_t)MCbuttonstate;
}

// The button whose native menu was most recently shown, and the screen
// position/time of its last unpicked dismissal.  Used to suppress the
// reopen that a dismiss-click on the same menubar button would cause.
static MCButton *s_haiku_last_menu_button = NULL;

// Attempt to load libhaiku_menus.so and resolve its symbols.  Returns true
// when the native bridge is usable; on failure the engine falls back to the
// normal stack-window menu/tooltip path.
bool MCHaikuNativeMenusAvailable(void)
{
	if (s_haiku_bridge_tried)
		return s_haiku_bridge_loaded;
	s_haiku_bridge_tried = true;

	// Pre-load Haiku's system ICU 74 and libbe.so with RTLD_GLOBAL.  The
	// engine has ICU 58 statically linked; libbe needs ICU 74.  This mirrors
	// the pre-load in MCA_ask_file_with_types (lnxans.cpp).
	static bool s_icu_preloaded = false;
	if (!s_icu_preloaded)
	{
		s_icu_preloaded = true;
		const char *icu_libs[] = {
			"/boot/system/lib/libicudata.so.74",
			"/boot/system/lib/libicuuc.so.74",
			"/boot/system/lib/libicui18n.so.74",
			"/boot/system/lib/libbe.so",
			NULL
		};
		for (int i = 0; icu_libs[i] != NULL; i++)
			dlopen(icu_libs[i], RTLD_NOW | RTLD_GLOBAL);
	}

	// dlopen with a short name doesn't search ADD_LIBRARY_PATH on Haiku,
	// so build the full path from the environment.
	const char *t_libdir = getenv("ADD_LIBRARY_PATH");
	char t_libpath[1024];
	if (t_libdir != NULL)
		snprintf(t_libpath, sizeof(t_libpath), "%s/libhaiku_menus.so", t_libdir);
	else
		snprintf(t_libpath, sizeof(t_libpath), "libhaiku_menus.so");

	void *t_lib = dlopen(t_libpath, RTLD_NOW);
	if (t_lib == NULL)
		t_lib = dlopen("libhaiku_menus.so", RTLD_NOW);
	if (t_lib == NULL)
		return false;

	s_haiku_menu_begin = (haiku_menu_begin_t)dlsym(t_lib, "haiku_menu_begin");
	s_haiku_menu_add_item = (haiku_menu_add_item_t)dlsym(t_lib, "haiku_menu_add_item");
	s_haiku_menu_go = (haiku_menu_go_t)dlsym(t_lib, "haiku_menu_go");
	s_haiku_menu_discard = (haiku_menu_discard_t)dlsym(t_lib, "haiku_menu_discard");
	s_haiku_tooltip_show = (haiku_tooltip_show_t)dlsym(t_lib, "haiku_tooltip_show");
	s_haiku_tooltip_hide = (haiku_tooltip_hide_t)dlsym(t_lib, "haiku_tooltip_hide");
	s_haiku_menu_set_open_rect = (haiku_menu_set_open_rect_t)dlsym(t_lib, "haiku_menu_set_open_rect");
	s_haiku_menu_set_switch_rects = (haiku_menu_set_switch_rects_t)dlsym(t_lib, "haiku_menu_set_switch_rects");
	s_haiku_menu_dismiss_info = (haiku_menu_dismiss_info_t)dlsym(t_lib, "haiku_menu_dismiss_info");
	s_haiku_menu_set_pointer_query = (haiku_menu_set_pointer_query_t)dlsym(t_lib, "haiku_menu_set_pointer_query");
	if (s_haiku_menu_set_pointer_query != NULL)
		s_haiku_menu_set_pointer_query(&haiku_menu_pointer_query_cb);

	s_haiku_bridge_loaded = s_haiku_menu_begin != NULL
		&& s_haiku_menu_add_item != NULL
		&& s_haiku_menu_go != NULL
		&& s_haiku_menu_discard != NULL
		&& s_haiku_tooltip_show != NULL
		&& s_haiku_tooltip_hide != NULL
		&& s_haiku_menu_set_open_rect != NULL
		&& s_haiku_menu_set_switch_rects != NULL
		&& s_haiku_menu_dismiss_info != NULL;

	return s_haiku_bridge_loaded;
}

////////////////////////////////////////////////////////////////////////////////

// Parses a menustring and (a) caches the parsed items on the button so that
// accelerator keys can be resolved later (the stack-menu path searches the
// menu stack, which we never build), (b) registers pulldown accelerators the
// first time through, and (c) when m_build is true, feeds the items to the
// native bridge.
class MCHaikuMenuBuilderCallback : public IParseMenuCallback
{
	MCButton *m_button;
	bool m_build;

public:
	MCHaikuMenuBuilderCallback(MCButton *p_button, bool p_build)
	{
		m_button = p_button;
		m_build = p_build;
	}

	virtual bool Start(void)
	{
		if (m_build)
			s_haiku_menu_begin();
		m_button->haikuclearmenucache();
		return true;
	}

	virtual bool ProcessItem(MCMenuItem *p_menuitem)
	{
		// Cache the item on the button for haikufindaccel().
		MCMenuItem *t_copy = new MCMenuItem;
		t_copy->assignFrom(p_menuitem);
		MCMemoryResizeArray(m_button->m_haiku_item_count + 1,
							m_button->m_haiku_items,
							m_button->m_haiku_item_count);
		m_button->m_haiku_items[m_button->m_haiku_item_count - 1] = t_copy;

		// Register keyboard accelerators for pulldown menus, mirroring
		// ButtonMenuCallback::ProcessItem (button.cpp): only items with a
		// ctrl/alt modifier or a named accelerator key are registered.
		if (!m_button->m_haiku_accel_done
				&& m_button->menumode == WM_PULLDOWN && p_menuitem->accelerator != 0
				&& ((p_menuitem->modifiers & (MS_MAC_CONTROL | MS_CONTROL | MS_ALT))
					|| !MCStringIsEmpty(p_menuitem->accelerator_name)))
		{
			KeySym t_accelkey = MCKeySymToLower(p_menuitem->accelerator);
			MCstacks->addaccelerator(m_button, m_button->getstack(),
									 t_accelkey, p_menuitem->modifiers);
		}

		if (!m_build)
			return true;

		MCAutoStringRefAsUTF8String t_label_utf8;
		if (!t_label_utf8.Lock(p_menuitem->label))
			return false;

		const char *t_tag_ptr = *t_label_utf8;
		MCAutoStringRefAsUTF8String t_tag_utf8;
		if (!MCStringIsEmpty(p_menuitem->tag) && t_tag_utf8.Lock(p_menuitem->tag))
			t_tag_ptr = *t_tag_utf8;

		// Only ASCII accelerators can be shown via BMenuItem::SetShortcut.
		int32_t t_shortcut = 0;
		uint32_t t_mods = 0;
		if (p_menuitem->accelerator >= 32 && p_menuitem->accelerator < 127)
		{
			t_shortcut = MCKeySymToLower(p_menuitem->accelerator);
			t_mods = p_menuitem->modifiers;
		}

		s_haiku_menu_add_item(p_menuitem->depth, *t_label_utf8, t_tag_ptr,
							  p_menuitem->is_disabled ? 1 : 0,
							  p_menuitem->is_hilited ? 1 : 0,
							  t_shortcut, t_mods);
		return true;
	}

	virtual bool End(bool p_has_tags)
	{
		m_button->m_haiku_accel_done = true;
		m_button->menuhasitemtags = p_has_tags;
		return true;
	}
};

////////////////////////////////////////////////////////////////////////////////

Bool MCButton::haikufindmenu(bool p_just_for_accel)
{
	// Parse the menustring once: fills the item cache used by
	// haikufindaccel() and registers pulldown accelerators (via the
	// callback, gated by m_haiku_accel_done).
	if (m_haiku_item_count == 0 && !MCStringIsEmpty(menustring))
	{
		MCHaikuMenuBuilderCallback t_callback(this, false);
		MCParseMenuString(menustring, &t_callback, menumode);
	}
	return True;
}

// Free the cached parse results.
void MCButton::haikuclearmenucache(void)
{
	for (uindex_t i = 0; i < m_haiku_item_count; i++)
		delete m_haiku_items[i];
	MCMemoryDeleteArray(m_haiku_items);
	m_haiku_items = nil;
	m_haiku_item_count = 0;
}

// Equivalent of MCStack::findaccel for the native path: search the cached
// items for one whose accelerator matches the pressed key, and build the
// cascading "parent|leaf" pick string for it.
bool MCButton::haikufindaccel(uint2 p_key, MCStringRef &r_pick, bool &r_disabled)
{
	for (uindex_t i = 0; i < m_haiku_item_count; i++)
	{
		MCMenuItem *t_item = m_haiku_items[i];
		if (t_item->accelerator == 0)
			continue;
		if (MCKeySymToLower(t_item->accelerator) != p_key
				|| t_item->modifiers != MCmodifierstate)
			continue;

		// Found the item.  Its pick string is its tag (or label), prefixed
		// by the tag/label of each enclosing submenu, outermost first -
		// matching MCStack::findaccel's cascade handling and its
		// menuhastags-based tag/label choice.
		bool t_hastags = getmenuhastags();
		MCAutoStringRef t_pick;
		if (t_hastags && !MCStringIsEmpty(t_item->tag))
			/* UNCHECKED */ MCStringMutableCopy(t_item->tag, &t_pick);
		else
			/* UNCHECKED */ MCStringMutableCopy(t_item->label, &t_pick);

		int4 t_depth = t_item->depth;
		int4 t_j = (int4)i;
		while (t_depth > 0)
		{
			// Walk backwards to the nearest item at depth-1: our parent.
			while (--t_j >= 0 && m_haiku_items[t_j]->depth != t_depth - 1)
				;
			if (t_j < 0)
				break;
			MCMenuItem *t_parent = m_haiku_items[t_j];
			MCStringRef t_ptext = (t_hastags && !MCStringIsEmpty(t_parent->tag))
				? t_parent->tag : t_parent->label;
			/* UNCHECKED */ MCStringPrependNativeChar(*t_pick, '|');
			/* UNCHECKED */ MCStringPrepend(*t_pick, t_ptext);
			t_depth--;
		}

		r_pick = MCValueRetain(*t_pick);
		r_disabled = t_item->is_disabled;
		return true;
	}
	r_pick = MCValueRetain(kMCEmptyString);
	r_disabled = false;
	return false;
}

void MCButton::haikuopenmenu(void)
{
	// A click that dismissed an open menu is re-delivered to the engine as a
	// mouse-down once Go() returns; suppress the reopen it would cause so a
	// dismiss click never opens a menu.  This is intentionally broader than
	// "same button": the redelivered click can land on a different menubar
	// button (button rects are wider than their labels, and coordinates can
	// be skewed through the xlibe translation), which used to cascade - each
	// dismiss click randomly opened another menu.
	if (menumode == WM_PULLDOWN && s_haiku_menu_dismiss_info != NULL)
	{
		float t_dx, t_dy;
		uint64_t t_age;
		if (s_haiku_menu_dismiss_info(&t_dx, &t_dy, &t_age)
				&& t_age < 600000)
		{
			s_haiku_last_menu_button = NULL;
			return;
		}
	}
	s_haiku_last_menu_button = this;

	MCRectangle trect;
	int4 tmenux, tmenuy;
	tmenux = tmenuy = 0;
	switch (menumode)
	{
		case WM_COMBO:
		case WM_OPTION:
			trect = MCU_recttoroot(MCmousestackptr, rect);
			tmenux = trect.x;
			tmenuy = trect.y;
			break;
		case WM_PULLDOWN:
			trect = MCU_recttoroot(MCmousestackptr, rect);
			tmenux = trect.x;
			tmenuy = trect.y + trect.height + 1;
			break;
		case WM_CASCADE:
			trect = MCU_recttoroot(MCmousestackptr, rect);
			tmenux = trect.x + trect.width + 1;
			tmenuy = trect.y;
			break;
		case WM_POPUP:
		default:
			trect.x = MCmousex + 1;
			trect.y = MCmousey + 1;
			trect = MCU_recttoroot(MCmousestackptr, trect);
			tmenux = trect.x;
			tmenuy = trect.y;
			break;
	}

	// Release any pointer grab so the native menu window receives the
	// mouse events it needs for tracking.
	MCscreen->ungrabpointer();

	// For pulldowns the button's screen rect becomes Go()'s click-to-open
	// rect: a quick click leaves the menu open while press-drag-release
	// outside dismisses it.  Other menu modes stay sticky (keepOpen).
	if (menumode == WM_PULLDOWN && s_haiku_menu_set_open_rect != NULL)
	{
		MCRectangle troot = MCU_recttoroot(MCmousestackptr, rect);
		s_haiku_menu_set_open_rect((float)troot.x, (float)troot.y,
								   (float)troot.width, (float)troot.height);
	}
	else if (s_haiku_menu_set_open_rect != NULL)
		s_haiku_menu_set_open_rect(0, 0, 0, 0);

	// Register sibling menubar buttons so the bridge can detect the pointer
	// sliding onto them and hand control over (menu switching).
	MCButton *t_sibs[32];
	float t_sib_rects[32 * 4];
	int32_t t_nsib = 0;
	if (menumode == WM_PULLDOWN && s_haiku_menu_set_switch_rects != NULL)
	{
		MCCard *cptr = getcard();
		if (cptr != NULL)
		{
			uint2 i;
			for (cptr->count(CT_MENU, CT_UNDEFINED, NULL, i, True) ; i ; i--)
			{
				if (t_nsib >= 32)
					break;
				MCButton *bptr = (MCButton *)cptr->getnumberedchild(i, CT_MENU, CT_UNDEFINED);
				if (bptr == NULL || bptr == this)
					continue;
				if (bptr->menubutton != menubutton || bptr->parent != parent
						|| !bptr->isvisible() || bptr->isdisabled())
					continue;
				MCRectangle troot = MCU_recttoroot(MCmousestackptr, bptr->rect);
				t_sibs[t_nsib] = bptr;
				t_sib_rects[t_nsib * 4 + 0] = (float)troot.x;
				t_sib_rects[t_nsib * 4 + 1] = (float)troot.y;
				t_sib_rects[t_nsib * 4 + 2] = (float)troot.width;
				t_sib_rects[t_nsib * 4 + 3] = (float)troot.height;
				t_nsib++;
			}
		}
		s_haiku_menu_set_switch_rects(t_sib_rects, t_nsib);
	}
	else if (s_haiku_menu_set_switch_rects != NULL)
		s_haiku_menu_set_switch_rects(NULL, 0);

	// Build the native menu from the menustring.
	MCHaikuMenuBuilderCallback t_callback(this, true);
	MCParseMenuString(menustring, &t_callback, menumode);

	char t_tag[1024];
	char t_label[1024];
	int32_t t_index = 0;
	int32_t t_switch = -1;
	t_tag[0] = '\0';
	t_label[0] = '\0';

	int32_t t_picked = s_haiku_menu_go((float)tmenux, (float)tmenuy,
									 t_tag, sizeof(t_tag),
									 t_label, sizeof(t_label),
									 &t_index, &t_switch);

	// The pointer slid onto a sibling menubar button while this menu was
	// open; mirror the mfocus() menu-switch sequence on that button.
	if (!t_picked && t_switch >= 0 && t_switch < t_nsib)
	{
		MCButton *bptr = t_sibs[t_switch];
		// The watcher fired on one button, but the pointer can keep moving
		// during the Go() -> openmenu() handoff, so open the menu of the
		// sibling the pointer is over *now* rather than the stale hit.
		int2 t_mx = 0, t_my = 0;
		if (MCscreen != NULL)
			MCscreen->querymouse(t_mx, t_my);
		for (int32_t i = 0; i < t_nsib; i++)
		{
			MCRectangle tr = MCU_recttoroot(MCmousestackptr, t_sibs[i]->rect);
			if (t_mx >= tr.x && t_mx < tr.x + tr.width
					&& t_my >= tr.y && t_my < tr.y + tr.height)
			{
				bptr = t_sibs[i];
				break;
			}
		}
		bptr->message_with_args(MCM_mouse_down, menubutton);
		if (bptr->findmenu())
			bptr->openmenu(False);
		return;
	}

	if (t_picked)
	{
		setmenuhistoryprop(t_index + 1);

		if (menumode == WM_OPTION || menumode == WM_COMBO)
		{
			MCAutoStringRef t_newlabel;
			/* UNCHECKED */ MCStringCreateWithCString(t_label, &t_newlabel);
			MCValueAssign(label, *t_newlabel);
			flags |= F_LABEL;
		}

		MCAutoStringRef t_pick;
		/* UNCHECKED */ MCStringCreateWithCString(t_tag, &t_pick);

		Exec_stat es = message_with_valueref_args(MCM_menu_pick, *t_pick);
		if (es == ES_NOT_HANDLED || es == ES_PASS)
			message_with_args(MCM_mouse_up, menubutton);
	}
	else if (menumode == WM_OPTION || menumode == WM_COMBO)
	{
		message_with_args(MCM_mouse_release, menubutton);
	}

	state &= ~(CS_MFOCUSED | CS_ARMED | CS_HILITED);
	if (menumode == WM_OPTION || menumode == WM_COMBO)
		layer_redrawall();
}

////////////////////////////////////////////////////////////////////////////////

// Native tooltip entry points (called from tooltip.cpp).
void MCHaikuTooltipShow(int32_t p_x, int32_t p_y, MCStringRef p_text)
{
	if (!MCHaikuNativeMenusAvailable() || s_haiku_tooltip_show == NULL)
		return;
	MCAutoStringRefAsUTF8String t_text;
	if (!t_text.Lock(p_text))
		return;
	s_haiku_tooltip_show((float)p_x, (float)p_y, *t_text);
}

void MCHaikuTooltipHide(void)
{
	if (s_haiku_tooltip_hide != NULL)
		s_haiku_tooltip_hide();
}

#endif // __HAIKU__
