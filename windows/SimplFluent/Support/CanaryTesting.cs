using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Simpl.Support;

/// <summary>
/// (0.3.125) Canary testing, by invitation: Get canary updates (Developer ▸ Updates) needs a code from the owner's admin
/// center (simplcourses.com/canary/admin; site/src/canary.js). Joining with one gives this copy a token of its own and the
/// owner's public key, both kept in the sealed preferences. While the owner has recording on for this copy, what
/// Shell/CanaryRecorder.cs notes and pictures is sealed here for the owner alone (CanarySeal) and sent every 15 seconds.
///
/// A look every 30 seconds asks whether recording is on. A token the site no longer knows (the owner removed this copy, or
/// started over) is let go of, and the copy goes back to beta updates. Turning canary updates off leaves: the site
/// forgets this copy and everything it sent. And once, at the first start of 0.3.125, a copy that had canary updates on
/// without a code goes back to beta updates (<see cref="Settle"/>).
/// </summary>
public static class CanaryTesting
{
    public const string Site = "https://simplcourses.com";
    private const string DeviceKey = "canary:device", TokenKey = "canary:token", OwnerKey = "canary:key", PrintKey = "canary:fingerprint",
        RecordingKey = "canary:recording", SettledKey = "canary:settled", MovedKey = "canary:moved-to-beta";
    /// <summary>What may wait to be sent (the oldest let go of first) and how much goes at once.</summary>
    private const int MaxWaiting = 40 * 1024 * 1024, MaxSend = 6 * 1024 * 1024, MaxItems = 250;

    private static readonly HttpClient Http = new(new SocketsHttpHandler { UseCookies = false, PooledConnectionLifetime = TimeSpan.FromMinutes(10) }) { Timeout = TimeSpan.FromSeconds(60) };
    private static readonly object Gate = new();
    private static readonly Queue<CanarySeal.Item> waiting = new();
    private static long waitingBytes;
    private static CancellationTokenSource? running;
    private static byte[]? owner;

    /// <summary>Something here changed: joined or left, recording turned on or off, something sent.</summary>
    public static event Action? Changed;

    public static bool Joined => !string.IsNullOrEmpty(Prefs.String(TokenKey));
    /// <summary>Recording on for this copy, as the site last said (and the owner's key as it was when this copy joined).</summary>
    public static bool Recording { get; private set; }
    public static string? Fingerprint => Prefs.String(PrintKey);
    public static string? Device => Prefs.String(DeviceKey);
    /// <summary>Moved back to beta updates by 0.3.125 (said in the Developer window until this copy joins).</summary>
    public static bool MovedToBeta => Prefs.Bool(MovedKey);
    public static DateTime? LastSent { get; private set; }
    /// <summary>How much this copy has sent since it started (sealed, in bytes).</summary>
    public static long Sent { get; private set; }
    public static int Dropped { get; private set; }
    public static string? Problem { get; private set; }
    public static int Waiting { get { lock (Gate) return waiting.Count; } }

    /// <summary>The fingerprint as the admin center shows it: four letters at a time.</summary>
    public static string Spaced(string? fp) => string.Join(" ", Enumerable.Range(0, (fp ?? "").Length / 4).Select(i => fp!.Substring(i * 4, 4)));

    /// <summary>At the app's start (after the preferences): the one move back to beta, then, joined, the looks begin.</summary>
    public static void Start()
    {
        Settle();
        if (Joined) Begin();
    }

    /// <summary>
    /// (0.3.125, once) Canary updates turned on without a code, as every copy before 0.3.125 could: turned off, so this
    /// copy goes back to beta updates. To be a canary again takes a code and the agreement (Shell/CanaryJoinWindow.cs).
    /// </summary>
    private static void Settle()
    {
        if (Prefs.Bool(SettledKey)) return;
        Prefs.Set(SettledKey, true);
        if (!Prefs.Bool(Updates.CanaryKey) || Joined) return;
        Prefs.Set(Updates.CanaryKey, null);
        Prefs.Set(MovedKey, true);
        Log.Write("canary: canary updates now need a code from Simpl's maker; this copy is back on beta updates");
    }

