// Loaded last on the map's "slay" logic_script. Keep both of its delayed director starts.
if (DirN == 1)
{
    DirGo = function()
    {
        Fire("director", "BeginScript", "astredux_slay1_director", 0.0);
    };
}
else if (DirN == 2 || DirN == 4)
{
    // Only shadow ZSpawn in this entity's scope. Gifts still use the engine's ZSpawn.
    this.ZSpawn <- function(request)
    {
        if (request.type != 8) return ::ZSpawn(request);

        // Fuse and Ship increment this before spawning. Don't tint the next flow Tank.
        Krampus = 0;
        return false;
    };

    if (DirN == 2)
    {
        // Fuse announces a Tank even when its spawn failed.
        local announce = Say;
        Say = function(message)
        {
            if (message != "Something big smells the electricity...") announce(message);
        };
    }
}
