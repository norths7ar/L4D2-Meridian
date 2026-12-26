#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>

public Plugin myinfo =
{
    name = "Chat and Command Log",
    author = "norths7ar",
    description = "Daily player chat and command input logs",
    version = "1.1.0"
};

enum { Chat, Commands, LogCount }
static const char g_fileNames[][] = { "chat", "commands" };
File g_files[LogCount];
int g_retryAfter[LogCount];
char g_day[9];
char g_map[PLATFORM_MAX_PATH];

// CompetitiveWithAnne's chatlog (venus, 东): capture triggers before BeQuiet
// can hide them and suppress the corresponding sm_ dispatch in the same tick.
int g_chatTick[MAXPLAYERS + 1];
char g_chatKey[MAXPLAYERS + 1][64];

public void OnPluginStart()
{
    AddCommandListener(ObserveInput);
    CreateTimer(5.0, FlushLogs, _, TIMER_REPEAT);
}

public void OnMapStart()
{
    GetCurrentMap(g_map, sizeof(g_map));
}

public void OnClientConnected(int client)
{
    g_chatKey[client][0] = '\0';
}

// A leading space lets players show a command in chat without running it.
bool IsChatCommand(const char[] text)
{
    return text[0] == '!' || text[0] == '/';
}

public void OnClientSayCommand_Post(int client, const char[] command, const char[] args)
{
    if (client <= 0 || !IsClientConnected(client) || IsFakeClient(client)) return;
    if (IsChatCommand(args)) return;
    int start = 0;
    while (args[start] && IsCharSpace(args[start])) start++;
    if (!args[start]) return;
    bool team = StrEqual(command, "say_team", false);
    // BaseChat can be absent or pass these through for unprivileged clients.
    if (args[start] == '@' && (team || args[start + 1] == '@')) return;
    WriteEntry(Chat, client, team ? "TEAM" : "ALL", args);
}

public Action ObserveInput(int client, const char[] command, int argc)
{
    if (client <= 0 || client > MaxClients) return Plugin_Continue;
    bool team = StrEqual(command, "say_team", false);
    bool chat = team || StrEqual(command, "say", false);
    if (!chat && !StrEqual(command, "sm", false) && StrContains(command, "sm_", false) != 0)
        return Plugin_Continue;
    if (!IsClientConnected(client) || IsFakeClient(client)) return Plugin_Continue;
    // Competitive slot binds also send this on servers without ghost warp.
    if (!chat && StrEqual(command, "sm_warpto", false) && !CommandExists(command))
        return Plugin_Continue;

    char input[512];
    GetCmdArgString(input, sizeof(input));
    StripQuotes(input);
    if (chat && !IsChatCommand(input)) return Plugin_Continue;
    TrimString(input);

    char token[64];
    int next = 0;
    if (chat)
    {
        next = BreakString(input, token, sizeof(token));
    }
    else
    {
        strcopy(token, sizeof(token), command);
    }

    int offset = chat ? 1 : 0;
    if (StrContains(token[offset], "sm_", false) == 0) offset += 3;
    if (chat)
    {
        g_chatTick[client] = GetGameTickCount();
        strcopy(g_chatKey[client], sizeof(g_chatKey[]), token[offset]);
    }
    else if (g_chatTick[client] == GetGameTickCount() && StrEqual(g_chatKey[client], token[offset], false))
    {
        g_chatKey[client][0] = '\0';
        return Plugin_Continue;
    }

    // Unknown commands can carry passwords or private messages. Only keep
    // numeric arguments for the wave and slot controls.
    char detail[576];
    if (next < 0 || !input[next])
        strcopy(detail, sizeof(detail), token);
    else if (KeepArguments(token[offset], input[next]))
        FormatEx(detail, sizeof(detail), "%s %s", token, input[next]);
    else
        FormatEx(detail, sizeof(detail), "%s [redacted]", token);

    WriteEntry(Commands, client, chat ? (team ? "TEAM" : "CHAT") : "CMD", detail);
    return Plugin_Continue;
}

bool KeepArguments(const char[] key, const char[] args)
{
    if (!StrEqual(key, "si", false) && !StrEqual(key, "slots", false)) return false;
    for (int i = 0; args[i]; i++)
        if (!IsCharNumeric(args[i]) && args[i] != ' ' && args[i] != '.') return false;
    return true;
}

void WriteEntry(int kind, int client, const char[] channel, const char[] text)
{
    int now = GetTime();
    if (now < g_retryAfter[kind]) return;

    char day[9], time[9];
    FormatTime(day, sizeof(day), "%Y%m%d", now);
    FormatTime(time, sizeof(time), "%H:%M:%S", now);
    if (!StrEqual(day, g_day))
    {
        CloseLogs();
        strcopy(g_day, sizeof(g_day), day);
    }

    if (g_files[kind] == null)
    {
        char path[PLATFORM_MAX_PATH];
        BuildPath(Path_SM, path, sizeof(path), "logs/%s_%s.log", g_fileNames[kind], day);
        g_files[kind] = OpenFile(path, "a");
        if (g_files[kind] == null)
        {
            LogFailure(kind);
            return;
        }
    }

    char auth[32], name[MAX_NAME_LENGTH], line[1024];
    if (!GetClientAuthId(client, AuthId_Steam2, auth, sizeof(auth)))
        FormatEx(auth, sizeof(auth), "pending:#%d", GetClientUserId(client));
    GetClientName(client, name, sizeof(name));
    int length = FormatEx(line, sizeof(line), "%s [%s] [%s] %s <%s> : %s", time, g_map, channel, name, auth, text);
    for (int i = 0; i < length; i++)
        if (line[i] > 0 && line[i] < 32) line[i] = ' ';
    if (!g_files[kind].WriteLine("%s", line)) LogFailure(kind);
}

void LogFailure(int kind)
{
    delete g_files[kind];
    g_retryAfter[kind] = GetTime() + 60;
    LogError("Cannot write logs/%s_%s.log; skipping this log for 60 seconds", g_fileNames[kind], g_day);
}

Action FlushLogs(Handle timer)
{
    for (int i = 0; i < LogCount; i++)
        if (g_files[i] != null && !g_files[i].Flush()) LogFailure(i);
    return Plugin_Continue;
}

void CloseLogs()
{
    for (int i = 0; i < LogCount; i++) delete g_files[i];
}

public void OnMapEnd()
{
    CloseLogs();
}

public void OnPluginEnd()
{
    CloseLogs();
}
