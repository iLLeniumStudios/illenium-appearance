Framework = {}

function Framework.ESX()
    return GetResourceState("es_extended") == "started"
end

function Framework.QBCore()
    return GetResourceState("qb-core") == "started"
end

function Framework.Ox()
    return GetResourceState("ox_core") == "started"
end

if not (Framework.ESX() or Framework.QBCore() or Framework.Ox()) then
    print("^1[illenium-appearance] No supported framework is started (es_extended, qb-core / qbx_core or ox_core). Make sure your framework is started before illenium-appearance.^0")
end
