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

  This file implements a native Haiku color selection dialog using
  BColorControl inside a BWindow.  This replaces the GTK
  GtkColorSelectionDialog which has rendering issues on Haiku's Xlibe.
*/

#if defined(__HAIKU__)

#include <stdio.h>
#include <string.h>
#include <stdlib.h>

#include <Application.h>
#include <Handler.h>
#include <Looper.h>
#include <Message.h>
#include <Messenger.h>
#include <Window.h>
#include <View.h>
#include <Button.h>
#include <ColorControl.h>
#include <GroupLayout.h>
#include <LayoutBuilder.h>
#include <Rect.h>
#include <Point.h>
#include <Screen.h>

// -----------------------------------------------------------------------------

enum {
    MSG_OK = 'ok',
    MSG_CANCEL = 'can',
};

// BWindow is itself a BLooper, so it runs its own message loop when
// Show() is called.  We don't need a separate looper — just create the
// window, show it, and poll IsDone() from the main thread.
class HaikuColorWindow : public BWindow
{
public:
    HaikuColorWindow(const char *p_title, uint8_t p_r, uint8_t p_g, uint8_t p_b)
        : BWindow(BRect(0, 0, 300, 200), p_title, B_MODAL_WINDOW,
                  B_CURRENT_WORKSPACE, B_AVOID_FRONT | B_AVOID_FOCUS)
        , m_done(false)
        , m_cancelled(false)
        , m_color({p_r, p_g, p_b, 255})
    {
        // Center on screen
        BRect screen_frame = BScreen().Frame();
        BRect win_frame = Frame();
        float x = (screen_frame.Width() - win_frame.Width()) / 2;
        float y = (screen_frame.Height() - win_frame.Height()) / 2;
        MoveTo(x, y);

        // Create the color-control
        rgb_color initial;
        initial.red = p_r;
        initial.green = p_g;
        initial.blue = p_b;
        initial.alpha = 255;

        m_color_control = new BColorControl(BPoint(10, 10),
            B_CELLS_32x8, 8.0, "color_control");
        m_color_control->SetValue(initial);

        // Create OK and Cancel buttons
        m_ok_button = new BButton("ok", "OK", new BMessage(MSG_OK));
        m_cancel_button = new BButton("cancel", "Cancel",
            new BMessage(MSG_CANCEL));

        m_ok_button->MakeDefault(true);

        // Build the layout
        BLayoutBuilder::Group<>(this, B_VERTICAL, 0)
            .Add(m_color_control)
            .AddGroup(B_HORIZONTAL, 0)
                .AddGlue()
                .Add(m_cancel_button)
                .Add(m_ok_button)
            .End()
            .SetInsets(10, 10, 10, 10);

        ResizeToPreferred();
    }

    virtual void MessageReceived(BMessage *message)
    {
        switch (message->what)
        {
            case MSG_OK:
            {
                rgb_color c = m_color_control->ValueAsColor();
                m_color.red = c.red;
                m_color.green = c.green;
                m_color.blue = c.blue;
                m_cancelled = false;
                m_done = true;
                PostMessage(B_QUIT_REQUESTED);
                break;
            }
            case MSG_CANCEL:
                m_cancelled = true;
                m_done = true;
                PostMessage(B_QUIT_REQUESTED);
                break;
            default:
                BWindow::MessageReceived(message);
                break;
        }
    }

    virtual bool QuitRequested()
    {
        m_done = true;
        return true;
    }

    bool IsDone() const { return m_done; }
    bool WasCancelled() const { return m_cancelled; }

    void GetColor(uint8_t &r_r, uint8_t &r_g, uint8_t &r_b) const
    {
        r_r = m_color.red;
        r_g = m_color.green;
        r_b = m_color.blue;
    }

private:
    BColorControl *m_color_control;
    BButton *m_ok_button;
    BButton *m_cancel_button;
    bool m_done;
    bool m_cancelled;
    rgb_color m_color;
};

// -----------------------------------------------------------------------------

extern "C" bool haiku_show_color_dialog(const char *p_title,
    uint8_t p_r, uint8_t p_g, uint8_t p_b,
    bool *r_chosen, uint8_t *r_red, uint8_t *r_green, uint8_t *r_blue)
{
    if (p_title == NULL)
        p_title = "Choose Color";

    // Create and show the window.  BWindow runs its own message loop
    // in its own thread when Show() is called, so we can poll IsDone()
    // from the main thread without any Lock/Unlock.
    HaikuColorWindow *window = new HaikuColorWindow(p_title, p_r, p_g, p_b);
    window->Show();

    // Poll for completion (same pattern as haiku_file_dialog.cpp)
    while (!window->IsDone())
        snooze(50000); // 50ms

    bool cancelled = window->WasCancelled();
    uint8_t red, green, blue;
    window->GetColor(red, green, blue);

    // The window has already quit itself via PostMessage(B_QUIT_REQUESTED).
    // Give it time to clean up.
    snooze(100000); // 100ms

    if (cancelled)
    {
        *r_chosen = false;
        return true;
    }

    *r_chosen = true;
    *r_red = red;
    *r_green = green;
    *r_blue = blue;
    return true;
}

#endif // __HAIKU__
