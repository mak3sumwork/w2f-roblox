--!strict
-- Deterministic xoshiro128** generator (pure Luau, 32-bit via bit32) with named sub-streams.

local TWO32 = 4294967296

export type Rng = {
	s0: number,
	s1: number,
	s2: number,
	s3: number,
	seed: number,
}

local Rng = {}
Rng.__index = Rng

-- 32-bit wrapping multiply. A plain `a * b` can pass 2^53 and lose bits in a double, so split `a` in halves.
local function mul32(a: number, b: number): number
	local hi = a // 65536
	local lo = a % 65536
	return ((hi * b % 65536) * 65536 + lo * b) % TWO32
end

local function splitmix32(state: number): (number, number)
	state = (state + 0x9E3779B9) % TWO32
	local z = state
	z = mul32(bit32.bxor(z, bit32.rshift(z, 16)), 0x85EBCA6B)
	z = mul32(bit32.bxor(z, bit32.rshift(z, 13)), 0xC2B2AE35)
	z = bit32.bxor(z, bit32.rshift(z, 16))
	return state, z
end

local function hashName(seed: number, name: string): number
	local h = bit32.bxor(seed % TWO32, 0x811C9DC5)
	for i = 1, #name do
		h = mul32(bit32.bxor(h, string.byte(name, i)), 0x01000193)
	end
	return h
end

function Rng.new(seed: number): Rng
	local state = seed % TWO32
	local a, b, c, d
	state, a = splitmix32(state)
	state, b = splitmix32(state)
	state, c = splitmix32(state)
	state, d = splitmix32(state)
	if a == 0 and b == 0 and c == 0 and d == 0 then
		a = 1
	end
	return setmetatable({ s0 = a, s1 = b, s2 = c, s3 = d, seed = seed % TWO32 }, Rng) :: any
end

-- An independent generator derived from this one's seed and a name. Same seed + name = same stream.
function Rng.Stream(self: Rng, name: string): Rng
	return Rng.new(hashName(self.seed, name))
end

function Rng.NextU32(self: Rng): number
	local s0, s1, s2, s3 = self.s0, self.s1, self.s2, self.s3
	local result = (bit32.lrotate((s1 * 5) % TWO32, 7) * 9) % TWO32
	local t = bit32.lshift(s1, 9)
	s2 = bit32.bxor(s2, s0)
	s3 = bit32.bxor(s3, s1)
	s1 = bit32.bxor(s1, s2)
	s0 = bit32.bxor(s0, s3)
	s2 = bit32.bxor(s2, t)
	s3 = bit32.lrotate(s3, 11)
	self.s0, self.s1, self.s2, self.s3 = s0, s1, s2, s3
	return result
end

-- Uniform integer in [0, n). Rejection sampling, so there is no modulo bias.
function Rng.Below(self: Rng, n: number): number
	assert(n >= 1 and n <= TWO32, "Rng.Below: n out of range")
	local limit = TWO32 - (TWO32 % n)
	local v = self:NextU32()
	while v >= limit do
		v = self:NextU32()
	end
	return v % n
end

-- Uniform integer in [lo, hi], both inclusive.
function Rng.Range(self: Rng, lo: number, hi: number): number
	assert(hi >= lo, "Rng.Range: hi < lo")
	return lo + self:Below(hi - lo + 1)
end

-- True with probability percent / 100.
function Rng.Chance(self: Rng, percent: number): boolean
	if percent <= 0 then
		return false
	elseif percent >= 100 then
		return true
	end
	return self:Below(100) < percent
end

return Rng
