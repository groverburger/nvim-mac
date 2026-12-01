# Neovim.app

A tiny native macOS app that runs terminal Neovim (`nvim`) in its own window.

- Native window and tabs (⌘N new window, ⌘T new tab), full screen, Dock icon
- Title bar and margins follow your colorscheme's background
- Closing a window or quitting runs `:confirm qa`, so unsaved changes are never lost
- Opening a file (double-click in Finder, Dock drop, `open -a Neovim file.txt`) adds it as a buffer in the
  current Neovim window; dropping files onto a window opens them in *that* window. Each window's Neovim
  listens on a private socket (`nvim --listen`) and files are opened with `:drop`.
- **File → Open…** opens files in a new window
- ⌘+ / ⌘- / ⌘0 change font size; **View → Font…** picks any font (an installed Nerd Font is used by default)
- Trackpad scrolling tracks your fingers 1:1, one line at a time. The app sets Neovim's `mousescroll` to
  `ver:1` after your config loads, and a mouse-wheel notch still scrolls your configured `ver:` amount
- Option acts as Meta, truecolor, mouse support

Uses your login shell to find `nvim`, so your normal `PATH` and config apply.

## Build

Requires the Xcode command line tools and `nvim` (`brew install neovim`).

```sh
./build.sh            # -> build/Neovim.app
./build.sh --install  # also copies to /Applications and makes it the default for .txt, .md and .lua
```

The icon is the official Neovim mark on a macOS squircle, rendered by `swift scripts/make-icon.swift out.iconset && iconutil -c icns out.iconset -o Resources/AppIcon.icns`.

Neovim logo by Jason Long, licensed under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/).

Built on [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).
