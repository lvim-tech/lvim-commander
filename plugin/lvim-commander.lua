-- Registers :LvimCommander; the plugin does the rest when it runs.
if vim.g.loaded_lvim_commander == 1 then
    return
end
vim.g.loaded_lvim_commander = 1
require("lvim-commander").setup_command()
