--!strict
-- Item rules: what is a component, what two components make. (Item effects in fights come with R2 step 6.)

local Types = require("./Types")

export type Rules = {
	isComponent: (number) -> boolean,
	-- What two components make, or nil when they have no recipe (yet): the caller answers NoRecipe.
	recipe: (number, number) -> number?,
}

local Items = {}

function Items.Rules(items: { [number]: Types.ItemDef }): Rules
	local recipes: { [string]: number } = {}
	for id, item in items do
		local parts = item.components
		if parts then
			recipes[`{math.min(parts[1], parts[2])}+{math.max(parts[1], parts[2])}`] = id
		end
	end
	return {
		isComponent = function(id: number): boolean
			local item = items[id]
			return item ~= nil and item.component
		end,
		recipe = function(a: number, b: number): number?
			return recipes[`{math.min(a, b)}+{math.max(a, b)}`]
		end,
	}
end

return Items
