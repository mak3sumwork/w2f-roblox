--!strict
-- Tiny CHECK runner (like the C++ CHECK macro): records pass/fail with file:line.

local Check = {}

local passed = 0
local failed = 0

local function where(): string
	local source, line = debug.info(3, "sl")
	return `{source}:{line}`
end

function Check.equal(actual: any, expected: any, label: string?)
	if actual == expected then
		passed += 1
	else
		failed += 1
		print(`FAIL {where()} {label or ""}: expected {tostring(expected)}, got {tostring(actual)}`)
	end
end

function Check.truthy(value: any, label: string?)
	if value then
		passed += 1
	else
		failed += 1
		print(`FAIL {where()} {label or ""}: expected a truthy value`)
	end
end

function Check.totals(): (number, number)
	return passed, failed
end

return Check
