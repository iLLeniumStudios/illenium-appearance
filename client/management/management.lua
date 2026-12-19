if not Config.BossManagedOutfits then return end

Management = {}

Management.ItemIDs = {
    Gang = nil,
    Boss = nil
}

-- No-op defaults so callers work when no management resource is running (and on ox_core); integrations override these
function Management.AddItems() end
function Management.RemoveItems() end
function Management.AddBackMenuItem() end

function Management.IsQB()
    local resName = "qb-management"
    if GetResourceState(resName) ~= "missing" then
        Management.ResourceName = resName
        return true
    end
    return false
end

-- ox_core has no management resource of its own: Config.OxManagementResource names one with qbx_management's exports
function Management.IsOx()
    local resName = Config.OxManagementResource
    if Framework.Ox() and type(resName) == "string" and resName ~= "" and GetResourceState(resName) ~= "missing" then
        Management.ResourceName = resName
        return true
    end
    return false
end

function Management.IsQBX()
    local resName = "qbx_management"
    if GetResourceState(resName) ~= "missing" then
        Management.ResourceName = resName
        return true
    end
    return false
end
