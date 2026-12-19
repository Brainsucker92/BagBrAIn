-- The model that judges items the player has not handled before: a linear softmax
-- classifier, that is a network without a hidden layer. Pure calculation, touches no
-- game state. It is trained from the recorded history and not saved.
local _, ns = ...
local Brain = {}
ns.Brain = Brain

Brain.LABELS = { "keep", "bank", "mail", "sell", "trash" }
local INDEX = {}
for i, label in ipairs(Brain.LABELS) do INDEX[label] = i end

local BINDS = { "none", "soulbound", "account", "quest", "pickup", "equip", "use" }
local EPOCHS = 60
local RATE = 0.03
local DECAY = 0.001 -- keeps the weights small, so that few examples do not convince too much

-- The inputs of one item. types: item type -> position, from the examples.
local function inputs(f, types, count)
	local v = {}
	for i = 1, count do v[i] = 0 end
	if types[f.type] then v[types[f.type]] = 1 end
	for _, bind in ipairs(BINDS) do v[#v + 1] = f.bind == bind and 1 or 0 end
	v[#v + 1] = f.quality / 7
	v[#v + 1] = f.level / 80
	v[#v + 1] = (f.level - f.charLevel) / 80
	v[#v + 1] = (f.required - f.charLevel) / 80
	v[#v + 1] = f.charLevel / 80
	v[#v + 1] = math.log(1 + f.price) / 15
	v[#v + 1] = math.log(math.max(f.stack, 1)) / 7
	v[#v + 1] = math.log(1 + f.owned) / 7
	v[#v + 1] = f.usable and 1 or 0
	v[#v + 1] = f.equip ~= "" and 1 or 0
	v[#v + 1] = 1 -- bias
	return v
end

local function probabilities(weights, v)
	local p, max = {}, nil
	for k = 1, #weights do
		local row, sum = weights[k], 0
		for i = 1, #v do sum = sum + row[i] * v[i] end
		p[k] = sum
		if not max or sum > max then max = sum end
	end
	local total = 0
	for k = 1, #p do
		p[k] = math.exp(p[k] - max)
		total = total + p[k]
	end
	for k = 1, #p do p[k] = p[k] / total end
	return p
end

-- examples: list of { label, f }. Returns a model that has to be trained with step().
function Brain.new(examples)
	local types, typeCount = {}, 0
	for _, e in ipairs(examples) do
		if not types[e.f.type] then
			typeCount = typeCount + 1
			types[e.f.type] = typeCount
		end
	end
	local data = {}
	for i, e in ipairs(examples) do data[i] = { v = inputs(e.f, types, typeCount), k = INDEX[e.label] } end
	local weights = {}
	for k = 1, #Brain.LABELS do
		weights[k] = {}
		for i = 1, data[1] and #data[1].v or 0 do weights[k][i] = 0 end
	end

	local model, left = {}, EPOCHS * #data

	-- Learns from at most n random examples. Returns true when the training is done.
	function model.step(n)
		for _ = 1, math.min(n, left) do
			local example = data[math.random(#data)]
			local v, p = example.v, probabilities(weights, example.v)
			for k = 1, #weights do
				local row = weights[k]
				local d = p[k] - (k == example.k and 1 or 0)
				for i = 1, #v do row[i] = row[i] - RATE * (d * v[i] + DECAY * row[i]) end
			end
		end
		left = math.max(left - n, 0)
		return left == 0
	end

	-- Returns the most likely label and how sure the model is (0..1).
	function model.predict(f)
		local p = probabilities(weights, inputs(f, types, typeCount))
		local best = 1
		for k = 2, #p do if p[k] > p[best] then best = k end end
		return Brain.LABELS[best], p[best]
	end

	return model
end
