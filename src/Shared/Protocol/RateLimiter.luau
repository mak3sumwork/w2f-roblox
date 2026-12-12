--!strict
-- Token bucket per key (one per player): `capacity` commands at once, refilled at `perSecond`. The caller passes the time
-- (seconds, any clock that only goes forward), so this stays pure and testable.

type Bucket = { tokens: number, at: number }

type Fields = { capacity: number, perSecond: number, buckets: { [any]: Bucket } }

local RateLimiter = {}
RateLimiter.__index = RateLimiter

export type RateLimiter = typeof(setmetatable({} :: Fields, RateLimiter))

function RateLimiter.new(capacity: number, perSecond: number): RateLimiter
	assert(capacity >= 1 and perSecond > 0, "RateLimiter: capacity >= 1 and perSecond > 0")
	return setmetatable({ capacity = capacity, perSecond = perSecond, buckets = {} }, RateLimiter)
end

-- True (and one token spent) when `key` may act at time `now`.
function RateLimiter.Allow(self: RateLimiter, key: any, now: number): boolean
	local b = self.buckets[key]
	if b == nil then
		b = { tokens = self.capacity, at = now }
		self.buckets[key] = b
	end
	local elapsed = math.max(0, now - b.at)
	b.tokens = math.min(self.capacity, b.tokens + elapsed * self.perSecond)
	b.at = math.max(b.at, now)
	if b.tokens < 1 then
		return false
	end
	b.tokens -= 1
	return true
end

function RateLimiter.Forget(self: RateLimiter, key: any)
	self.buckets[key] = nil
end

return RateLimiter
