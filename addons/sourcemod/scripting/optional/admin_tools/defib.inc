Action CommandDefib(int client, int args)
{
	if (!AdminWeapons_CanSpawn(client, "sm_defib")) return Plugin_Handled;
	if (!PlayerManager_IsRoundLive())
	{
		PrintToChat(client, "[SM] %t", "AdminDefibNotLive");
		return Plugin_Handled;
	}
	if (g_defibUsed)
	{
		PrintToChat(client, "[SM] %t", "AdminDefibUsed");
		return Plugin_Handled;
	}
	if (!IsActionTarget(client, true))
	{
		PrintToChat(client, "[SM] %t", "AdminDefibSurvivorOnly");
		return Plugin_Handled;
	}
	if (GetPlayerWeaponSlot(client, L4D_WEAPON_SLOT_MEDKIT) != -1)
	{
		PrintToChat(client, "[SM] %t", "AdminDefibSlotFull");
		return Plugin_Handled;
	}

	// Equipped items are exempt from the map's defibrillator filter.
	ExecutePlayerCheat(client, "give", "defibrillator");
	int item = GetPlayerWeaponSlot(client, L4D_WEAPON_SLOT_MEDKIT);
	char classname[64];
	if (item == -1 || !GetEntityClassname(item, classname, sizeof(classname)) || !StrEqual(classname, "weapon_defibrillator"))
	{
		PrintToChat(client, "[SM] %t", "AdminDefibFailed");
		return Plugin_Handled;
	}
	g_defibUsed = true;
	LogAction(client, -1, "\"%L\" received the team's defibrillator", client);
	return Plugin_Handled;
}
