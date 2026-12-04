MZOrgTerminal = MZOrgTerminal or {}

local terminal = Config.Terminal
local sessions, generations = {}, {}

local function identity(src)
  local result = MZOrgCore.Call('ResolvePlayerIdentity', src)
  if type(result) ~= 'table' or result.ok ~= true or result.active ~= true or not result.sessionId
    or not result.characterId or not result.citizenid then return nil end
  return result
end

local function proximity(src)
  if GetPlayerRoutingBucket(src) ~= terminal.bucket then return false, 'wrong_bucket' end
  local ped = GetPlayerPed(src)
  if not ped or ped == 0 then return false, 'player_unavailable' end
  local pos = GetEntityCoords(ped)
  if not pos then return false, 'player_unavailable' end
  local dx, dy, dz = pos.x - terminal.coords.x, pos.y - terminal.coords.y, pos.z - terminal.coords.z
  if dx * dx + dy * dy + dz * dz > terminal.radius * terminal.radius then return false, 'too_far' end
  return true
end

local function check(src, expected, computerId)
  local current = identity(src)
  if not current then return nil, 'identity_unavailable' end
  if expected and (current.sessionId ~= expected.sessionId or current.characterId ~= expected.characterId
    or current.citizenid ~= expected.citizenid) then return nil, 'identity_changed' end
  if computerId ~= terminal.computerId then return nil, 'wrong_terminal' end
  local nearby, err = proximity(src)
  if not nearby then return nil, err end
  local active, org = MZOrgSecurity.RequireActiveOrg(terminal.orgCode)
  if not active or not org.id then return nil, 'org_unavailable' end
  if not MZOrgService.getMembership(current.citizenid, org.id) then return nil, 'not_member' end
  if not MZOrgService.hasOrgPermission(current.citizenid, org.id, 'org.view') then return nil, 'forbidden' end
  local organization = MZOrgSession.ResolveOrganization(src, terminal.orgCode)
  if not organization or organization.entryAllowed ~= true then return nil, 'forbidden' end
  local after = identity(src)
  if not after or current.sessionId ~= after.sessionId or current.characterId ~= after.characterId
    or current.citizenid ~= after.citizenid then return nil, 'identity_changed' end
  nearby, err = proximity(src)
  if not nearby then return nil, err end
  return current, nil, organization
end

function MZOrgTerminal.Revoke(src, reason)
  generations[src] = (generations[src] or 0) + 1
  local session = sessions[src]
  if not session then return end
  sessions[src] = nil
  TriggerEvent('mz_org:internal:terminalRevoked', src, reason or 'closed', session.transport)
end

function MZOrgTerminal.Open(src, computerId, transport)
  src = MZOrgSecurity.NormalizeSource(src)
  if not src or (transport ~= 'sd' and transport ~= 'fallback') then return false, 'invalid_request' end
  if transport == 'fallback' and GetResourceState('sd-computers') ~= 'stopped'
    and GetResourceState('sd-computers') ~= 'missing' then return false, 'sd_running' end
  if transport == 'sd' and GetResourceState('sd-computers') ~= 'started' then return false, 'sd_unavailable' end
  MZOrgTerminal.Revoke(src, 'reopened')
  local generation = generations[src]
  local current, err = check(src, nil, computerId)
  if not current then return false, err end
  if generation ~= generations[src] then return false, 'session_changed' end
  if transport == 'sd' and GetResourceState('sd-computers') ~= 'started' then return false, 'sd_unavailable' end
  if transport == 'fallback' and GetResourceState('sd-computers') ~= 'stopped'
    and GetResourceState('sd-computers') ~= 'missing' then return false, 'sd_running' end
  sessions[src] = { sessionId = current.sessionId, characterId = current.characterId,
    citizenid = current.citizenid, computerId = computerId, transport = transport }
  return true
end

function MZOrgTerminal.Authorize(src, orgCode)
  local session = sessions[src]
  if not session then return false, 'session_closed' end
  if orgCode ~= terminal.orgCode then return false, 'wrong_organization' end
  if session.transport == 'fallback' and GetResourceState('sd-computers') ~= 'stopped'
    and GetResourceState('sd-computers') ~= 'missing' then
    MZOrgTerminal.Revoke(src, 'sd_running')
    return false, 'sd_running'
  end
  if session.transport == 'sd' and GetResourceState('sd-computers') ~= 'started' then
    MZOrgTerminal.Revoke(src, 'sd_unavailable')
    return false, 'sd_unavailable'
  end
  local _, err, organization = check(src, session, session.computerId)
  if sessions[src] ~= session then return false, 'session_changed' end
  if err then MZOrgTerminal.Revoke(src, err); return false, err end
  return true, organization
