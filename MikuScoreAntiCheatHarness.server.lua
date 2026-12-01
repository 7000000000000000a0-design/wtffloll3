-- Server-side anti-cheat test harness for a Miku rhythm/scoring mode.
-- Put this in ServerScriptService in a test place you own.
-- It does not read input or automate a live game; it feeds synthetic score events
-- into the validator so you can check that your server rejects impossible scores.

local CONFIG = {
	MaxScorePerHit = 1000,
	MinSecondsBetweenHits = 0.08,
	PerfectWindow = 0.05,
	GreatWindow = 0.11,
	GoodWindow = 0.18,
}

local function scoreForOffset(offsetSeconds)
	local offset = math.abs(offsetSeconds)
	if offset <= CONFIG.PerfectWindow then
		return 1000, "Perfect"
	elseif offset <= CONFIG.GreatWindow then
		return 700, "Great"
	elseif offset <= CONFIG.GoodWindow then
		return 400, "Good"
	end
	return 0, "Miss"
end

local function validateHit(state, hit, now)
	if typeof(hit) ~= "table"
		or typeof(hit.noteId) ~= "string"
		or typeof(hit.clientTime) ~= "number"
		or typeof(hit.reportedScore) ~= "number" then
		return false, "malformed event"
	end

	if state.seenNotes[hit.noteId] then
		return false, "duplicate note"
	end
	if hit.reportedScore < 0 or hit.reportedScore > CONFIG.MaxScorePerHit then
		return false, "score outside allowed range"
	end
	if state.lastAcceptedAt and now - state.lastAcceptedAt < CONFIG.MinSecondsBetweenHits then
		return false, "hit rate too high"
	end

	-- In production, noteTime must come from a server-owned chart, never the client.
	local noteTime = state.chart[hit.noteId]
	if typeof(noteTime) ~= "number" then
		return false, "unknown note"
	end
	local expectedScore, judgement = scoreForOffset(hit.clientTime - noteTime)
	if hit.reportedScore ~= expectedScore then
		return false, "score does not match timing"
	end

	state.seenNotes[hit.noteId] = true
	state.lastAcceptedAt = now
	state.score += expectedScore
	return true, judgement
end

local function runCase(label, state, hit, now, expectedAccepted)
	local accepted, result = validateHit(state, hit, now)
	local passed = accepted == expectedAccepted
	print(string.format("[MikuScoreHarness] %s: %s (%s)", label, passed and "PASS" or "FAIL", result))
	return passed
end

-- Fake chart and player state are isolated from live players and leaderstats.
local chart = {
	perfect = 10.00,
	late = 11.00,
	duplicate = 12.00,
	fastA = 13.00,
	fastB = 13.20,
	forged = 14.00,
}

local function newState()
	return { chart = chart, seenNotes = {}, lastAcceptedAt = nil, score = 0 }
end

local function runSuite()
	local ok = true
	local state = newState()
	ok = runCase("on-time perfect", state,
		{ noteId = "perfect", clientTime = 10.02, reportedScore = 1000 }, 100, true) and ok
	ok = runCase("valid late great", state,
		{ noteId = "late", clientTime = 11.08, reportedScore = 700 }, 100.2, true) and ok
	ok = runCase("duplicate note", state,
		{ noteId = "late", clientTime = 11.08, reportedScore = 700 }, 100.4, false) and ok

	local rateState = newState()
	ok = runCase("first fast-test hit", rateState,
		{ noteId = "fastA", clientTime = 13, reportedScore = 1000 }, 200, true) and ok
	ok = runCase("too-fast follow-up", rateState,
		{ noteId = "fastB", clientTime = 13.2, reportedScore = 1000 }, 200.03, false) and ok

	local forgedState = newState()
	ok = runCase("forged score", forgedState,
		{ noteId = "forged", clientTime = 14.5, reportedScore = 1000 }, 300, false) and ok

	print(string.format("[MikuScoreHarness] Suite %s", ok and "PASSED" or "FAILED"))
end

-- Run automatically in Studio test sessions only; no remote events are created.
if game:GetService("RunService"):IsStudio() then
	runSuite()
end


