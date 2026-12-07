local M = {}

local markers = { { "tsconfig.json", "jsconfig.json" }, "package.json", ".git" }
local native_commands = {}
local tsserver_paths = {}

-- Resolve from the buffer, including hoisted dependencies in parent workspaces.
-- Do not use a global native compiler for a project that installs TypeScript 6.
function M.resolve(bufnr)
  local filename = vim.api.nvim_buf_get_name(bufnr)
  local directory = filename ~= "" and vim.fs.dirname(filename) or vim.fn.getcwd()
  local root = vim.fs.root(directory, markers) or directory
  local current = directory

  while current do
    local package_dir = vim.fs.joinpath(current, "node_modules", "typescript")
    local manifest = vim.fs.joinpath(package_dir, "package.json")
    if vim.uv.fs_stat(manifest) then
      local ok, package = pcall(function()
        return vim.json.decode(table.concat(vim.fn.readfile(manifest), "\n"))
      end)
      if not ok or type(package) ~= "table" then
        return { root = root }
      end

      -- Keep packages with their own compiler out of a parent project's client.
      if #current > #root then
        root = current
      end
      local major = tonumber((package.version or ""):match("^(%d+)"))
      return {
        root = root,
        native = major ~= nil and major >= 7,
        command = vim.fs.joinpath(package_dir, "bin", "tsc"),
        tsserver = vim.fs.joinpath(package_dir, "lib", "tsserver.js"),
      }
    end
    local parent = vim.fs.dirname(current)
    current = parent ~= current and parent or nil
  end

  return { root = root }
end

function M.classic_root(bufnr, on_dir)
  local project = M.resolve(bufnr)
  if not project.native then
    tsserver_paths[project.root] = project.tsserver
    on_dir(project.root)
  end
end

function M.classic_init(params, config)
  local path = tsserver_paths[config.root_dir]
  if path and vim.uv.fs_stat(path) then
    config.init_options = config.init_options or {}
    config.init_options.tsserver = vim.tbl_extend("force", config.init_options.tsserver or {}, { path = path })
    params.initializationOptions = config.init_options
  end
end

function M.native_root(bufnr, on_dir)
  local project = M.resolve(bufnr)
  if project.native then
    if vim.fn.executable(project.command) ~= 1 then
      vim.notify("TypeScript 7 compiler is missing: " .. project.command, vim.log.levels.ERROR)
      return
    end
    native_commands[project.root] = project.command
    on_dir(project.root)
  end
end

function M.native_cmd(dispatchers, config)
  return vim.lsp.rpc.start({ assert(native_commands[config.root_dir]), "--lsp", "--stdio" }, dispatchers)
end

return M
