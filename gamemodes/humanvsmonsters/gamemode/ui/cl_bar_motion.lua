-- One independent timeline per bar. Sample before retargeting on rapid hits.
local function ease(from, target, elapsed, duration)
    if elapsed < 0 then return from end
    if duration <= 0 or elapsed >= duration then return target end
    local t = elapsed / duration
    return from + (target - from) * (1 - (1 - t) ^ 3)
end

function HVM.Client.UpdateBar(bar, value, maximum, now, motion)
    local target = math.min(value / maximum, 1)
    if bar.maximum ~= maximum or value > bar.value then
        -- First frame, a new scale or healing: never show false damage.
        bar.maximum, bar.value = maximum, value
        bar.fill, bar.trail = target, target
        bar.hit = nil
    end

    if bar.hit then
        local elapsed = now - bar.hit
        local previous = math.min(bar.value / maximum, 1)
        bar.fill = ease(bar.startFill, previous, elapsed, motion.FillTime)
        bar.trail = math.max(bar.fill, ease(bar.startTrail, previous,
            elapsed - motion.TrailDelay, motion.TrailTime))
        if elapsed >= math.max(motion.FillTime, motion.TrailDelay + motion.TrailTime, motion.ShakeTime) then
            bar.hit = nil
        end
    end

    if value < bar.value then
        bar.strength = math.min(1, 0.32 + (bar.value - value) / maximum * 2)
        bar.hit, bar.value = now, value
        bar.startFill, bar.startTrail = bar.fill, bar.trail
    end

    if not bar.hit or motion.ShakeTime <= 0 then return 0, 0 end
    local phase = (now - bar.hit) / motion.ShakeTime
    if phase >= 1 then return 0, 0 end
    local amplitude = motion.ShakePixels * bar.strength * (1 - phase) ^ 2
    return amplitude * math.cos(phase * 23), amplitude * 0.7 * math.sin(phase * 31)
end
