# todoodoo

Todoodoo is a desktop task list for a single UTF-8 text file. Copy the
executable into a project and launch it to open `todo.txt` beside it. If the file
is missing, saving a task or choosing an explicit theme creates it. Drop a
different file onto the window or pass its path as the first argument to open it.

```text
dark mode
? Write the release notes
* Check the Windows build
$ Update the screenshots
```

The first character marks a task as new (`?`), in progress (`*`), or completed
(`$`). New and in-progress tasks appear together in file order. Completed tasks
are hidden by default and kept in the file. Each task takes one line. Blank
lines and lines that start with other characters stay in the file, so you can
keep notes alongside the tasks.

- Type a task and press Enter or select **Add task**.
- Select the checkbox on the left to complete a task.
- Select **Show completed** to see completed tasks below the active list.
  Uncheck one to restore it as a new task (`?`) in its original file position.
  Select **Hide completed** to hide them again.
- Click a task or select **Edit** to edit it in place. Press Enter or select
  **Save** to keep the change, Escape to cancel, or **Delete** to remove the task.
- Drag a task to reorder it. The insertion line shows where it will land.
  Use Tab to navigate and Enter to activate a control. Space also activates a
  focused checkbox.
- Changes save immediately to the open file. Select **Reload** or press F5 to
  pick up edits made in a text editor.
- Use the **Theme** menu beside **Reload** to choose **System**, **Light**, or
  **Dark**. Dark mode uses neutral gray surfaces with blue accents. An explicit
  override adds `dark mode` or `light mode` as the first line of the task file.
  Choose **System** to remove the override and follow the desktop appearance.
  Files without a theme line default to **System**.

## Build

Use the [Rune toolchain](../../README.md#setup). Build and launch on Windows
AMD64 from the repository root.

```powershell
.\tools\todoodoo\build.bat
.\build\todoodoo.exe .\tasks.txt
```

On Linux AMD64, use the shell helper.

```sh
sh tools/todoodoo/build.sh
./build/todoodoo ./tasks.txt
```

The Windows executable uses Windows system libraries. The Linux executable
uses X11 and glibc 2.38 or newer. On Windows, Todoodoo uses the installed Segoe UI
font when available. Raylib, Clay, and the fallback Inter font are embedded, so
the executable can run from a folder containing only the task file. Include
the generated `build/todoodoo-notices/` directory when redistributing it.

System mode uses the Windows app color setting or the Linux desktop portal's
color scheme. It starts in Light if the desktop reports no preference or the
system theme is unavailable.
