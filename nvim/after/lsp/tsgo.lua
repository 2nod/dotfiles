---@type vim.lsp.Config
return {
	cmd = function(dispatchers, config)
		local cmd = vim.env.NVIM_TYPESCRIPT_TSC or "tsc"
		local local_cmd = (config or {}).root_dir and config.root_dir .. "/node_modules/.bin/tsgo"
		if local_cmd and vim.fn.executable(local_cmd) == 1 then
			cmd = local_cmd
		end
		return vim.lsp.rpc.start({ cmd, "--lsp", "--stdio" }, dispatchers)
	end,
	-- tsgo can register watchers for bundled:/// virtual paths, which Neovim's
	-- glob parser rejects. Disable watched-file dynamic registration for tsgo.
	capabilities = {
		workspace = {
			didChangeWatchedFiles = {
				dynamicRegistration = false,
			},
		},
	},
	filetypes = {
		"javascript",
		"javascript.jsx",
		"javascriptreact",
		"typescript",
		"typescript.tsx",
		"typescriptreact",
	},
	root_dir = function(bufnr, on_dir)
		local root_markers = {
			"package-lock.json",
			"yarn.lock",
			"pnpm-lock.yaml",
			"bun.lockb",
			"bun.lock",
			".git",
		}

		if vim.fs.root(bufnr, { "deno.json", "deno.jsonc", "deno.lock" }) then
			return
		end

		local project_root = vim.fs.root(bufnr, root_markers) or vim.fn.getcwd()
		on_dir(project_root)
	end,
	single_file_support = false,
	workspace_required = true,
}
