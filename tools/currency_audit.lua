-- ItemLens · auditoría de monedas (solo desarrollo, fuera del juego). D-91.
-- © 2026 iAthVo_Kr · MIT License
-- Uso: lua tools/currency_audit.lua ../AllTheThings Data/iLs_Import.lua <salida.tsv>
-- Por moneda usada como costo en ATT: expansiones, costos, cuántos con PNJ vendedor, si ItemLens
-- tiene canjes y las rutas de ATT de los que no tienen vendedor. Ver docs/NOTAS_INTERNAS.md.
local attRoot, importPath, outPath = arg[1], arg[2], arg[3]
local stub
stub = setmetatable({}, { __index = function() return stub end, __call = function() return stub end })
setmetatable(_G, { __index = function() return stub end })
local handlers = {}
local ATT = setmetatable({}, { __index = function(t, k)
	if type(k) == "string" and k:sub(1, 6) == "Create" then
		local kind = k:sub(7)
		local f = function(id, a2, a3)
			local data
			if type(id) == "table" and a2 == nil then data, id = id, nil
			elseif type(a2) == "table" then data = a2
			else data = (type(a3) == "table" and a3) or {}; data.__arg2 = a2 end
			data.__kind, data.__id = kind, id
			return data
		end
		rawset(t, k, f)
		return f
	end
	return stub
end })
ATT.AddEventHandler = function(ev, fn) handlers[#handlers + 1] = { ev = ev, fn = fn } end
ATT.WOWAPI = setmetatable({}, { __index = function() return function() return 0 end end })
local files = { "Instances", "Zones", "ExpansionFeatures", "Holidays", "WorldEvents", "PVP",
	"Professions", "Craftables", "Delves", "Character", "GroupFinder", "Promotions", "Unsorted",
	"WorldDrops", "Housing", "TradingPost", "BlackMarket", "Sourceless", "Secrets", "InGameShop" }
local categories = {}
for _, name in ipairs(files) do
	local fh = io.open(attRoot .. "\\db\\Standard\\Categories\\" .. name .. ".lua", "rb")
	if fh then
		local src = fh:read("*a"); fh:close()
		if src:sub(1, 3) == "\239\187\191" then src = src:sub(4) end
		local chunk = loadstring(src, "=" .. name)
		if chunk then pcall(chunk, "AllTheThings", ATT) end
	end
end
for _, h in ipairs(handlers) do if h.ev == "OnBuildDataCache" then pcall(h.fn, categories) end end

local ITEM_KINDS = { Item = true, Toy = true, Heirloom = true, MountMod = true }
local function itemIDOf(node)
	local id
	if node.itemID then id = node.itemID
	elseif node.__kind == "ItemSource" then id = node.__arg2
	elseif ITEM_KINDS[node.__kind] then id = node.__id end
	return type(id) == "number" and math.floor(id) or nil
end

local cur = {}      -- [currencyID] = { total, npc, exps = {}, paths = {}, items = {} }
local curNodes = {} -- Currency nodes: [id] = exp
local function walk(node, ctx, path)
	if type(node) ~= "table" then return end
	local c = ctx
	local k = node.__kind
	local exp = (k == "Expansion" and type(node.__id) == "number" and node.__id) or (type(node.awp) == "number" and math.floor(node.awp / 10000)) or nil
	local npc
	if k == "NPC" and type(node.__id) == "number" and node.__id > 0 then npc = node.__id end
	if type(node.crs) == "table" and type(node.crs[1]) == "number" then npc = npc or node.crs[1] end
	if type(node.providers) == "table" then
		for _, p in ipairs(node.providers) do if p[1] == "n" and type(p[2]) == "number" then npc = npc or p[2] end end
	end
	if exp or npc then
		c = setmetatable({}, { __index = ctx })
		if exp and not ctx.exp then c.exp = exp elseif exp then c.exp = exp end
		if npc then c.npc = npc end
	end
	local p = path
	if k == "CustomHeader" or k == "Header" or k == "Map" or k == "Expansion" or k == "Filter" or k == "NPC" or k == "Instance" then
		p = path .. " > " .. k:sub(1, 3) .. ":" .. tostring(node.__id)
	end
	if k == "CurrencyClass" or k == "Currency" then
		if type(node.__id) == "number" then curNodes[node.__id] = c.exp or curNodes[node.__id] or 0 end
	end
	if type(node.cost) == "table" then
		local iid = itemIDOf(node)
		for _, cost in ipairs(node.cost) do
			if cost[1] == "c" and type(cost[2]) == "number" then
				local id = math.floor(cost[2])
				local e = cur[id] or { total = 0, npc = 0, exps = {}, paths = {}, nonpcItems = 0 }
				cur[id] = e
				e.total = e.total + 1
				e.exps[c.exp or 0] = (e.exps[c.exp or 0] or 0) + 1
				if c.npc then e.npc = e.npc + 1
				else
					e.paths[p] = (e.paths[p] or 0) + 1
				end
			end
		end
	end
	if type(node.g) == "table" then for _, ch in ipairs(node.g) do walk(ch, c, p) end end
	for _, ch in ipairs(node) do if type(ch) == "table" and ch.__kind then walk(ch, c, p) end end
end
for name, cat in pairs(categories) do
	if type(cat) == "table" then
		if cat.__kind then walk(cat, {}, name) else for _, n in ipairs(cat) do walk(n, {}, name) end end
	end
end

-- ItemLens: offers["c<id>"]
setmetatable(_G, nil)
local IL = {}
loadfile(importPath)("x", IL)
local offers = IL.DB.offers

local out = io.open(outPath, "w")
out:write("id\texps\tcostos\tcon_pnj\tsin_pnj\ten_IL\tcanjes_IL\trutas_sin_pnj\n")
local ids = {}
for id in pairs(cur) do ids[#ids + 1] = id end
for id in pairs(curNodes) do if not cur[id] then ids[#ids + 1] = id end end
table.sort(ids)
for _, id in ipairs(ids) do
	local e = cur[id] or { total = 0, npc = 0, exps = {}, paths = {} }
	local ex = {}
	for x, n in pairs(e.exps) do ex[#ex + 1] = x .. ":" .. n end
	table.sort(ex)
	local ps = {}
	for pth, n in pairs(e.paths) do ps[#ps + 1] = { pth, n } end
	table.sort(ps, function(a, b) return a[2] > b[2] end)
	local pt = {}
	for i = 1, math.min(3, #ps) do pt[#pt + 1] = ps[i][2] .. "× " .. ps[i][1] end
	local o = offers["c" .. id]
	out:write(id, "\t", table.concat(ex, ","), (curNodes[id] and (" nodo:" .. curNodes[id]) or ""), "\t", e.total, "\t", e.npc, "\t",
		e.total - e.npc, "\t", o and "sí" or "no", "\t", o and #o or 0, "\t", table.concat(pt, " | "), "\n")
end
out:close()
print("monedas con costo:", #ids)
