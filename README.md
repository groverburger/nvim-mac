# Neovim.app

A tiny native macOS app that runs terminal Neovim (`nvim`) in its own window.

- Native window and tabs (⌘N new window, ⌘T new tab), full screen, Dock icon
- Title bar and margins follow your colorscheme's background
- Closing a window or quitting runs `:confirm qa`, so unsaved changes are never lost
- Open files by dragging onto the Dock icon, **File → Open…**, or `open -a Neovim file.txt`
- ⌘+ / ⌘- / ⌘0 change font size; **View → Font…** picks any font (an installed Nerd Font is used by default)
- Option acts as Meta, truecolor, mouse support

Uses your login shell to find `nvim`, so your normal `PATH` and config apply.

## Build

Requires the Xcode command line tools and `nvim` (`brew install neovim`).

```sh
./build.sh            # -> build/Neovim.app
./build.sh --install  # also copies to /Applications
```

The icon is the official Neovim mark on a macOS squircle, rendered by `swift scripts/make-icon.swift out.iconset && iconutil -c icns out.iconset -o Resources/AppIcon.icns`.

Neovim logo by Jason Long, licensed under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/).

Built on [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).
