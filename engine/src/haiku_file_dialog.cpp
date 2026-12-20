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

  This file implements native Haiku file dialogs (BFilePanel) as a
  replacement for the GTK file chooser on Haiku.  The GTK file dialog
  has multiple issues on Haiku's Xlibe (XKB, fonts, text rendering).
  Using BFilePanel gives us the native Haiku look-and-feel and avoids
  all GTK/Xlibe compatibility problems.
*/

#if defined(__HAIKU__)

// We intentionally do NOT include the LiveCode "prefix.h" here because
// it pulls in engine headers that conflict with Haiku's Application Kit
// headers (e.g. Object, Etch, Object_pos).  We only need a few MC string
// types and macros, which we forward-declare or include minimally.

#include <stdio.h>
#include <string.h>
#include <stdlib.h>

#include <Application.h>
#include <Alert.h>
#include <Handler.h>
#include <Looper.h>
#include <Message.h>
#include <Messenger.h>
#include <FilePanel.h>
#include <Entry.h>
#include <Path.h>

// -----------------------------------------------------------------------------

// A BLooper that hosts the file dialog handler and runs its own message
// loop.  This is necessary because the BApplication's looper (Xlibe's
// thread) doesn't process Haiku messages while we're blocked waiting
// for the dialog result.
class HaikuFileDialogLooper : public BLooper
{
public:
    HaikuFileDialogLooper()
        : BLooper("HaikuFileDialogLooper", B_NORMAL_PRIORITY),
          m_done(false),
          m_cancelled(false),
          m_path(NULL)
    {
    }

    ~HaikuFileDialogLooper()
    {
        if (m_path != NULL)
            free(m_path);
    }

    virtual void MessageReceived(BMessage *message)
    {
        switch (message->what)
        {
            case B_REFS_RECEIVED:
            {
                entry_ref ref;
                if (message->FindRef("refs", 0, &ref) == B_OK)
                {
                    BPath path(&ref);
                    if (path.InitCheck() == B_OK)
                        m_path = strdup(path.Path());
                }
                m_done = true;
                break;
            }
            case B_SAVE_REQUESTED:
            {
                entry_ref dirRef;
                const char *leafName = NULL;
                if (message->FindRef("directory", &dirRef) == B_OK &&
                    message->FindString("name", &leafName) == B_OK)
                {
                    BPath dirPath(&dirRef);
                    if (dirPath.InitCheck() == B_OK)
                    {
                        BPath fullPath;
                        fullPath.SetTo(dirPath.Path(), leafName);
                        if (fullPath.InitCheck() == B_OK)
                            m_path = strdup(fullPath.Path());
                    }
                }
                m_done = true;
                break;
            }
            case B_CANCEL:
                // The panel sends B_CANCEL after B_SAVE_REQUESTED/B_REFS_RECEIVED
                // when hideWhenDone is true.  Ignore it if we already have a result.
                if (!m_done)
                {
                    m_cancelled = true;
                    m_done = true;
                }
                break;
            default:
                BLooper::MessageReceived(message);
                break;
        }
    }

    virtual bool QuitRequested()
    {
        // Don't allow the looper to quit until we're done
        return m_done;
    }

    bool IsDone() const { return m_done; }
    bool WasCancelled() const { return m_cancelled; }
    const char *GetPath() const { return m_path; }

private:
    bool m_done;
    bool m_cancelled;
    char *m_path;
};

// -----------------------------------------------------------------------------

