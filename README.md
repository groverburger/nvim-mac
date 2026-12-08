<img src="docs/icon.png" width="128" alt="Neovim.app icon">

# Neovim.app

A minimal native macOS app that runs terminal Neovim in its own window.

## Features

- Native windows, tabs, full screen, and a Dock icon.
- A title bar and margins that match your color scheme.
- Files opened from Finder, the Dock, or `open -a Neovim` open as buffers in
  the current window.
- Smooth trackpad scrolling that tracks your fingers one line at a time.
- Font controls: Command+Plus, Command+Minus, Command+0, and **View > Font**.
- GUI options work as in MacVim and gVim: `set guifont=Menlo:h14`,
  `set guifont=JetBrains_Mono:h13:b,Menlo` (the first installed font wins),
  `set guifont=*` to pick a font, `set linespace=4`, and
  `set lines=40 columns=120` to resize the window. A window with `guifont` set
  keeps its own font, and the font controls change its `guifont`.
- Option acts as Meta.
- Closing a window runs `:confirm qa`, so you don't lose unsaved changes.

The app uses your login shell's `PATH` and your existing Neovim config.

## Requirements

- macOS 13 or later
- Xcode Command Line Tools
- Neovim (`brew install neovim`)

## Install

```sh
git clone https://github.com/groverburger/nvim-mac.git
cd nvim-mac
./build.sh --install
```

This command builds the app, copies it to `/Applications`, and makes it the
default app for `.txt`, `.md`, and `.lua` files. To build without installing,
run `./build.sh`; the app is saved to `build/Neovim.app`.

## Credits

Built with [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm). Neovim logo
by Jason Long, licensed under
[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/).
