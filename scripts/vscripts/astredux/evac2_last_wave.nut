// TankA2 is unconditional. Count the team at the actual spawn, not at radio use.
local humans = 0;
local player = null;
while ((player = Entities.FindByClassname(player, "player")) != null)
{
    if (!player.IsSurvivor() || IsPlayerABot(player) || player.IsDead() || player.IsDying())
        continue;

    if (++humans >= 4)
    {
        EntFire("TankA3", "SpawnZombie", "", 0);
        break;
    }
}
