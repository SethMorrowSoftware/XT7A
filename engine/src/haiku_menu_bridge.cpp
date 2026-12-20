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

  This file implements native Haiku menus (BPopUpMenu) and tooltips
  (borderless BWindow) for the Haiku port.  The engine's X11/GTK menu
  and tooltip windows go through xlibe, which exhibits a visible black
  pre-fill frame before the first engine blit reaches the window
  (a window-reveal vs. first-update race in the app_server that cannot
  be eliminated from the client side).  Native BMenu/BWindow objects
  paint their content in the window's own thread during the first
  update pass, so no intermediate black frame is ever composited.

  As with haiku_file_dialog.cpp, this lives in a separate shared
  library (libhaiku_menus.so) because the Haiku Interface Kit headers
  conflict with the engine's prefix.h.  The engine accesses this via
  dlopen/dlsym through a small C API.
*/

#if defined(__HAIKU__)

#include <stdio.h>
#include <string.h>
#include <stdlib.h>

#include <Application.h>
#include <Font.h>
#include <InterfaceDefs.h>
#include <List.h>
#include <Menu.h>
#include <MenuItem.h>
#include <Message.h>
#include <PopUpMenu.h>
#include <Screen.h>
#include <SeparatorItem.h>
#include <String.h>
#include <View.h>
#include <Window.h>
#include <kernel/OS.h>

// ---------------------------------------------------------------------------
// Menu building state
//
// The engine walks the parsed menustring depth-first, calling
// haiku_menu_add_item() for each entry.  Depth transitions are handled here:
// when the depth increases, the most recently added item on the current menu
// is converted into a submenu holder (BMenuItem wrapping a new BMenu).
// ---------------------------------------------------------------------------

#define HAIKU_MENU_MAX_DEPTH 31

// Message 'what' stamped on every selectable item.  The payload carries the
// LiveCode tag/label strings so a picked item can be mapped back to the value
// the engine expects for menuPick.
#define HAIKU_MENU_MSG_PICK 'LCpk'

// Live pointer tracking.  get_mouse() reports stale coordinates for this
// process under xlibe while a menu tracks, and B_MOUSE_MOVED never reaches
// the menu view or message filters during Go() (BMenu's tracking loop reads
// it straight off the window's queue).  The engine has a working pointer
// source through its own xlibe path, so it registers a query callback here.
typedef void (*haiku_menu_pointer_query_fn)(float *x, float *y, uint32_t *btns);
static haiku_menu_pointer_query_fn s_pointer_query = NULL;

// Fetch the current pointer position/buttons from the engine callback when
// registered, else fall back to get_mouse().
static void menu_pointer_get(BPoint &r_pt, uint32 &r_btns)
{
	if (s_pointer_query != NULL)
	{
		float t_x = 0, t_y = 0;
		uint32_t t_b = 0;
		s_pointer_query(&t_x, &t_y, &t_b);
		r_pt = BPoint(t_x, t_y);
		r_btns = t_b;
		return;
	}
	get_mouse(&r_pt, &r_btns);
}

static BPopUpMenu *s_menu = NULL;

static BMenu *s_menu_stack[HAIKU_MENU_MAX_DEPTH];
static BMenuItem *s_last_item[HAIKU_MENU_MAX_DEPTH];
static int s_menu_depth = 0;

// ---------------------------------------------------------------------------
// Menu tracking state
//
// BPopUpMenu::Go() runs a modal tracking loop in this thread, so the engine
// never sees mouse events while a menu is open.  To implement menubar
// slide-across (dragging onto a neighbouring menubar button switches menus),
// a watcher thread polls get_mouse() while Go() runs; when the pointer enters
// a registered sibling rect the menu is cancelled and the sibling index is
// reported back to the engine, which opens that button's menu instead.
//
// haiku_menu_set_open_rect() supplies the menubar button's screen rect as
// Go()'s clickToOpen rect: a quick click inside it leaves the menu open
// (sticky), while press-drag-release outside dismisses it.
//
// haiku_menu_dismiss_info() records where the pointer was when Go() returned
// without a pick, so the engine can tell a dismiss-click on the same menubar
// button (which is re-delivered as a mouse-down that would reopen the menu)
// from a genuine fresh click.
// ---------------------------------------------------------------------------

