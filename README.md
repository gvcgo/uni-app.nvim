# uni-app.nvim

Auto-configures Volar, snippets, and commands for uni-app development, plus
[uts-ls](https://github.com/gvcgo/uts-ls) for uni-app x (`.uts` / `.uvue`).

Requires Neovim 0.11 or newer.

TypeScript projects must provide a valid `typescript` package, for example:

```sh
npm install -D typescript
```

## uts-ls (uni-app x)

`uts-ls` is a source checkout rather than a prebuilt binary, so the plugin
installs it lazily into `stdpath("data")/uts-ls` the first time a `.uts` or
`.uvue` buffer is opened:

1. `git clone --depth=1 https://github.com/gvcgo/uts-ls`
2. `bun install` (or `npm install`) for `typescript-language-server`

The DCloud language services (`runtime/`) are committed in the uts-ls
repository, so no vsix download is needed for a normal install. If `runtime/`
is missing or needs refreshing, the installer runs `scripts/extract.sh`, which
downloads the latest build from Open VSX. A local vsix or URL can be supplied
instead:

```vim
:UniUtsLsInstall /path/to/dcloud-ide.hbuilderx-language-services-latest.vsix
:UniUtsLsInstall https://example.com/some.vsix
```

Installation needs `git`, Node.js (npm) or Bun. Repairing/refreshing the
runtime additionally needs `bash`, `unzip`, and `curl` or `wget`; that script is
Unix-only, so runtime extraction is not supported on Windows.

Or point the plugin at an existing installation:

```lua
require("uni-app").setup({
  uts_ls = {
    -- enabled = true,
    -- auto_install = true,
    path = "/home/me/uts-ls", -- or set UTS_LS_ROOT
    -- Optional: local vsix path or URL, only used to repair/refresh runtime/.
    -- vsix = "/home/me/dcloud-ide.hbuilderx-language-services-latest.vsix",
    -- repo = "https://github.com/gvcgo/uts-ls",
  },
})
```

With `auto_install = false` the plugin only configures an existing installation
and warns when `uts-ls` is missing. `:UniUtsLsInstall` also resumes a partial
installation, and `:UniCheck` reports whether `uts-ls` is installed and attached
to the current buffer.

`.uts` and `.uvue` filetypes are registered even when the server is unavailable.
The server attaches with `filetypes = { "uts", "uvue" }` and roots at
`manifest.json`, `pages.json`, or `tsconfig.json`.

## Highlighting (`.uts` / `.uvue`)

Highlighting is configured automatically. If a treesitter parser exists, the
plugin starts it with `typescript` / `vue`; otherwise it falls back to Neovim's
bundled `syntax/typescript.vim` and `syntax/vue.vim`. No treesitter plugin is
required for the fallback, and `uts_highlight = false` disables both.
