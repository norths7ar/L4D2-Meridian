// Run on a dedicated logic_script when the camera takes over. Stop on the
// final camera release, even when the sequence spans several different shots.
local lastUpdate = Time();
local deadline = lastUpdate + 60.0; // Fail open if the final relay never fires.

function PauseDecay()
{
    if (lastUpdate == null || Time() >= deadline)
        return;

    local now = Time();
    local elapsed = now - lastUpdate;
    local player = null;
    while ((player = Entities.FindByClassname(player, "player")) != null)
    {
        if (!player.IsSurvivor() || player.IsDead() || player.IsDying())
            continue;
        if (NetProps.GetPropFloat(player, "m_healthBuffer") <= 0)
            continue;

        // Keep pre-cutscene decay. Damage or pills may reset the timestamp
        // between updates; never advance a fresh buffer beyond the current time.
        local stamp = NetProps.GetPropFloat(player, "m_healthBufferTime");
        NetProps.SetPropFloat(player, "m_healthBufferTime", stamp >= lastUpdate ? now : stamp + elapsed);
    }
    lastUpdate = now;
}

function ResumeDecay()
{
    PauseDecay();
    lastUpdate = null;
}

function TickDecay()
{
    if (lastUpdate == null || Time() >= deadline)
        return;

    PauseDecay();
    EntFire(self.GetName(), "CallScriptFunction", "TickDecay", 0.05);
}

TickDecay();