    // ---- joining and leaving --------------------------------------------------------------------------------------------

    /// <summary>Joined with a code: null, or what went wrong, said for the window (with its code, SC-K-…).</summary>
    public static async Task<string?> Join(string code)
    {
        try
        {
            var body = new JsonObject { ["code"] = code.Trim(), ["version"] = Updates.Version, ["os"] = $"Windows {Environment.OSVersion.Version}" };
            // (no ConfigureAwait(false): what follows turns the update switch on, on the window's own thread)
            using var r = await Http.PostAsync($"{Site}/api/canary/join", new StringContent(body.ToJsonString(), Encoding.UTF8, "application/json"));
            var text = await r.Content.ReadAsStringAsync();
            var o = Parse(text);
            if (!r.IsSuccessStatusCode || o?["ok"]?.GetValue<bool>() != true) return Refusal(o, r.StatusCode);
            var key = Convert.FromBase64String(o["key"]?.GetValue<string>() ?? "");
            var fp = o["fingerprint"]?.GetValue<string>() ?? "";
            if (key.Length != 65 || key[0] != 4 || CanarySeal.Fingerprint(key) != fp) return "simplcourses.com answered with a key that doesn’t match its fingerprint, so this copy didn’t join. (SC-K-KEY)";
            Prefs.Set(DeviceKey, o["device"]?.GetValue<string>());
            Prefs.Set(TokenKey, o["token"]?.GetValue<string>());
            Prefs.Set(OwnerKey, Convert.ToBase64String(key));
            Prefs.Set(PrintKey, fp);
            Prefs.Set(MovedKey, null);
            Recording = o["recording"]?.GetValue<bool>() == true;
            Prefs.Set(RecordingKey, Recording ? true : null);
            Log.Write($"canary: joined as {Device}; recording {(Recording ? "on" : "off")}; the owner's key {fp}");
            Updates.Canary = true;
            Begin();
            Say();
            return null;
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException)
        {
            return "Simpl couldn’t reach simplcourses.com. Check your internet connection and try again. (SC-K-NET)";
        }
        catch (Exception e)
        {
            Log.Write("canary: joining failed: " + e.Message);
            return "That didn’t work. Try again in a moment. (SC-K-500)";
        }
    }

    private static string Refusal(JsonObject? o, HttpStatusCode status)
    {
        var message = o?["message"]?.GetValue<string>() ?? "That didn’t work. Try again in a moment.";
        var code = o?["code"]?.GetValue<string>() ?? $"SC-K-{(int)status}";
        return status == HttpStatusCode.Forbidden ? $"That code isn’t right, has been used, or has run out. Ask for a new one. ({code})" : $"{message} ({code})";
    }

    /// <summary>Canary updates turned off: recording stops at once, and the site forgets this copy and all it sent.</summary>
    public static void Leave()
    {
        var token = Prefs.String(TokenKey);
        Forget("left");
        if (token == null) return;
        _ = Task.Run(async () =>
        {
            try
            {
                using var req = new HttpRequestMessage(HttpMethod.Post, $"{Site}/api/canary/leave") { Content = new StringContent("{}", Encoding.UTF8, "application/json") };
                req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
                using var r = await Http.SendAsync(req).ConfigureAwait(false);
                Log.Write($"canary: the site told this copy left ({(int)r.StatusCode})");
            }
            catch (Exception e) { Log.Write("canary: the site could not be told this copy left: " + e.Message); }
        });
    }

    /// <summary>No longer a tester (left, removed by the owner): the token and key let go of, back on beta updates.</summary>
    private static void Forget(string why)
    {
        running?.Cancel();
        running = null;
        lock (Gate) { waiting.Clear(); waitingBytes = 0; }
        owner = null;
        foreach (var k in new[] { DeviceKey, TokenKey, OwnerKey, PrintKey, RecordingKey }) Prefs.Set(k, null);
        Recording = false;
        Log.Write($"canary: {why}; back on beta updates");
        Updates.Canary = false;
        Say();
    }

