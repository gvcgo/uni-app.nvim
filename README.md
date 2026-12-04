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
