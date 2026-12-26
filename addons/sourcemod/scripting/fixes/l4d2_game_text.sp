#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <meridian>

// UTIL_HudMessage: channel, XY, two RGBA colors, effect, four timing floats.
#define HUDMSG_HEADER_BYTES (1 + 8 + 8 + 1 + 16)
#define HUDMSG_TEXT_BYTES (255 - HUDMSG_HEADER_BYTES)

public Plugin myinfo =
{
    name = "L4D2 Game Text",
    author = "Northstar",
    description = "Displays map HudMsg instructions as center text on L4D2.",
    version = "1.0.0",
    url = MERIDIAN_URL
};

public void OnPluginStart()
{
    // CGameText::Display has already checked the master, selected the activator
    // or all players, and resolved any SetText changes. Leave the original I/O intact.
    HookUserMessage(GetUserMessageId("HudMsg"), OnHudMsg);
}

Action OnHudMsg(UserMsg id, BfRead msg, const int[] players, int count, bool reliable, bool init)
{
    if (!count || msg.BytesLeft <= HUDMSG_HEADER_BYTES)
        return Plugin_Continue;

    for (int i = 0; i < HUDMSG_HEADER_BYTES; i++)
        msg.ReadByte();

    char text[HUDMSG_TEXT_BYTES];
    if (msg.ReadString(text, sizeof(text)) <= 0)
        return Plugin_Continue;

    // SourceMod cannot start a TextMsg inside a non-intercepting message hook.
    DataPack pack;
    CreateDataTimer(0.0, ShowGameText, pack, TIMER_FLAG_NO_MAPCHANGE);
    pack.WriteString(text);
    for (int i = 0; i < count; i++)
    {
        int client = players[i];
        if (client > 0 && client <= MaxClients && IsClientInGame(client) && !IsFakeClient(client))
            pack.WriteCell(GetClientSerial(client));
    }
    return Plugin_Continue;
}

Action ShowGameText(Handle timer, DataPack pack)
{
    pack.Reset();
    char text[HUDMSG_TEXT_BYTES];
    pack.ReadString(text, sizeof(text));
    while (pack.IsReadable())
    {
        int client = GetClientFromSerial(pack.ReadCell());
        if (client && IsClientInGame(client))
            PrintCenterText(client, "%s", text);
    }
    return Plugin_Stop;
}