#define HAIKU_MENU_MAX_SWITCH 32

static BRect s_open_rect(0, 0, -1, -1);
static BRect s_menubar_band(0, 0, -1, -1);
static float s_switch_xywh[HAIKU_MENU_MAX_SWITCH * 4];
static int32_t s_switch_count = 0;

// Recompute the menubar band: the bounding box of the opening button and all
// sibling buttons.  The pointer inside this band is "in menu navigation" -
// gaps between buttons and empty space within the row must not count as
// leaving the menu (otherwise slide-across dies mid-drag).
static void menubar_band_update(void)
{
	BRect t_band;
	bool t_have = false;
	if (s_open_rect.IsValid())
	{
		t_band = s_open_rect;
		t_have = true;
	}
	for (int32_t i = 0; i < s_switch_count; i++)
	{
		float *t_r = &s_switch_xywh[i * 4];
		BRect t_rc(t_r[0], t_r[1], t_r[0] + t_r[2] - 1, t_r[1] + t_r[3] - 1);
		if (t_have)
			t_band = t_band | t_rc;
		else
			t_band = t_rc;
		t_have = true;
	}
	s_menubar_band = t_have ? t_band : BRect(0, 0, -1, -1);
}
static volatile int32_t s_switch_hit = -1;
static volatile bool s_watch_run = false;

static bigtime_t s_dismiss_time = 0;
static float s_dismiss_x = 0;
static float s_dismiss_y = 0;
static bool s_dismiss_valid = false;

// Cancel the modal menu as if Escape was pressed.
static void menu_post_escape(void)
{
	if (s_menu != NULL && s_menu->Window() != NULL)
	{
		BMessage t_esc(B_KEY_DOWN);
		t_esc.AddInt64("when", system_time());
		t_esc.AddInt32("key", 0x01);
		t_esc.AddInt32("raw_char", B_ESCAPE);
		t_esc.AddInt32("modifiers", 0);
		t_esc.AddString("bytes", "\x1b");
		s_menu->Window()->PostMessage(&t_esc);
	}
}

// True while the pointer is inside the menubar button that opened the menu
// or inside the window of any menu we built (covers open submenus: each
// BMenu in s_menu_stack reports its own BMenuWindow once it is attached).
static bool menu_pointer_inside(const BPoint &p_pt)
{
	if (s_open_rect.IsValid() && s_open_rect.Contains(p_pt))
		return true;
	if (s_menubar_band.IsValid() && s_menubar_band.Contains(p_pt))
		return true;
	for (int i = 0; i <= s_menu_depth; i++)
	{
		BMenu *t_menu = s_menu_stack[i];
		if (t_menu == NULL)
			continue;
		BWindow *t_win = t_menu->Window();
		if (t_win != NULL && t_win->Frame().Contains(p_pt))
			return true;
	}
	return false;
}

static int32 menu_watch_thread(void *)
{
	// Auto-dismiss state: once the pointer has stayed outside every menu
	// window (and the opening menubar button) with no button held for the
	// grace period, the menu is cancelled as if the user pressed Escape.
	// While a button is held the pointer may legitimately roam outside
	// (press-drag-release tracking), so the counter only runs when the
	// pointer is up.
	int32_t t_outside_us = 0;
	const int32_t k_dismiss_grace_us = 600000;
	const int32_t k_poll_us = 15000;

	while (s_watch_run)
	{
		BPoint t_pt;
		uint32 t_btns;
		menu_pointer_get(t_pt, t_btns);
		for (int32_t i = 0; i < s_switch_count; i++)
		{
			float *t_r = &s_switch_xywh[i * 4];
			if (t_pt.x >= t_r[0] && t_pt.x < t_r[0] + t_r[2]
					&& t_pt.y >= t_r[1] && t_pt.y < t_r[1] + t_r[3])
			{
				s_switch_hit = i;
				s_watch_run = false;
				menu_post_escape();
				return B_OK;
			}
		}

		bool t_inside = menu_pointer_inside(t_pt);
		if (t_btns == 0 && !t_inside)
		{
			t_outside_us += k_poll_us;
			if (t_outside_us >= k_dismiss_grace_us)
			{
				s_watch_run = false;
				menu_post_escape();
				return B_OK;
			}
		}
		else
			t_outside_us = 0;

		snooze(k_poll_us);
	}
	return B_OK;
}

