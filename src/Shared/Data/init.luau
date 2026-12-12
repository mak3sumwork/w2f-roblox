--!strict

export type Data = {
	champions: { [string]: any },
	traits: { [string]: any },
	items: { [string]: any },
}

-- Real tables arrive with tools/convert_data in R1; until then the data set is empty.
local data: Data = {
	champions = {},
	traits = {},
	items = {},
}

return data