end

-- Staff bypass is action-specific; a staff workspace alone is never a permission.
local staffGrants = {
  listOrgs = { 'staff.orgs.view', 'staff.orgs.manage', 'staff.orgs.create', 'staff.orgs.set_leader' },
  getOrg = { 'staff.orgs.view', 'staff.orgs.manage', 'staff.orgs.create', 'staff.orgs.set_leader' },
  createOrgFromTemplate = { 'staff.orgs.create' },
  updateOrgBasic = { 'staff.orgs.manage' }, createGrade = { 'staff.orgs.manage' },
  updateGradeBasic = { 'staff.orgs.manage' }, archiveOrg = { 'staff.orgs.manage' },
  reactivateOrg = { 'staff.orgs.manage' }, disableGrade = { 'staff.orgs.manage' },
  reactivateGrade = { 'staff.orgs.manage' }, addGradePermission = { 'staff.orgs.manage' },
  removeGradePermission = { 'staff.orgs.manage' },
  listMembers = { 'staff.members.invite', 'staff.members.remove', 'staff.members.promote', 'staff.members.demote' },
  inviteMember = { 'staff.members.invite' }, removeMember = { 'staff.members.remove' },
  promoteMember = { 'staff.members.promote' }, demoteMember = { 'staff.members.demote' },
  setOrgLeader = { 'staff.orgs.set_leader' }, listLogs = { 'staff.logs.view' }
}

local orgGrants = {
  listMembers = { 'members.view', 'org.view' }, inviteMember = { 'members.invite', 'manage.members' },
  removeMember = { 'members.remove', 'members.kick', 'manage.members' },
  promoteMember = { 'members.promote', 'manage.members' }, demoteMember = { 'members.demote', 'manage.members' },
  setOrgLeader = { 'members.set_leader' }, getOrgAccess = { 'org.view', 'members.view', 'manage.permissions', 'manage.members' },
  getOrgBank = { 'account.view', 'org.view' }, listOrgBankTransactions = { 'account.view', 'org.view' },
  depositOrgBank = { 'account.deposit', 'account.manage', 'manage.account' },
  withdrawOrgBank = { 'account.withdraw', 'account.manage', 'manage.account' },
  listRecruitment = { 'recruitment.view', 'recruitment.manage', 'members.invite', 'manage.members' },
  getRecruitment = { 'recruitment.view', 'recruitment.manage', 'members.invite', 'manage.members' },
  createRecruitment = { 'recruitment.manage', 'members.invite', 'manage.members' },
  approveRecruitment = { 'recruitment.manage', 'members.invite', 'manage.members' },
  rejectRecruitment = { 'recruitment.manage', 'members.invite', 'manage.members' },
  cancelRecruitment = { 'recruitment.manage', 'members.invite', 'manage.members' },
  listGoals = { 'goals.view', 'goals.manage', 'org.view' },
  getGoal = { 'goals.view', 'goals.manage', 'org.view' },
  createGoal = { 'goals.manage', 'manage.goals' }, gradeManage = { 'manage.permissions' }, listLogs = { 'logs.view' }
}

local blockedPlayerActions = { getGoal=true, getRecruitment=true, listOrgs=true }
local mutationActions = {
  inviteMember=true, removeMember=true, promoteMember=true, demoteMember=true, setOrgLeader=true,
  depositOrgBank=true, withdrawOrgBank=true, createRecruitment=true, approveRecruitment=true,
  rejectRecruitment=true, cancelRecruitment=true, createGoal=true
}

function MZOrgTerminal.Gate(src, payload, action)
  local context = type(payload) == 'table' and payload._context or nil
  if type(context) == 'table' and context.contextKey == 'staff'
    and MZOrgSession.IsStaffRevision(src, context.sessionRevision) then
    -- The original handler and domain service retain their existing checks.
    return true
  end
  local orgCode = type(payload) == 'table' and payload.orgCode or nil
  local allowed, organization = MZOrgTerminal.Authorize(src, orgCode or terminal.orgCode)
  if not allowed then return false, organization end
  if blockedPlayerActions[action] then return false, 'forbidden' end
  local grants = orgGrants[action]
  if not grants then return true end
  local current = identity(src)
  local active, org = MZOrgSecurity.RequireActiveOrg(terminal.orgCode)
  if not current or not active or not org.id then return false, 'session_unavailable' end
  local granted = false
  for _, capability in ipairs(grants) do
    if MZOrgService.hasOrgPermission(current.citizenid, org.id, capability) then granted = true break end
  end
  if not granted then return false, 'forbidden' end
  local stillAllowed, err = MZOrgTerminal.Authorize(src, terminal.orgCode)
  if not stillAllowed then return false, err end
  granted = false
  for _, capability in ipairs(grants) do
    if MZOrgService.hasOrgPermission(current.citizenid, org.id, capability) then granted = true break end
  end
  if not granted then return false, 'forbidden' end
  local latest = identity(src)
  if not latest or latest.sessionId ~= current.sessionId or latest.characterId ~= current.characterId
    or latest.citizenid ~= current.citizenid then return false, 'identity_changed' end
  local near, nearErr = proximity(src)
  if not near then return false, nearErr end
  return true
