--!strict
-- What the screen tells a new player to do next (R6 exit: "a stranger can learn to play from the screen alone"). Pure: it
-- reads only what the client already knows from its last `state`, so it is the same for every player and tested in Lune.
-- One hint at a time, the most useful first.

local Coach = {}

export type Situation = {
	phase: string, -- "Planning" | "Combat" | "Resolution"
	alive: boolean,
	level: number, -- how many units the board holds
	boardCount: number,
	benchCount: number,
	gold: number,
	cheapestOffer: number?, -- cost of the cheapest champion in the shop (nil = empty shop)
	bagCount: number,
	pve: boolean, -- this round's fight is against monsters
}

function Coach.Hint(s: Situation): string
	if not s.alive then
		return "You are out. You can watch the rest of the match."
	end
	if s.phase == "Combat" then
		return if s.pve
			then "Your board fights the monsters on its own. Winning drops loot."
			else "Your board fights on its own. Losing costs Health; at 0 you are out."
	end
	if s.phase ~= "Planning" then
		return "Next round coming up."
	end
	if s.boardCount < s.level and s.benchCount > 0 then
		return `Drag a unit from your bench onto your half of the board. You can field {s.level}.`
	end
	local canBuy = s.cheapestOffer ~= nil and s.gold >= (s.cheapestOffer :: number)
	if s.boardCount == 0 and canBuy then
		return "Tap a card in the shop to buy a unit."
	end
	if s.bagCount > 0 then
		return "Tap an item in your bag, then one of your units to give it the item."
	end
	if canBuy and s.boardCount < s.level then
		return "Buy more units: you have room on the board."
	end
	if canBuy then
		return "3 copies of a unit merge into a stronger 2-star. Buy copies of what you field."
	end
	return "Press Ready when your board is set (or wait for the timer)."
end

-- How many 1-star copies of `champion` the player owns (board + bench): 2 means the next copy makes a 2-star.
function Coach.Copies(units: { { champion: number, star: number } }, champion: number): number
	local n = 0
	for _, u in units do
		if u.champion == champion and u.star == 1 then
			n += 1
		end
	end
	return n
end

return Coach