extern "C" {

void haiku_menu_set_open_rect(float x, float y, float w, float h)
{
	if (w > 0 && h > 0)
		s_open_rect = BRect(x, y, x + w - 1, y + h - 1);
	else
		s_open_rect = BRect(0, 0, -1, -1);
	menubar_band_update();
}

void haiku_menu_set_switch_rects(const float *rects, int32_t count)
{
	s_switch_count = count > HAIKU_MENU_MAX_SWITCH ? HAIKU_MENU_MAX_SWITCH : (count < 0 ? 0 : count);
	if (s_switch_count > 0)
		memcpy(s_switch_xywh, rects, s_switch_count * 4 * sizeof(float));
	menubar_band_update();
}

int32_t haiku_menu_dismiss_info(float *x_out, float *y_out, uint64_t *age_us_out)
{
	if (!s_dismiss_valid)
		return 0;
	if (x_out != NULL)
		*x_out = s_dismiss_x;
	if (y_out != NULL)
		*y_out = s_dismiss_y;
	if (age_us_out != NULL)
		*age_us_out = (uint64_t)(system_time() - s_dismiss_time);
	return 1;
}

// The engine registers its own pointer-query source (xlibe path) because
// get_mouse() is stale for this process during menu tracking.
void haiku_menu_set_pointer_query(haiku_menu_pointer_query_fn fn)
{
	s_pointer_query = fn;
}

}

static void haiku_menu_free_state(void)
{
	if (s_menu != NULL)
	{
		delete s_menu;
		s_menu = NULL;
	}
	s_menu_depth = 0;
	for (int i = 0; i < HAIKU_MENU_MAX_DEPTH; i++)
	{
		s_menu_stack[i] = NULL;
		s_last_item[i] = NULL;
	}
}

// Convert the last item on the top menu into a submenu holder and descend
// into the new submenu.
static void haiku_menu_push(void)
{
	if (s_menu_depth >= HAIKU_MENU_MAX_DEPTH - 1)
		return;

	BMenu *t_top = s_menu_stack[s_menu_depth];
	BMenuItem *t_parent = s_last_item[s_menu_depth];

	// If the parent menu is empty, add a disabled placeholder to carry the
	// submenu (mirrors MCMenuBuilderCallback::PushNewMenu's empty-item case).
	if (t_parent == NULL)
	{
		t_parent = new BMenuItem("(empty)", (BMessage *)NULL);
		t_parent->SetEnabled(false);
		t_top->AddItem(t_parent);
	}

	BMenu *t_sub = new BMenu(t_parent->Label() != NULL ? t_parent->Label() : "");

	int32_t t_index = t_top->IndexOf(t_parent);
	t_top->RemoveItem(t_parent);

	BMenuItem *t_holder = new BMenuItem(t_sub);
	t_holder->SetEnabled(t_parent->IsEnabled());
	t_holder->SetMarked(t_parent->IsMarked());
	// Keep the parent's tag on the holder so picked items can build the
	// cascading "parent|leaf" pick string the engine expects.
	if (t_parent->Message() != NULL)
		t_holder->SetMessage(new BMessage(*t_parent->Message()));
	t_top->AddItem(t_holder, t_index < 0 ? t_top->CountItems() : t_index);
	delete t_parent;

	s_last_item[s_menu_depth] = t_holder;
	s_menu_stack[++s_menu_depth] = t_sub;
	s_last_item[s_menu_depth] = NULL;
}

// ---------------------------------------------------------------------------
// Native tooltip
// ---------------------------------------------------------------------------