end

function MZOrgTerminal.Require(src, requestId, payload, action)
  local ok, err = MZOrgTerminal.Gate(src, payload, action)
  if ok and (action == 'inviteMember' or action == 'approveRecruitment') then
    local context = type(payload) == 'table' and payload._context or nil
    local staff = type(context) == 'table' and context.contextKey == 'staff'
      and MZOrgSession.IsStaffRevision(src, context.sessionRevision)
    if not staff then ok, err = false, 'operation_unavailable' end
  end
  if ok then return true end
  local response = { ok = false, error = err or 'terminal_required' }
  if not MZOrgTerminal.Deliver(requestId, response) then
    TriggerClientEvent('mz_org:client:serverResponse', src, requestId, response)
  end
  return false
end

-- The guard captures server-owned session identity, not a client-provided token.
function MZOrgTerminal.CommitGuard(src, payload, action)
  local captured = sessions[src]
  local context = type(payload) == 'table' and payload._context or nil
  local staffRevision = type(context) == 'table' and context.contextKey == 'staff' and context.sessionRevision or nil
  local revision = type(context) == 'table' and context.sessionRevision or (captured and captured.revision)
  local trustedPayload = { orgCode = type(payload) == 'table' and payload.orgCode or nil,
    _context = staffRevision and { contextKey = 'staff', sessionRevision = staffRevision } or nil }
  return function(actualOrgCode)
    if not staffRevision and actualOrgCode and actualOrgCode ~= terminal.orgCode then return false, 'wrong_organization' end
    if staffRevision then
      if not MZOrgSession.IsStaffRevision(src, staffRevision) then return false, 'session_changed' end
      local staffAllowed = MZOrgSecurity.IsOwner(src)
      for _, permission in ipairs(staffGrants[action] or {}) do
        if MZOrgSecurity.HasGlobalPermission(src, permission) then staffAllowed = true break end
      end
      if staffAllowed then return true end
      return false, 'forbidden'
    end
    if not captured or sessions[src] ~= captured then return false, 'session_changed' end
    if not revision or not MZOrgSession.IsRevisionCurrent(src, revision) then return false, 'stale_revision' end
    local allowed, err = MZOrgTerminal.Gate(src, trustedPayload, action)
    if not allowed then return false, err end
    if sessions[src] ~= captured then return false, 'session_changed' end
    if not MZOrgSession.IsRevisionCurrent(src, revision) then return false, 'stale_revision' end
    return true, captured.citizenid
  end
end

function MZOrgTerminal.Config() return terminal end

local legacyHandlers, pendingResponses, inFlight, targets = {}, {}, {}, {}
function MZOrgTerminal.RecruitmentLock(id)
  local value = tonumber(id)
  if not value or value ~= value or value == math.huge or value < 1 or value % 1 ~= 0 then return nil end
  return 'recruitment:' .. tostring(value)
end
function MZOrgTerminal.RecruitmentCandidateLock(org, citizenid)
  if (type(org) ~= 'string' and type(org) ~= 'number') or (type(citizenid) ~= 'string' and type(citizenid) ~= 'number') then return nil end
  org = tostring(org):gsub('^%s+', ''):gsub('%s+$', ''):sub(1, 48):lower()
  citizenid = tostring(citizenid):gsub('^%s+', ''):gsub('%s+$', ''):sub(1, 64):lower()
  if org == '' or citizenid == '' then return nil end
  return 'candidate:' .. org .. ':' .. citizenid
end
function MZOrgTerminal.BeginOperation(src, target)
  if inFlight[src] or (target and targets[target]) then return false end
  inFlight[src] = target or true
  if target then targets[target] = src end
  return true
end
function MZOrgTerminal.EndOperation(src)
  local target = inFlight[src]
  if type(target) == 'string' and targets[target] == src then targets[target] = nil end
  inFlight[src] = nil