// Run a native Haiku file panel modally and return the selected path.
// Returns true if a path was selected, false if cancelled.
static bool haiku_run_file_panel(bool p_save, const char *p_title,
                                  const char *p_initial_path,
                                  char *&r_path)
{
    r_path = NULL;

    // Create our own BLooper to receive the file panel's messages.
    // The BApplication's looper (Xlibe's thread) doesn't process Haiku
    // messages, so we can't use it.
    HaikuFileDialogLooper *looper = new HaikuFileDialogLooper();
    looper->Run();

    // Give the looper time to start its message loop
    snooze(100000); // 100ms

    BMessenger messenger(looper);

    // Create the file panel
    BFilePanel *panel = new BFilePanel(
        p_save ? B_SAVE_PANEL : B_OPEN_PANEL,
        &messenger,
        NULL,           // directory (use default)
        0,              // nodeFlavors
        false,          // allowMultipleSelection
        NULL,           // message
        NULL,           // refFilter
        false,          // modal
        true            // hideWhenDone
    );

    // Set the panel directory if an initial path was provided
    if (p_initial_path != NULL && p_initial_path[0] != '\0')
    {
        if (p_save)
        {
            BEntry entry(p_initial_path);
            if (entry.InitCheck() == B_OK && entry.Exists())
            {
                panel->SetPanelDirectory(&entry);
            }
            else
            {
                BPath path(p_initial_path);
                if (path.InitCheck() == B_OK)
                {
                    BPath parent;
                    if (path.GetParent(&parent) == B_OK)
                    {
                        panel->SetPanelDirectory(parent.Path());
                        panel->SetSaveText(path.Leaf());
                    }
                }
            }
        }
        else
        {
            BEntry entry(p_initial_path);
            if (entry.InitCheck() == B_OK)
                panel->SetPanelDirectory(&entry);
        }
    }

    // Show the panel
    panel->Show();

    // Wait for the looper to signal completion.  Our looper runs in its
    // own thread and processes the file panel's messages.
    while (!looper->IsDone())
        snooze(50000); // 50ms

    // Clean up
    delete panel;

    bool result = false;
    if (!looper->WasCancelled() && looper->GetPath() != NULL)
    {
        r_path = strdup(looper->GetPath());
        result = true;
    }

    // Quit the looper
    looper->PostMessage(B_QUIT_REQUESTED);
    snooze(100000); // Give it time to quit

    return result;
}

// -----------------------------------------------------------------------------

extern "C" {

bool haiku_show_file_dialog(const char *p_title, const char *p_initial,
                              bool p_save, char **r_path)
{
    if (r_path == NULL)
        return false;
    *r_path = NULL;

    char *path = NULL;
    bool ok = haiku_run_file_panel(p_save, p_title, p_initial, path);

    if (!ok || path == NULL)
        return false;

    *r_path = path;
    return true;
}

bool haiku_show_folder_dialog(const char *p_title, const char *p_initial,
                                char **r_path)
{
    if (r_path == NULL)
        return false;
    *r_path = NULL;

    // Create our own BLooper
    HaikuFileDialogLooper *looper = new HaikuFileDialogLooper();
    looper->Run();

    BMessenger messenger(looper);

    BFilePanel *panel = new BFilePanel(
        B_OPEN_PANEL,
        &messenger,
        NULL,                   // directory
        B_DIRECTORY_NODE,       // nodeFlavors - directories only
        false,                  // allowMultipleSelection
        NULL,                   // message
        NULL,                   // refFilter
        false,                  // modal
        true                    // hideWhenDone
    );

    if (p_initial != NULL && p_initial[0] != '\0')
    {
        BEntry entry(p_initial);
        if (entry.InitCheck() == B_OK)
            panel->SetPanelDirectory(&entry);
    }

    panel->Show();

    while (!looper->IsDone())
        snooze(50000);

    delete panel;

    bool result = false;
    if (!looper->WasCancelled() && looper->GetPath() != NULL)
    {
        *r_path = strdup(looper->GetPath());
        result = true;
    }

    looper->PostMessage(B_QUIT_REQUESTED);
    snooze(100000);

    return result;
}

// Show a native modal information alert.  BAlert::Go() handles its own
// event dispatch internally, so no extra looper is needed.  Used in
// place of GTK dialogs, which crash under Xlibe when the GTK port's
// key hash handles a keypress.
void haiku_show_alert(const char *p_title, const char *p_message)
{
    if (p_title == NULL || p_message == NULL)
        return;
    // BAlert::Go() deletes the object itself when the alert is dismissed,
    // so it must be heap-allocated, never stack-allocated.
    BAlert *t_alert = new BAlert(p_title, p_message, "OK");
    t_alert->Go();
}

} // extern "C"

#endif // __HAIKU__
