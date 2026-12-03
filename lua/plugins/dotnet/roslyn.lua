return {
  "seblyng/roslyn.nvim",
  ft = { "cs", "razor" },
  opts = {
    -- NOTE: Configure the server cmd if you didn't install via Mason:
    -- config = {
    --   cmd = {
    --     "dotnet",
    --     "/path/to/Microsoft.CodeAnalysis.LanguageServer.dll",
    --     "--stdio",
    --   },
    -- },

    -- Override root_dir to locate closest directory with .sln
    -- root_dir = function(fnamec>
    --   return util.search_ancestors(fname, function(dir)
    --     if #vim.fn.glob(vim.fs.joinpath(dir, "*.sln")) > 0 then
    --       return dir
    --     end
    --   end)
    -- end,

    -- You can tweak roslyn.nvim-specific opts here:
    filewatching = "auto", -- default
    -- optionally, implement choose_target, ignore_target, lock_target, broad_search, etc.

    -- Pass through any `vim.lsp.start` config here:
  },
  -- Loads on the first C#/Razor buffer; `lazy = false` must NOT be set here or
  -- the whole plugin (and its ~90ms of startup work) loads on every launch.
  -- Auto-install the Roslyn language server via Mason on first load, so a
  -- fresh machine doesn't need a manual :MasonInstall. The official registry
  -- ships it as the NuGet package `roslyn-language-server`.
  config = function(_, opts)
    local ok, registry = pcall(require, "mason-registry")
    if ok then
      registry.refresh(function()
        local name = "roslyn-language-server"
        -- Older machines have the Crashdummyy-registry package `roslyn`,
        -- which links the same `roslyn-language-server` binary. Installing
        -- the official package on top fails ("already linked") and was
        -- retried - downloading the server again - on every C# launch.
        local legacy = registry.has_package("roslyn") and registry.get_package("roslyn"):is_installed()
        if not legacy and registry.has_package(name) and not registry.get_package(name):is_installed() then
          vim.notify("Installing " .. name .. " via Mason...", vim.log.levels.INFO)
          registry.get_package(name):install()
        end
      end)
    end

    require("roslyn").setup(opts)
  end,
  -- The plugin's own plugin/roslyn.lua calls vim.lsp.enable("roslyn") while
  -- lazy.nvim sources it, which starts the client for the triggering buffer
  -- BEFORE `config` runs - so any vim.lsp.config("roslyn", ...) done in
  -- `config` misses the first client. Register overrides here instead.
  -- (vim.lsp is already loaded at startup, so this costs ~nothing.)
  init = function()
    local cmd_env
    -- `--daemon-mode` (roslyn.nvim's default cmd) takes a .NET named mutex,
    -- which lives under $XDG_RUNTIME_DIR. On WSL that dir (/run/user/<uid>)
    -- is sometimes missing - systemd never started user@<uid> for the session
    -- - and the server dies at startup with "lstat(/run/user/1000) == ENOENT",
    -- i.e. "Client roslyn quit with exit code 3". Use a private fallback dir.
    local runtime = vim.env.XDG_RUNTIME_DIR
    local stat = runtime and runtime ~= "" and vim.uv.fs_stat(runtime)
    if not (stat and stat.type == "directory") then
      local fallback = vim.fn.stdpath("state") .. "/roslyn-runtime"
      vim.fn.mkdir(fallback, "p", tonumber("700", 8))
      cmd_env = { XDG_RUNTIME_DIR = fallback }
    end

    vim.lsp.config("roslyn", {
      cmd_env = cmd_env,
      handlers = {
        -- Surface project-load failures (bad dotnet SDK, NuGet 401s, etc.) as
        -- vim.notify instead of silently sitting in :LspLog. See
        -- docs/dotnet-roslyn-troubleshooting.md and `:RoslynDoctor`.
        -- Required lazily so the module isn't loaded on every startup.
        ["window/logMessage"] = function(...)
          local default = vim.lsp.handlers["window/logMessage"]
          return require("roslyn_diagnostics").wrap_log_message_handler(default)(...)
        end,
      },
    })
  end,
}
