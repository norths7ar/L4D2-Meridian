// Rows are identified by the engine userid (also in the game log).
// All times in memory are seconds. Export times in ms relative to the trigger.
#define BEFORE_SECONDS 30.0
#define AFTER_SECONDS 15.0
#define MAX_CAPTURE_SECONDS 45.0

enum struct Sample
{
	float at;
	int userid;
	int flags;
	float serverFrame;
	float age;
	float gap;
	float ackIdle;
	int sequenceStep;
	int received;
	int sent;
	int ackStep;
	float remoteFrame;
	float remoteJitter;
	float rtt;
	float loss;
	float choke;
	float fakeLagMs;
	bool clientStall;
}

static ArrayList s_rows;
static int s_capacity, s_first, s_next;
static float s_trigger, s_lastAlert;
static int s_wallTime;
static bool s_capturing;
static File s_file;
static int s_cursor, s_stop;
static float s_origin;
static int s_retryAfter;

void InitRecording()
{
	// Leave headroom for polling jitter and draining an incident after its tail.
	delete s_rows;
	s_capacity = MaxClients * 900;
	s_rows = new ArrayList(sizeof(Sample), s_capacity);
}

void Record(const Sample row)
{
	if (s_next - s_first == s_capacity) s_first++;
	s_rows.SetArray(s_next++ % s_capacity, row, sizeof(Sample));
}

static void FinishWriting()
{
	if (s_file == null) return;
	s_file.WriteLine("end");
	delete s_file;
}

static void WriteFailed()
{
	delete s_file;
	s_retryAfter = GetTime() + 60;
	LogError("Cannot write network incident; retrying in one minute");
}

void WriteBatch(int limit)
{
	if (s_file == null) return;
	Sample row;
	while (s_cursor < s_stop && limit-- > 0)
	{
		s_rows.GetArray(s_cursor++ % s_capacity, row, sizeof(Sample));
		if (!s_file.WriteLine("%.0f,%d,%d,%.1f,%.1f,%.1f,%.1f,%d,%d,%d,%d,%.1f,%.1f,%.1f,%.2f,%.2f,%.0f,%s",
			(row.at - s_origin) * 1000.0, row.userid, row.flags, row.serverFrame * 1000.0,
			row.age * 1000.0, row.gap * 1000.0, row.ackIdle * 1000.0,
			row.sequenceStep, row.received, row.sent, row.ackStep,
			row.remoteFrame * 1000.0, row.remoteJitter * 1000.0,
			row.rtt * 1000.0, row.loss * 100.0, row.choke * 100.0, row.fakeLagMs,
			row.clientStall ? "疑似客户端卡帧" : ""))
		{
			WriteFailed();
			return;
		}
	}
	if (s_cursor == s_stop) FinishWriting();
}

static void SaveIncident(const char[] reason)
{
	s_capturing = false;
	if (GetTime() < s_retryAfter) return;
	WriteBatch(s_capacity);

	char date[16], clock[16], map[PLATFORM_MAX_PATH], path[PLATFORM_MAX_PATH];
	FormatTime(date, sizeof(date), "%Y%m%d", s_wallTime);
	FormatTime(clock, sizeof(clock), "%H:%M:%S", s_wallTime);
	GetCurrentMap(map, sizeof(map));
	BuildPath(Path_SM, path, sizeof(path), "logs/network_%s.log", date);
	s_file = OpenFile(path, "a");
	if (s_file == null)
	{
		WriteFailed();
		return;
	}

	s_cursor = s_first;
	s_stop = s_next;
	s_origin = s_trigger;
	s_file.WriteLine("incident %s %s map=%s end=%s", date, clock, map, reason);
	s_file.WriteLine("ms,userid,flags,server_ms,age_ms,gap_ms,ack_idle_ms,seq_delta,rx,tx,ack_delta,client_ms,jitter_ms,rtt_ms,loss_pct,choke_pct,fakelag_ms,hint");
}

void UpdateRecording(float now, bool alert, bool newAlert)
{
	if (!s_capturing)
	{
		Sample oldest;
		while (s_first < s_next)
		{
			s_rows.GetArray(s_first % s_capacity, oldest, sizeof(Sample));
			if (now - oldest.at <= BEFORE_SECONDS) break;
			s_first++;
		}
		// Re-arm per client and condition. A sustained loss alarm must not
		// hide a later receive gap on this client or another player.
		if (!newAlert) return;
		s_capturing = true;
		s_trigger = now;
		s_wallTime = GetTime();
	}
	if (alert) s_lastAlert = now;
	if (now - s_lastAlert >= AFTER_SECONDS)
		SaveIncident("quiet");
	else if (now - s_trigger >= MAX_CAPTURE_SECONDS)
		SaveIncident("limit");
}

void EndRecording(const char[] reason)
{
	if (s_capturing) SaveIncident(reason);
	// A pause or round end may cut the tail short. Keep draining on subsequent
	// frames; only a level change or unload can take those frames away.
	s_first = s_next;
}

void DrainRecording()
{
	WriteBatch(s_capacity);
	s_first = s_next = 0;
}