class MCHaikuTipView : public BView
{
public:
	MCHaikuTipView(BRect frame, const char *p_text)
		: BView(frame, "tipview", B_FOLLOW_ALL, B_WILL_DRAW),
		  m_lines()
	{
		SetViewColor(ui_color(B_TOOL_TIP_BACKGROUND_COLOR));
		SetFont(be_plain_font);

		// Split the text into lines
		BString t_text(p_text != NULL ? p_text : "");
		int32 t_from = 0;
		while (true)
		{
			int32 t_nl = t_text.FindFirst('\n', t_from);
			BString *t_line = new BString();
			if (t_nl < 0)
				t_text.CopyInto(*t_line, t_from, t_text.Length() - t_from);
			else
				t_text.CopyInto(*t_line, t_from, t_nl - t_from);
			m_lines.AddItem(t_line);
			if (t_nl < 0)
				break;
			t_from = t_nl + 1;
		}
	}

	virtual ~MCHaikuTipView()
	{
		for (int32 i = 0; i < m_lines.CountItems(); i++)
			delete (BString *)m_lines.ItemAt(i);
	}

	virtual void Draw(BRect)
	{
		SetHighColor(ViewColor());
		FillRect(Bounds());

		SetHighColor(0, 0, 0);
		font_height fh;
		GetFontHeight(&fh);
		float t_fheight = fh.ascent + fh.descent + fh.leading;
		float t_y = 3.0f + fh.ascent;
		for (int32 i = 0; i < m_lines.CountItems(); i++)
		{
			BString *t_line = (BString *)m_lines.ItemAt(i);
			DrawString(t_line->String(), BPoint(6.0f, t_y));
			t_y += t_fheight + 2.0f;
		}
	}

private:
	BList m_lines;
};

class MCHaikuTipWindow : public BWindow
{
public:
	MCHaikuTipWindow(BRect frame, const char *p_text)
		: BWindow(frame, "tooltip", B_NO_BORDER_WINDOW_LOOK,
			B_FLOATING_ALL_WINDOW_FEEL,
			B_NOT_CLOSABLE | B_NOT_ZOOMABLE | B_NOT_RESIZABLE
				| B_NOT_MINIMIZABLE | B_AVOID_FOCUS | B_AVOID_FRONT)
	{
		BRect t_bounds(0, 0, frame.Width(), frame.Height());
		AddChild(new MCHaikuTipView(t_bounds, p_text));
	}
};

static MCHaikuTipWindow *s_tip_window = NULL;

extern "C" void haiku_tooltip_hide(void);

// Measure the tooltip text and return its pixel size.
static void haiku_tooltip_measure(const char *p_text, float &r_width, float &r_height)
{
	BFont t_font(be_plain_font);
	font_height fh;
	t_font.GetHeight(&fh);
	float t_fheight = fh.ascent + fh.descent + fh.leading;

	float t_max = 0.0f;
	int32_t t_lines = 0;
	BString t_text(p_text != NULL ? p_text : "");
	int32 t_from = 0;
	while (true)
	{
		int32 t_nl = t_text.FindFirst('\n', t_from);
		BString t_line;
		if (t_nl < 0)
			t_text.CopyInto(t_line, t_from, t_text.Length() - t_from);
		else
			t_text.CopyInto(t_line, t_from, t_nl - t_from);
		float t_w = t_font.StringWidth(t_line.String());
		if (t_w > t_max)
			t_max = t_w;
		t_lines++;
		if (t_nl < 0)
			break;
		t_from = t_nl + 1;
	}

	r_width = t_max + 12.0f;
	r_height = t_lines * (t_fheight + 2.0f) + 6.0f;
}

// ---------------------------------------------------------------------------

