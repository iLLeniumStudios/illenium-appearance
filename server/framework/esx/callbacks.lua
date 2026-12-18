if not Framework.ESX() then return end

local ESX = exports["es_extended"]:getSharedObject()

ESX.RegisterServerCallback("esx_skin:getPlayerSkin", function(source, cb)
	local Player = ESX.GetPlayerFromId(source)
    if not Player then
        return cb(nil, nil)
    end

    local appearance = Framework.GetAppearance(Player.identifier)
    local job = Player.getJob()

    -- With skinchanger's flat fields, which job scripts read (like esx_skin, which stores skinchanger's format)
    cb(appearance and Framework.AddSkinchangerFields(appearance), {
        skin_male = job.skin_male,
        skin_female = job.skin_female
    })
end)

lib.callback.register("illenium-appearance:server:esx:getGradesForJob", function(_, jobName)
    if type(jobName) ~= "string" then
        return {}
    end
    return Database.JobGrades.GetByJobName(jobName)
end)
