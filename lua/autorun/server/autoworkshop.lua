if not game.SinglePlayer() then
	local resource_extension_types = {
		--Models (handled by addon.models)

		--Sounds
		"wav",
		"mp3",
		"ogg",
		"aac",

		--Materials, Textures
		"vmt",
		"vtf",
		"png",
		"jpg",

		--fonts
		"ttf",

		--animations
		"ani",

		--particles
		"pcf"
	}

	local function msg(str,...)
		MsgN("[WSDL] ",string.format(str,...))
	end

	local function traverse(subPath,basePath,found)
		local files,dirs = file.Find(subPath.."*",basePath)
		local complete = files ~= nil and dirs ~= nil
		if not complete then
			msg("Cannot read %s in addon %s. Will rescan on next startup.",subPath,basePath)
		end
		for _,name in ipairs(files or {}) do
			local ext = string.GetExtensionFromFilename(name)
			if ext then found[string.lower(ext)] = true end
		end
		for _,dir in ipairs(dirs or {}) do
			if not traverse(subPath..dir.."/",basePath,found) then complete = false end
		end
		return complete
	end

	local function needs_download(addon,found)
		if found.bsp then return false end
		if (tonumber(addon.models) or 0) > 0 then return true end
		for _,ext in ipairs(resource_extension_types) do
			if found[ext] then return true end
		end
		return false
	end

	local cachePath = "wsdl_cache.txt"
	local function cached_ids(csum,mounted)
		if not file.Exists(cachePath,"DATA") then return end
		local raw = file.Read(cachePath,"DATA")
		local cache = raw and util.JSONToTable(raw)
		if type(cache) ~= "table" or cache.csum ~= csum or type(cache.sendaddons) ~= "table" then return end

		-- Validate the entire list before registering even the first resource.
		local ids,seen,count = cache.sendaddons,{},0
		for key,id in pairs(ids) do
			if type(key) ~= "number" or type(id) ~= "string" or not mounted[id] or seen[id] then return end
			seen[id] = true
			count = count + 1
		end
		for i=1,count do if not ids[i] then return end end
		return ids
	end

	local dt = SysTime()
	local addons,mounted = {},{}
	for i,addon in ipairs(engine.GetAddons()) do
		-- Ignore volatile timestamps without changing the engine's addon records.
		local entry = {}
		for key,value in pairs(addon) do
			if key ~= "timeadded" then entry[key] = value end
		end
		addons[i] = entry
		if addon.downloaded and addon.mounted and addon.wsid then mounted[addon.wsid] = true end
	end
	local csum = util.SHA256("v2"..table.ToString(resource_extension_types)..table.ToString(addons))
	local ids = cached_ids(csum,mounted)
	if not ids then
		msg("Scanning %i addons...",#addons)
		ids = {}
		local complete = true
		for _,addon in ipairs(addons) do
			if addon.downloaded and addon.mounted and addon.wsid then
				local found = {}
				if not traverse("",addon.title,found) then complete = false end
				if needs_download(addon,found) then ids[#ids+1] = addon.wsid end
			end
		end
		if complete then
			file.Write(cachePath,util.TableToJSON({csum=csum,sendaddons=ids}))
		end
	else
		msg("Using cached addon list.")
	end

	for _,id in ipairs(ids) do resource.AddWorkshop(id) end
	msg("Added %i addons to client download list in %.4f seconds.",#ids,SysTime()-dt)
end