extern "C" {

// Begin building a new popup menu.  Discards any previously built menu.
void haiku_menu_begin(void)
{
	haiku_menu_free_state();
	s_menu = new BPopUpMenu("livecode_menu");
	s_menu_stack[0] = s_menu;
	s_last_item[0] = NULL;
	s_menu_depth = 0;
}

// Add one item at the given depth.  label "-" is a separator.  tag is the
// LiveCode item tag (falls back to the label on the engine side).  disabled
// and marked carry the engine's item state.  shortcut_char is an ASCII key
// (0 = none) and shortcut_mods is a LiveCode MS_* modifier mask, mapped here
// to B_* modifiers for display via BMenuItem::SetShortcut.
void haiku_menu_add_item(int32_t depth, const char *label, const char *tag,
						 int32_t disabled, int32_t marked,
						 int32_t shortcut_char, uint32_t shortcut_mods)
{
	if (s_menu == NULL)
		return;

	while (depth > s_menu_depth)
	{
		int t_before = s_menu_depth;
		haiku_menu_push();
		if (s_menu_depth == t_before)
			break; // depth cap reached
	}
	while (depth < s_menu_depth)
		s_menu_depth--;

	BMenu *t_top = s_menu_stack[s_menu_depth];

	if (label == NULL)
		label = "";

	if (strcmp(label, "-") == 0)
	{
		t_top->AddSeparatorItem();
		s_last_item[s_menu_depth] = NULL;
		return;
	}

	BMessage *t_msg = new BMessage(HAIKU_MENU_MSG_PICK);
	t_msg->AddString("tag", tag != NULL ? tag : label);
	t_msg->AddString("label", label);
	t_msg->AddInt32("index", t_top->CountItems());

	BMenuItem *t_item = new BMenuItem(label, t_msg);
	t_item->SetEnabled(!disabled);
	if (marked)
		t_item->SetMarked(true);

	// Show the accelerator hint next to the item.  The mapping mirrors
	// xlibe's _x_get_button_state() (patched: B_CONTROL->ControlMask,
	// B_COMMAND->Mod1Mask) so the same physical keys trigger the
	// shortcut whether the menu is open or closed:
	//   MS_CONTROL (LC "ctrl")  -> B_CONTROL_KEY  (physical Ctrl)
	//   MS_MOD1 (LC "alt")      -> B_COMMAND_KEY  (physical Alt)
	// B_NO_COMMAND_KEY suppresses SetShortcut's implicit B_COMMAND_KEY
	// for shortcuts that don't specify alt.
	if (shortcut_char > 0)
	{
		// B_NO_COMMAND_KEY's value: Haiku R1/beta5's headers do not have it
		// yet (its BMenuItem ignores the bit and adds B_COMMAND_KEY, as before)
		uint32_t t_be_mods = 0x00010000;
		if (shortcut_mods & 0x01)
			t_be_mods |= B_SHIFT_KEY;
		if (shortcut_mods & 0x02)
			t_be_mods |= B_CONTROL_KEY;
		if (shortcut_mods & 0x04)
			t_be_mods |= B_COMMAND_KEY;
		if (shortcut_mods & 0x08)
			t_be_mods |= B_OPTION_KEY;
		t_item->SetShortcut((char)shortcut_char, t_be_mods);
	}

	t_top->AddItem(t_item);

	s_last_item[s_menu_depth] = t_item;
}

// Show the menu at screen position (x, y) and block until the user picks an
// item or dismisses it.  On a pick, copies the item's full cascading pick
// string ("parent|leaf") into tag_out, the leaf label into label_out, the
// leaf's index within its menu into index_out, and returns 1.  Returns 0 if
// the menu was dismissed.
int32_t haiku_menu_go(float x, float y,
					  char *tag_out, int32_t tag_len,
					  char *label_out, int32_t label_len,
					  int32_t *index_out,
					  int32_t *switch_out)
{
	if (s_menu == NULL)
		return 0;

	if (tag_out != NULL && tag_len > 0)
		tag_out[0] = '\0';
	if (label_out != NULL && label_len > 0)
		label_out[0] = '\0';
	if (index_out != NULL)
		*index_out = 0;
	if (switch_out != NULL)
		*switch_out = -1;

	s_switch_hit = -1;
	s_dismiss_valid = false;
	s_watch_run = true;

	thread_id t_watch = -1;
	if (s_watch_run)
	{
		t_watch = spawn_thread(&menu_watch_thread, "menuwatch",
							   B_NORMAL_PRIORITY, NULL);
		resume_thread(t_watch);
	}

	BMenuItem *t_item;
	if (s_open_rect.IsValid())
		t_item = s_menu->Go(BPoint(x, y), false, false, s_open_rect, false);
	else
		t_item = s_menu->Go(BPoint(x, y), false, true, false);

	s_watch_run = false;
	if (t_watch >= 0)
	{
		status_t t_junk;
		wait_for_thread(t_watch, &t_junk);
	}

	if (t_item == NULL && s_switch_hit < 0)
	{
		BPoint t_pt;
		uint32 t_btns;
		menu_pointer_get(t_pt, t_btns);
		s_dismiss_x = t_pt.x;
		s_dismiss_y = t_pt.y;
		s_dismiss_time = system_time();
		s_dismiss_valid = true;
	}

	if (switch_out != NULL)
		*switch_out = s_switch_hit;

	int32_t t_picked = 0;
	if (t_item != NULL)
	{
		t_picked = 1;
		const BMessage *t_msg = t_item->Message();

		const char *t_tag = t_msg != NULL ? t_msg->FindString("tag") : NULL;
		const char *t_label = t_msg != NULL ? t_msg->FindString("label") : NULL;
		if (t_tag == NULL)
			t_tag = t_item->Label();
		if (t_label == NULL)
			t_label = t_item->Label();

		// Build the cascading pick string by walking up the submenu chain,
		// prepending each ancestor's tag (matching docascade's "parent|leaf").
		BString t_pick(t_tag != NULL ? t_tag : "");
		BMenuItem *t_cur = t_item;
		while (true)
		{
			BMenu *t_parent_menu = t_cur->Menu();
			if (t_parent_menu == NULL)
				break;
			BMenuItem *t_super = t_parent_menu->Superitem();
			if (t_super == NULL)
				break;
			const BMessage *t_smsg = t_super->Message();
			const char *t_stag = t_smsg != NULL ? t_smsg->FindString("tag") : NULL;
			if (t_stag == NULL)
				t_stag = t_super->Label();
			if (t_stag != NULL)
			{
				t_pick.Prepend("|");
				t_pick.Prepend(t_stag);
			}
			t_cur = t_super;
		}

		if (tag_out != NULL && tag_len > 0)
		{
			strncpy(tag_out, t_pick.String(), tag_len - 1);
			tag_out[tag_len - 1] = '\0';
		}
		if (label_out != NULL && label_len > 0)
		{
			strncpy(label_out, t_label, label_len - 1);
			label_out[label_len - 1] = '\0';
		}
		if (index_out != NULL && t_msg != NULL)
			*index_out = t_msg->GetInt32("index", 0);
	}

	haiku_menu_free_state();
	return t_picked;
}

// Discard a built-but-never-shown menu.
void haiku_menu_discard(void)
{
	haiku_menu_free_state();
}

// Show a native tooltip at screen position (x, y).  Replaces any visible tip.
void haiku_tooltip_show(float x, float y, const char *utf8_text)
{
	haiku_tooltip_hide();

	if (be_app == NULL || utf8_text == NULL || utf8_text[0] == '\0')
		return;

	float t_width, t_height;
	haiku_tooltip_measure(utf8_text, t_width, t_height);

	// Keep the tip on screen horizontally
	BRect t_screen(0, 0, 1024, 768); // sane fallback
	{
		BScreen t_screen_obj;
		if (t_screen_obj.IsValid())
			t_screen = t_screen_obj.Frame();
	}
	if (x + t_width > t_screen.right)
		x = t_screen.right - t_width;
	if (x < 0)
		x = 0;
	if (y + t_height > t_screen.bottom)
		y = y - t_height - 20.0f;
	if (y < 0)
		y = 0;

	BRect t_frame(x, y, x + t_width, y + t_height);
	s_tip_window = new MCHaikuTipWindow(t_frame, utf8_text);
	s_tip_window->Show();
}

// Hide the native tooltip if visible.
void haiku_tooltip_hide(void)
{
	if (s_tip_window == NULL)
		return;
	MCHaikuTipWindow *t_win = s_tip_window;
	s_tip_window = NULL;
	t_win->Lock();
	t_win->Quit();
}

} // extern "C"

#endif // __HAIKU__