end
local function invokeLegacy(name, handler, src, requestId, payload)
  local action = name:match('([^:]+)$')
  local target = action:match('Recruitment$') and type(payload) == 'table' and MZOrgTerminal.RecruitmentLock(payload.id) or nil
  if action == 'createRecruitment' and type(payload) == 'table' then
    target = MZOrgTerminal.RecruitmentCandidateLock(payload.orgCode, payload.citizenid or payload.targetCitizenId or payload.passport)
  end
  if mutationActions[action] and not MZOrgTerminal.BeginOperation(src, target) then
    MZOrgTerminal.RequireResult(src, requestId, { ok=false, error='operation_in_progress' })
    return
  end
  local ok, err = pcall(handler, src, requestId, payload)
  if mutationActions[action] then MZOrgTerminal.EndOperation(src) end
  if not ok then
    print(('[mz_org] terminal handler failed: %s'):format(tostring(err)))
    MZOrgTerminal.RequireResult(src, requestId, { ok=false, error='operation_failed' })
  end
end
function MZOrgTerminal.RegisterLegacy(name, handler)
  legacyHandlers[name] = function(src, requestId, payload) return invokeLegacy(name, handler, src, requestId, payload) end
  RegisterNetEvent(name, function(requestId, payload) legacyHandlers[name](source, requestId, payload) end)
end
function MZOrgTerminal.RequireResult(src, requestId, response)
  if not MZOrgTerminal.Deliver(requestId, response) then
    TriggerClientEvent('mz_org:client:serverResponse', src, requestId, response)
  end
end
function MZOrgTerminal.Deliver(requestId, response)
  local pending = pendingResponses[requestId]
  if not pending then return false end
  pending.response = response
  return true
end

local endpointEvents = {
  ['members:list']='listMembers', ['members:invite']='inviteMember',
  ['members:promote']='promoteMember', ['members:demote']='demoteMember',
  ['members:remove']='removeMember', ['members:setLeader']='setOrgLeader',
  ['org-access:get']='getOrgAccess', ['org-bank:get']='getOrgBank',
  ['org-bank:transactions']='listOrgBankTransactions', ['org-bank:deposit']='depositOrgBank',
  ['org-bank:withdraw']='withdrawOrgBank', ['recruitment:list']='listRecruitment',
  ['recruitment:create']='createRecruitment', ['recruitment:approve']='approveRecruitment',
  ['recruitment:reject']='rejectRecruitment', ['recruitment:cancel']='cancelRecruitment',
  ['goals:list']='listGoals', ['goals:create']='createGoal', ['logs:list']='listLogs'
}

local function bridgeCaller() return GetInvokingResource() == 'mz_sd_bridge' end

exports('TerminalComputerId', function()
  if not bridgeCaller() then return nil end
  return terminal.computerId
end)

exports('TerminalCanOffer', function(src, computerId)
  if not bridgeCaller() then return false end
  return check(src, nil, computerId) ~= nil
end)

exports('TerminalOpen', function(src, computerId)
  if not bridgeCaller() then return false, 'forbidden_caller' end
  return MZOrgTerminal.Open(src, computerId, 'sd')
end)

exports('TerminalClose', function(src)
  if not bridgeCaller() then return false end
  local session = sessions[src]
  if session and session.transport == 'sd' then MZOrgTerminal.Revoke(src, 'closed') end
  return true
end)

exports('TerminalSession', function(src)
  if not bridgeCaller() then return { ok = false, error = 'forbidden_caller' } end
  local allowed, err = MZOrgTerminal.Authorize(src, terminal.orgCode)
  if not allowed then return { ok = false, error = err } end
  local session = sessions[src]
  local built, buildErr = MZOrgSession.Build(src, { requestedEntry = 'organization', requestedOrgCode = terminal.orgCode })
  if not built then return { ok = false, error = buildErr or 'session_unavailable' } end
  allowed, err = MZOrgTerminal.Authorize(src, terminal.orgCode)
  if not allowed or sessions[src] ~= session then return { ok = false, error = err or 'session_changed' } end
  local raw = built.organizations and built.organizations[1]
  if not raw or raw.code ~= terminal.orgCode then return { ok = false, error = 'forbidden' } end
  local presentation = type(raw.presentation) == 'table' and raw.presentation or {}
  local theme = type(presentation.theme) == 'table' and presentation.theme or {}
  local member = type(raw.membership) == 'table' and raw.membership or {}
  local org = {
    code = raw.code, name = raw.name, type = raw.type, grade = raw.grade,
    membership = { grade = raw.grade, isPrimary = member.isPrimary, isDuty = member.isDuty, joinedAt = member.joinedAt },
    features = raw.features, capabilities = raw.capabilities, flags = raw.flags,
    presentation = { accent = presentation.accent or theme.accent, accent2 = presentation.accent2 or theme.accent2,
      logoUrl = MZOrgMenuProfiles.ValidLogoUrl(presentation.logoUrl) and presentation.logoUrl or nil },
    entryAllowed = raw.entryAllowed
  }
  session.revision = built.revision
  return { ok = true, data = { revision = built.revision, user = { name = built.user and built.user.name or 'Membro' }, organizations = { org }, actionCapabilities = { ['members:setLeader'] = false } } }
end)

