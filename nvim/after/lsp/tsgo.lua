---@type vim.lsp.Config
return {
	cmd = { assert(vim.env.NVIM_TYPESCRIPT_TSC, "NVIM_TYPESCRIPT_TSC is not set"), "--lsp", "--stdio" },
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
