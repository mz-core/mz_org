local pointId = 'mz_org:terminal:fallback'
local registered = false

local function sdUnavailable()
  local state = GetResourceState('sd-computers')
  return state == 'stopped' or state == 'missing'
end

local function removePoint()
  if registered and GetResourceState('mz_interact') == 'started' then
    exports['mz_interact']:RemovePoint(pointId)
  end
  registered = false
end

local function registerPoint()
  if registered or not sdUnavailable() or GetResourceState('mz_interact') ~= 'started' then return end
  local point = Config.Terminal
  registered = exports['mz_interact']:AddPoint({
    id = pointId,
    coords = vector3(point.coords.x, point.coords.y, point.coords.z),
    drawDistance = 10.0, interactDistance = point.radius,
    marker = { enabled = false }, blip = { enabled = false },
    text = { enabled = true, label = '[E] Abrir terminal organizacional' },
    event = { type = 'client', name = 'mz_org:client:terminalFallbackUse' }
  }) == true
end

RegisterNetEvent('mz_org:client:terminalFallbackUse', function()
  if not sdUnavailable() then return end
  TriggerServerEvent('mz_org:server:terminalFallbackOpen')
end)

AddEventHandler('onClientResourceStart', function(resource)
  if resource == 'sd-computers' then
    removePoint()
  elseif resource == GetCurrentResourceName() or resource == 'mz_interact' then
    registerPoint()
  end
end)
AddEventHandler('onClientResourceStop', function(resource)
  if resource == GetCurrentResourceName() then
    removePoint()
  elseif resource == 'mz_interact' then
    registered = false
  elseif resource == 'sd-computers' then
    CreateThread(function()
      Wait(250)
      registerPoint()
    end)
  end
end)
CreateThread(registerPoint)
