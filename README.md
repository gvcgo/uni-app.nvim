# uni-app.nvim

Requires Neovim 0.11 or newer.

## Installation

### lazy.nvim

```lua
{
  "gvcgo/uni-app.nvim",
  config = function()
    require("uni-app").setup()
  end,
}
```

### vim.pack (Neovim 0.12+)

```lua
vim.pack.add({ "https://github.com/gvcgo/uni-app.nvim" })
require("uni-app").setup()
```

### Manual

```sh
git clone https://github.com/gvcgo/uni-app.nvim \
  ~/.local/share/nvim/site/pack/plugins/start/uni-app.nvim
```

Then call `setup()` from your config:

```lua
require("uni-app").setup()
```

## uni-app x

`.uts` and `.uvue` files are handled by
[uts-ls](https://github.com/gvcgo/uts-ls), which the plugin installs on first
use. The same checkout provides `uts-ls-json` for `manifest.json`,
`pages.json`, `tsconfig.json` and `package.json`; while it is active the plugin
stops its own `jsonls` instance so diagnostics are not reported twice.

After a uni-app.nvim update, the checkout is pulled once on the next start.
The plugin revision is recorded in `stdpath("state")/uni-app.nvim/plugin-rev`;
a failed pull is retried next start.

```vim
" Force an update or repair (a vsix is only needed to rebuild runtime/)
:UniUtsLsInstall
```

Use another checkout with `uts_ls.path` or `UTS_LS_ROOT`. Disable automatic
updates or the JSON service while keeping `.uts`/`.uvue` support:

```lua
require("uni-app").setup({
  uts_ls = {
    auto_update = false,
    json = false,
  },
})
```