    // ---- the looks and the sending ----------------------------------------------------------------------------------------

    private static void Begin()
    {
        if (running != null) return;
        try { owner = Convert.FromBase64String(Prefs.String(OwnerKey) ?? ""); } catch { owner = null; }
        if (owner is not { Length: 65 }) { Forget("this copy's canary key could not be read"); return; }
        Recording = Prefs.Bool(RecordingKey);
        running = new CancellationTokenSource();
        var ct = running.Token;
        _ = Task.Run(() => Loop(ct));
    }

    private static async Task Loop(CancellationToken ct)
    {
        var looked = DateTime.MinValue;
        var sent = DateTime.UtcNow;
        var wait = TimeSpan.Zero;
        while (!ct.IsCancellationRequested)
        {
            try
            {
                if (DateTime.UtcNow - looked > TimeSpan.FromSeconds(30)) { looked = DateTime.UtcNow; await Look(ct).ConfigureAwait(false); }
                long bytes;
                lock (Gate) bytes = waitingBytes;
                if (Recording && bytes > 0 && (DateTime.UtcNow - sent > TimeSpan.FromSeconds(15) + wait || bytes > 3 * 1024 * 1024))
                {
                    sent = DateTime.UtcNow;
                    wait = await Send(ct).ConfigureAwait(false) ? TimeSpan.Zero : TimeSpan.FromSeconds(Math.Min(300, Math.Max(30, wait.TotalSeconds * 2)));
                }
                await Task.Delay(1000, ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException) { return; }
            catch (Exception e)
            {
                Problem = e.Message;
                try { await Task.Delay(5000, ct).ConfigureAwait(false); } catch (OperationCanceledException) { return; }
            }
        }
    }

    private static HttpRequestMessage Ask(string op, HttpContent content)
    {
        var req = new HttpRequestMessage(HttpMethod.Post, $"{Site}/api/canary/{op}") { Content = content };
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", Prefs.String(TokenKey));
        return req;
    }

    /// <summary>Whether recording is on: asked of the site every 30 seconds.</summary>
    private static async Task Look(CancellationToken ct)
    {
        try
        {
            using var req = Ask("status", new StringContent(new JsonObject { ["version"] = Updates.Version }.ToJsonString(), Encoding.UTF8, "application/json"));
            using var r = await Http.SendAsync(req, ct).ConfigureAwait(false);
            if (r.StatusCode == HttpStatusCode.Unauthorized) { OnUi(() => Forget("simplcourses.com no longer knows this copy as a canary tester")); return; }
            var o = Parse(await r.Content.ReadAsStringAsync(ct).ConfigureAwait(false));
            if (!r.IsSuccessStatusCode || o == null) { Problem = $"simplcourses.com answered {(int)r.StatusCode}"; return; }
            // (a key not the one this copy joined with: nothing is sealed for it — the owner started over, and this copy
            //  has to be invited again)
            var same = o["fingerprint"]?.GetValue<string>() == Fingerprint;
            Set(o["recording"]?.GetValue<bool>() == true && same);
            Problem = same ? null : "The owner's key changed; recording waits until this copy joins again.";
        }
        catch (HttpRequestException e) { Problem = "simplcourses.com could not be reached: " + e.Message; }
    }

    private static void Set(bool recording)
    {
        if (recording == Recording) return;
        Recording = recording;
        Prefs.Set(RecordingKey, recording ? true : null);
        Log.Write($"canary: recording {(recording ? "started" : "stopped")} by Simpl's maker");
        if (!recording) lock (Gate) { waiting.Clear(); waitingBytes = 0; }
        OnUi(Say);
    }

    /// <summary>
    /// Something to send, sealed at once for the owner (the plain bytes are not kept): 1 what happened (gzipped JSON), 2 a
    /// picture (a JPEG). Its id (hex), which a picture's note names; null when nothing is being recorded.
    /// </summary>
    public static string? Add(byte kind, byte[] plain, DateTime at)
    {
        var key = owner;
        if (!Recording || key == null) return null;
        var id = RandomNumberGenerator.GetBytes(16);
        var item = new CanarySeal.Item(kind, id, new DateTimeOffset(at).ToUnixTimeMilliseconds(), CanarySeal.Seal(key, id, plain));
        if (item.Data.Length > 1900 * 1024) { Dropped++; return null; }
        lock (Gate)
        {
            waiting.Enqueue(item);
            waitingBytes += item.Data.Length;
            while (waitingBytes > MaxWaiting && waiting.Count > 0) { waitingBytes -= waiting.Dequeue().Data.Length; Dropped++; }
        }
        return Convert.ToHexString(id).ToLowerInvariant();
    }

    /// <summary>What is waiting, sent (6 MB at most at once): true when the site took it, or turned it away for good.</summary>
    private static async Task<bool> Send(CancellationToken ct)
    {
        List<CanarySeal.Item> batch = new();
        lock (Gate)
        {
            long size = 0;
            foreach (var it in waiting)
            {
                if (batch.Count >= MaxItems || (batch.Count > 0 && size + it.Data.Length > MaxSend)) break;
                batch.Add(it);
                size += it.Data.Length;
            }
        }
        if (batch.Count == 0) return true;
        var body = new ByteArrayContent(CanarySeal.Pack(batch));
        body.Headers.ContentType = new MediaTypeHeaderValue("application/octet-stream");
        using var req = Ask("send", body);
        HttpResponseMessage r;
        try { r = await Http.SendAsync(req, ct).ConfigureAwait(false); }
        catch (HttpRequestException e) { Problem = "simplcourses.com could not be reached: " + e.Message; return false; }
        using (r)
        {
            if (r.StatusCode == HttpStatusCode.Unauthorized) { OnUi(() => Forget("simplcourses.com no longer knows this copy as a canary tester")); return true; }
            var o = Parse(await r.Content.ReadAsStringAsync(ct).ConfigureAwait(false));
            var gone = r.IsSuccessStatusCode || (int)r.StatusCode is 400 or 413 or 507;
            if (gone)
            {
                lock (Gate)
                    foreach (var it in batch)
                    {
                        if (waiting.Count == 0 || !ReferenceEquals(waiting.Peek(), it)) break;
                        waitingBytes -= waiting.Dequeue().Data.Length;
                    }
            }
            if (r.IsSuccessStatusCode)
            {
                Sent += batch.Sum(b => (long)b.Data.Length);
                LastSent = DateTime.Now;
                Problem = null;
                if (o?["recording"]?.GetValue<bool>() == false) Set(false);
                OnUi(Say);
                return true;
            }
            Problem = $"{o?["message"]?.GetValue<string>() ?? "Not taken"} ({o?["code"]?.GetValue<string>() ?? $"SC-K-{(int)r.StatusCode}"})";
            if (gone) { Dropped += batch.Count; Log.Write($"canary: {batch.Count} items turned away: {Problem}"); }
            OnUi(Say);
            return gone;
        }
    }

    /// <summary>As the app quits: what is waiting, sent if it can be in two seconds.</summary>
    public static void Quit()
    {
        if (!Recording || Waiting == 0) return;
        try { Task.Run(() => Send(CancellationToken.None)).Wait(TimeSpan.FromSeconds(2)); } catch { /* sent next time, or not at all */ }
    }

    private static JsonObject? Parse(string text)
    {
        try { return JsonNode.Parse(text) as JsonObject; } catch { return null; }
    }

    /// <summary>On the UI thread (the update switch and the windows listening are the UI's).</summary>
    private static void OnUi(Action a)
    {
        var d = System.Windows.Application.Current?.Dispatcher;
        if (d == null || d.CheckAccess()) a(); else d.BeginInvoke(a);
    }

    private static void Say()
    {
        try { Changed?.Invoke(); } catch (Exception e) { Log.Write("canary: " + e.Message); }
    }
}
