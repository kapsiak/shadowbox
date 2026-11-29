return {
	parts = {
		{
			title = "Shadows",
			packs = { "basics", "windows", "transport", "towers", "overhead" },
		},
		{ title = "Light", after = { "windows" }, packs = { "glass", "garden", "cathedral" } },
		{
			title = "Numbers",
			after = { "windows" },
			packs = { "counting", "parity", "ledger" },
		},
		{ title = "Mixed", after = { "glass", "counting" }, packs = { "assay" } },
	},
}