exports('TerminalRequest', function(src, action, envelope)
  if not bridgeCaller() then return { ok = false, error = 'forbidden_caller' } end
  if type(envelope) ~= 'table' or type(envelope.data) ~= 'table' or envelope.orgCode ~= terminal.orgCode then
    return { ok = false, error = 'invalid_request' }
  end
  local current = sessions[src]
  if not current then return { ok = false, error = 'session_closed' } end
  if not current.revision or current.revision ~= envelope.revision or not MZOrgSession.IsRevisionCurrent(src, current.revision) then
    return { ok = false, error = 'stale_revision' }
  end
  -- This endpoint is staff-only; the organization capability controls a separate transfer flow.
  if action == 'members:setLeader' then
    local allowed, reason = MZOrgTerminal.Authorize(src, terminal.orgCode)
    if not allowed then return { ok = false, error = reason } end
    return { ok = false, error = 'staff_permission_required' }
  end
  local event = endpointEvents[action]
  local handler = event and legacyHandlers['mz_org:server:' .. event]
  if not handler then return { ok = false, error = 'unknown_action' } end
  local payload = {}
  for key, value in pairs(envelope.data) do payload[key] = value end
  payload.orgCode = terminal.orgCode
  payload._context = nil
  local allowed, reason = MZOrgTerminal.Gate(src, payload, event)
  if not allowed then return { ok = false, error = reason } end
  local request = {}
  local pending = {}
  pendingResponses[request] = pending
  local ok = pcall(handler, src, request, payload)
  pendingResponses[request] = nil
  if not ok then return { ok = false, error = 'operation_failed' } end
  if mutationActions[event] and pending.response and pending.response.ok then return pending.response end
  allowed, reason = MZOrgTerminal.Authorize(src, terminal.orgCode)
  if not allowed or sessions[src] ~= current then return { ok = false, error = reason or 'session_changed' } end
  if not MZOrgSession.IsRevisionCurrent(src, current.revision) then return { ok = false, error = 'stale_revision' } end
  if action == 'logs:list' and pending.response and pending.response.ok and type(pending.response.data) == 'table' then
    for _, row in ipairs(pending.response.data) do if type(row) == 'table' then row.meta = nil end end
  end
  return pending.response or { ok = false, error = 'operation_failed' }
end)

RegisterNetEvent('mz_org:server:terminalFallbackOpen', function()
  local src = source
  local ok, err = MZOrgTerminal.Open(src, terminal.computerId, 'fallback')
  TriggerClientEvent('mz_org:client:terminalFallbackResult', src, ok, err)
end)

RegisterNetEvent('mz_org:server:terminalFallbackClose', function()
  local session = sessions[source]
  if session and session.transport == 'fallback' then MZOrgTerminal.Revoke(source, 'closed') end
end)

AddEventHandler('mz_org:internal:terminalRevoked', function(src, reason, transport)
  if transport == 'fallback' then TriggerClientEvent('mz_org:client:terminalFallbackRevoked', src, reason) end
end)

AddEventHandler('mz_org:internal:organizationChanged', function(change)
  if type(change) ~= 'table' or change.orgCode ~= terminal.orgCode then return end
  for src in pairs(sessions) do MZOrgTerminal.Revoke(src, 'organization_changed') end
end)

AddEventHandler('playerDropped', function() MZOrgTerminal.Revoke(source, 'disconnected') end)
AddEventHandler('mz_core:server:identitySessionClosed', function(src) MZOrgTerminal.Revoke(src, 'identity_changed') end)
AddEventHandler('onResourceStop', function(resource)
  if resource == 'sd-computers' or resource == 'mz_sd_bridge' then
    for src, session in pairs(sessions) do
      if session.transport == 'sd' then MZOrgTerminal.Revoke(src, 'sd_unavailable') end
    end
  elseif resource == GetCurrentResourceName() then
    for src in pairs(sessions) do MZOrgTerminal.Revoke(src, 'resource_stopped') end
  end
end)
CreateThread(function()
  while true do
    Wait(1000)
    for src in pairs(sessions) do MZOrgTerminal.Authorize(src, terminal.orgCode) end
  end
end)
