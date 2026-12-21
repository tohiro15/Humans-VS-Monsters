-- HumanVsMonsters | Thin wrapper around Garry's Mod hooks.
-- Use HVM.Events for project events; the engine hook library does the dispatching.

HVM = HVM or {}
HVM.Events = HVM.Events or {}

local PREFIX = "HVM."

function HVM.Events.Add(eventName, identifier, callback)
    assert(isstring(eventName), "HVM.Events.Add: eventName must be a string")
    assert(isstring(identifier), "HVM.Events.Add: identifier must be a string")
    assert(isfunction(callback), "HVM.Events.Add: callback must be a function")

    hook.Add(PREFIX .. eventName, identifier, callback)
end

function HVM.Events.Remove(eventName, identifier)
    if not isstring(eventName) or not isstring(identifier) then return end
    hook.Remove(PREFIX .. eventName, identifier)
end

function HVM.Events.Emit(eventName, ...)
    assert(isstring(eventName), "HVM.Events.Emit: eventName must be a string")
    return hook.Run(PREFIX .. eventName, ...)
end
