#requires -Version 7.0
# Executes production request dispatch, membership policies, YAML storage/recovery and
# packet models against controlled presence/network substitutes. Unity HUD sampling and
# rendering are excluded. All save files are created under a fresh temporary directory.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
function Block([string]$source, [string]$declaration) {
    $start = $source.IndexOf($declaration, [StringComparison]::Ordinal)
    if ($start -lt 0) { throw "Missing declaration: $declaration" }
    $open = $source.IndexOf('{', $start); $depth = 0
    for ($i = $open; $i -lt $source.Length; $i++) {
        if ($source[$i] -eq '{') { $depth++ }
        if ($source[$i] -eq '}') { $depth--; if ($depth -eq 0) { return $source.Substring($start, $i-$start+1) } }
    }
    throw "Unclosed declaration: $declaration"
}
function Wrap([string]$source) { 'namespace Clan {' + $source.Replace('namespace Clan;', '') + "`n}" }
$registry = Get-Content -LiteralPath (Join-Path $root 'ClanRegistry.cs') -Raw
$start = $registry.IndexOf('    public static ClanHudSnapshot? BuildHudSnapshotFor(')
$end = $registry.IndexOf('    private static void SendIdentityFailure(', $start)
$registry = $registry.Remove($start, $end-$start).Insert($start, @'
    private static ClanHudSnapshot? BuildHudSnapshotFor(ClanPlayerRef p, ZNetPeer? peer, string id, long selection, long state) => null;
    private static void InvalidateHudCachesForDisconnectedPlayer(string id) => HudCacheByViewerId.Clear();
'@)
$start = $registry.IndexOf('    private readonly struct HudCandidate')
if ($start -lt 0) { $start = $registry.IndexOf('    private sealed class HudCandidate') }
$end = $registry.IndexOf('    private sealed class RegistryData', $start)
if ($start -lt 0 -or $end -lt 0) { throw 'HUD implementation boundary changed' }
$registry = $registry.Remove($start, $end-$start).Insert($start, "    private sealed class HudViewerCache { }`n")
$models = Get-Content -LiteralPath (Join-Path $root 'ClanModels.cs') -Raw
$persistence = Get-Content -LiteralPath (Join-Path $root 'ClanRegistry.Persistence.cs') -Raw
$groups = Get-Content -LiteralPath (Join-Path $root 'ClanRegistry.SimpleGroup.cs') -Raw
$api = Get-Content -LiteralPath (Join-Path $root 'ClanApi.cs') -Raw
$apiTypes = $api.Substring(0, $api.IndexOf('public enum ClanRenameResultCode'))
$apiMethods = (Block $api 'private static ClanLocalSnapshot CreateLocalSnapshot(').Replace('private static', 'internal static')
$apiMethods += (Block $api 'private static IReadOnlyList<ClanInfo> CreateDirectory(').Replace('private static', 'internal static')
$apiMethods += Block $api 'public static bool CanShareChatWithPeer('
$apiMethods += [regex]::Match($api, 'public static string ChatClanId =>[^;]+;').Value
$source = '#nullable enable' + "`nusing System.Linq; using System.Collections.Generic;`n" + (Wrap $models) + (Wrap $registry) + (Wrap $persistence) + (Wrap $groups) + (Wrap $apiTypes)
$source += "`nnamespace Clan { using System; using System.Linq; using System.Collections.Generic; using System.Collections.ObjectModel; internal static partial class ClanApi { $apiMethods } }`n"
$source += @'
namespace UnityEngine {
    public struct Vector3 { public float x,y,z; public static Vector3 zero => default; public Vector3(float a,float b,float c) { x=a;y=b;z=c; } }
    public static class Time { public static float realtimeSinceStartup = 100; }
}
namespace Splatform {
    public interface IDistributionPlatform { User? LocalUser { get; } }
    public class User { public string PlatformUserID = "Steam_1"; }
    public static class PlatformManager { public static IDistributionPlatform? DistributionPlatform; }
}
public class Player { public static Player? m_localPlayer; public long GetPlayerID() => 1; }
public class Game { public static Game? instance; public Profile? GetPlayerProfile() => null; }
public class Profile { public long GetPlayerID() => 1; public string GetName() => "host"; }
public class ZRpc { }
public class ZNetPeer { public long m_uid; public ZRpc m_rpc = new(); public UnityEngine.Vector3 m_refPos; internal Clan.ClanPlayerRef Player; }
public class ZNet {
    public static ZNet? instance = new(); public bool Server = true; public bool IsServer() => Server;
    public static long GetUID() => 1;
    public struct CharacterId { public long UserID; public bool IsNone()=>UserID==0; }
    public class PlayerInfo { public CharacterId m_characterID; internal Clan.ClanPlayerRef Player; }
    public List<PlayerInfo> GetPlayerList() => Clan.ClanIdentity.Online.Select(p=>new PlayerInfo { Player=p, m_characterID=new CharacterId { UserID=Clan.ClanIdentity.Peers[p.Id].m_uid } }).ToList();
}
public class ZPackage {
    private readonly System.IO.MemoryStream stream = new();
    private readonly System.IO.BinaryReader reader; private readonly System.IO.BinaryWriter writer;
    public ZPackage() { reader = new(stream, System.Text.Encoding.UTF8, true); writer = new(stream, System.Text.Encoding.UTF8, true); }
    public void Write(string v) => writer.Write(v); public void Write(int v) => writer.Write(v);
    public void Write(long v) => writer.Write(v); public void Write(float v) => writer.Write(v);
    public void Write(bool v) => writer.Write(v);
    public void Write(UnityEngine.Vector3 v) { Write(v.x);Write(v.y);Write(v.z); }
    public string ReadString() => reader.ReadString(); public int ReadInt() => reader.ReadInt32();
    public long ReadLong() => reader.ReadInt64(); public float ReadSingle() => reader.ReadSingle();
    public bool ReadBool() => reader.ReadBoolean(); public UnityEngine.Vector3 ReadVector3() => new(ReadSingle(),ReadSingle(),ReadSingle());
    public int Size() => (int)stream.Length; public int GetPos() => (int)stream.Position; public void SetPos(int p) => stream.Position=p;
}
namespace Clan {
    using System; using System.IO; using System.Linq; using System.Collections.Generic;
    public class Config<T> { public T Value; public Config(T value) { Value=value; } }
    public static class ClanPlugin {
        public enum Mode { Full, Simple }
        public static Config<Mode> ConfiguredMode = new(Mode.Full);
        public static Config<bool> ShareClanPositions = new(true);
        public static string DataDirectory = ""; public static Log ClanLogger = new();
    }
    public class Log { public readonly List<string> Errors = new(); public void LogInfo(object v) { } public void LogWarning(object v) { Errors.Add(v.ToString()!); } public void LogError(object v) { Errors.Add(v.ToString()!); } }
    public static class Extensions { public static bool IsOn(this bool value) => value; }
    internal static class ClanIdentity {
        internal static readonly List<ClanPlayerRef> Online = new();
        internal static readonly Dictionary<string,ZNetPeer> Peers = new();
        internal static ClanPlayerRef FromPeer(ZNetPeer? p, out bool retry) { retry=false; return p?.Player ?? default; }
        internal static IEnumerable<ClanPlayerRef> GetOnlinePlayerRefs() => Online;
        internal static ZNetPeer? FindPeer(ClanPlayerRef p) => Online.Contains(p) && Peers.TryGetValue(p.Id,out var peer) ? peer : null;
        internal static ClanPlayerRef FromPlayerInfo(ZNet.PlayerInfo p) => p.Player;
        internal static bool TryMatchRosterPlayer(ZNet.PlayerInfo p,List<ClanPlayerSummary> roster,out ClanPlayerRef player) { player=default;return false; }
    }
    internal readonly struct ClanRecentPlayerEntry {
        internal readonly ClanPlayerRef Player; internal readonly bool IsOnline; internal readonly long LastSeenUtcTicks;
        internal ClanRecentPlayerEntry(ClanPlayerRef player,bool isOnline,long lastSeenUtcTicks) { Player=player;IsOnline=isOnline;LastSeenUtcTicks=lastSeenUtcTicks; }
    }
    internal static class ClanRecentPlayers {
        internal static void RememberPlayer(ClanPlayerRef p) { } internal static void MarkPlayerOffline(ClanPlayerRef p) { }
        internal static IEnumerable<ClanRecentPlayerEntry> GetRecentPlayers() => ClanIdentity.Online.Select(p=>new ClanRecentPlayerEntry(p,true,1));
        internal static bool TryGetPlayer(string id,out ClanPlayerRef p) { p=ClanIdentity.Online.FirstOrDefault(p=>p.Id==id);return p.IsValid; }
    }
    internal static class ClanLocalization {
        internal static string EncodeStatus(string key,params object[] args) => key + ":" + string.Join("|",args);
        internal static string Role(ClanRole role) => role.ToString();
    }
    internal static class ClanEmoji { internal static bool IsAvailableEmblemKey(string key) => key.Length == 0; }
    internal static partial class ClanApi {
        private static bool _initialized=true;
        internal static ClanLocalSnapshot Current => CreateLocalSnapshot(ClanRpc.CurrentSnapshot);
        internal static int WardNotifications, ChatNotifications;
        private static readonly IReadOnlyList<ClanInfo> NoClans=Array.Empty<ClanInfo>();
        internal static void NotifyRegistryChanged() => WardNotifications++;
        internal static void NotifyServerChatAccepted(ClanPlayerRef p,string id,string name,string message) => ChatNotifications++;
    }
    internal static class ClanRpc {
        internal static ClanClientSnapshot CurrentSnapshot = new(); internal static bool IsIdentityReady = true;
        internal static readonly Dictionary<string,ClanClientSnapshot> Delivered = new();
        internal const string IdentityNotReadyStatus="retry", IdentityRejectedStatus="rejected", MutationRateLimitedStatus="limited", StateUnavailableStatus="unavailable";
        internal static bool AllowMutation=true, AllowIdentity=true;
        internal static bool TryPinPeerIdentity(ZNetPeer? peer,ClanPlayerRef actor) => AllowIdentity;
        internal static bool ConsumeMutationRequest(ClanPlayerRef p) => AllowMutation;
        internal static void SendSnapshot(ZNetPeer? peer,ClanClientSnapshot snapshot) { snapshot.Mode=ClanRegistry.ServerMode; if(peer!=null) Delivered[peer.Player.Id]=snapshot; }
        internal static void SendDirectorySnapshot(ZNetPeer? p,ClanDirectorySnapshot s) { }
        internal static void SendHudSnapshot(ZNetPeer? p,ClanHudSnapshot s) { }
        internal static void BroadcastDirectoryInvalidation() { }
        internal static void BroadcastChat(ClanState c,string name,string msg,long id) { }
        internal static void BroadcastPing(ClanState c,ClanPlayerRef p,UnityEngine.Vector3 v) { }
        internal static void BroadcastPosition(ClanState c,ClanPlayerRef p,UnityEngine.Vector3 v) { }
    }
    public static class SimpleGroupTests {
        private static int count;
        private static void Check(bool value,string name) { if(!value) throw new Exception(name); count++; }
        private static ClanPlayerRef P(long id,string name) { var p=new ClanPlayerRef("Steam_"+id,id,name); ClanIdentity.Online.Add(p); ClanIdentity.Peers[p.Id]=new ZNetPeer{Player=p,m_uid=id+100};return p; }
        private static ClanClientSnapshot Snapshot(ClanPlayerRef p) => ClanRegistry.BuildSnapshotFor(p);
        private static ClanClientSnapshot Send(ClanPlayerRef p,ClanRequest request) { ClanRegistry.HandleRequest(ClanIdentity.Peers[p.Id],request);return ClanRpc.Delivered[p.Id]; }
        private static ClanClientSnapshot Invite(ClanPlayerRef a,ClanPlayerRef b) => Send(a,new ClanRequest{Type=ClanRequestType.InviteToGroup,ClanId=Snapshot(a).ClanId,TargetId=b.Id});
        private static void Accept(ClanPlayerRef p) {
            var invite=Snapshot(p).Invite ?? throw new Exception("Missing invitation for "+p+" after "+count+" checks: "+string.Join(";",ClanRpc.Delivered.Values.Select(s=>s.Status))+" "+string.Join(";",ClanPlugin.ClanLogger.Errors));
            Send(p,new ClanRequest{Type=ClanRequestType.AcceptInvite,InviteId=invite.InviteId});
        }
        private static void Leave(ClanPlayerRef p) => Send(p,new ClanRequest{Type=ClanRequestType.LeaveClan,ClanId=Snapshot(p).ClanId});
        private static void Restart(ClanPlugin.Mode mode) { ClanPlugin.ConfiguredMode.Value=mode; ZNet.instance=new ZNet();ClanRegistry.BeginSession(); }
        private static object? Invoke(string name,params object[] args) => typeof(ClanRegistry).GetMethod(name,System.Reflection.BindingFlags.Static|System.Reflection.BindingFlags.NonPublic)!.Invoke(null,args);
        public static int Run(string dir) {
            ClanPlugin.DataDirectory=dir;ClanRegistry.Init(); Restart(ClanPlugin.Mode.Full);
            var a=P(1,"Leader");var b=P(2,"B");var c=P(3,"C");var d=P(4,"D");var e=P(5,"E");var f=P(6,"F");
            var full=Send(a,new ClanRequest{Type=ClanRequestType.CreateClan,ClanName="Original",RequestId=1});
            Check(full.IsLeader && !full.IsSimple,"Full create unchanged");
            Send(a,new ClanRequest{Type=ClanRequestType.Invite,ClanId=full.ClanId,TargetId=b.Id}); Accept(b);
            Check(Snapshot(b).SelfRole==ClanRole.Guest,"Full invite remains Guest");
            string fullPath = Path.Combine(dir, "clans.yml");
            byte[] beforeEdit = File.ReadAllBytes(fullPath);
            int beforeNotify = ClanApi.WardNotifications;
            var edit = new ClanRequest { Type = ClanRequestType.UpdateClanProfile, ClanId = full.ClanId,
                ClanName = "Renamed", Description = "Updated profile" };
            using (var locked = new FileStream(fullPath, FileMode.Open, FileAccess.Read, FileShare.Read)) {
                Send(a, edit);
            }
            Check(Snapshot(a).ClanName == "Original" && File.ReadAllBytes(fullPath).SequenceEqual(beforeEdit)
                && ClanApi.WardNotifications == beforeNotify, "Failed profile edit keeps the prior save and skips notification");
            Send(a, edit);
            Check(Snapshot(b).ClanName == "Renamed" && ClanApi.WardNotifications == beforeNotify + 1,
                "Successful profile edit publishes the new name to the roster");
            Restart(ClanPlugin.Mode.Full);
            Check(Snapshot(a).ClanId == full.ClanId && Snapshot(a).ClanDescription == "Updated profile"
                && Snapshot(b).SelfRole == ClanRole.Guest, "Committed profile and membership survive a reload");
            byte[] fullBytes = File.ReadAllBytes(fullPath);
            Check(!File.ReadAllText(fullPath).Contains("join_order") && File.ReadAllText(fullPath).Contains("format_version: 6"),"Full format unchanged");
            Restart(ClanPlugin.Mode.Simple);
            int simpleNotifications=ClanApi.WardNotifications;
            Check(!Snapshot(a).HasClan && Snapshot(a).IsSimple,"Simple does not import Full members");
            Invite(a,b);string group=Snapshot(a).ClanId;string invite=Snapshot(b).Invite!.InviteId;
            Check(Snapshot(a).IsLeader && !Snapshot(b).HasClan,"First invite creates only inviter membership");
            Send(c,new ClanRequest{Type=ClanRequestType.AcceptInvite,InviteId=invite});Check(!Snapshot(c).HasClan,"Cannot accept another character invitation");
            Accept(b);Check(Snapshot(b).SelfRole==ClanRole.Member && Snapshot(b).ClanId==group,"Acceptance creates normal member");
            Send(b,new ClanRequest{Type=ClanRequestType.AcceptInvite,InviteId=invite});Check(Snapshot(a).Roster.Count==2,"Duplicate acceptance idempotent");
            Invite(b,c);Accept(c);Check(Snapshot(c).ClanId==group,"Every member can invite");
            Invite(a,d);string dInvite=Snapshot(d).Invite!.InviteId;Invite(c,d);Check(Snapshot(d).Invite!.InviteId==dInvite,"Pending invite not replaced");
            Send(d,new ClanRequest{Type=ClanRequestType.DeclineInvite,InviteId=dInvite});Check(Snapshot(d).Invite==null,"Decline invitation");
            Send(b,new ClanRequest{Type=ClanRequestType.KickPlayer,ClanId=group,TargetId=c.Id});Check(Snapshot(c).HasClan,"Member cannot kick");
            Send(b,new ClanRequest{Type=ClanRequestType.TransferLeadership,ClanId=group,TargetId=c.Id});Check(Snapshot(a).IsLeader,"Member cannot transfer leadership");
            Send(a,new ClanRequest{Type=ClanRequestType.KickPlayer,ClanId=group,TargetId=a.Id});Check(Snapshot(a).IsLeader,"Leader cannot kick self");
            foreach(var type in new[]{ClanRequestType.CreateClan,ClanRequestType.Apply,ClanRequestType.SetRole,ClanRequestType.RenameClan,ClanRequestType.UpdateClanProfile,ClanRequestType.AcceptApplication,ClanRequestType.CancelApplication}) {
                var rejected=Send(a,new ClanRequest{Type=type,ClanId=group,ClanName="Changed",TargetId=b.Id,Role=ClanRole.Officer});
                Check(rejected.Status.StartsWith("group_status_action_unavailable"),"Reject Full-only "+type);
            }
            Check(ClanRegistry.ResolveWardAuthorization(a.PlatformId,a.CharacterPlayerId,out var ward,out _)==ClanWardAuthorizationResolution.ResolvedNoAuthorization && ward=="","No group ward authorization");
            Check(ClanRegistry.ResolveMemberships(a.PlatformId,a.CharacterPlayerId,out var primary,out _,out var guest,out _)==ClanMembershipResolution.Resolved && primary=="" && guest=="","No public group clan memberships");
            var api=ClanApi.CreateLocalSnapshot(Snapshot(a));Check(api.IsReady && !api.HasClan && !api.HasAnyClan && api.Members.Count==0,"No group leakage in public snapshot");
            ClanRpc.CurrentSnapshot=Snapshot(a);
            Check(ClanApi.ChatClanId==group && !ClanApi.Current.HasClan && ClanApi.CanShareChatWithPeer(group,ClanIdentity.Peers[b.Id].m_uid),"Simple chat/itemlink works with empty public Clan state");
            Check(!ClanApi.CanShareChatWithPeer(group,ClanIdentity.Peers[d.Id].m_uid),"Other group/ungrouped cannot request itemlink");
            Check(ClanRegistry.ResolveSocialGroup(a)==group,"Internal social membership retained");
            var directory=ClanRegistry.BuildDirectoryFor(b,1);Check(directory.PublicClans.Count==0 && directory.Players.Single(p=>p.PlayerId==d.Id).CanInvite,"No clan directory and ordinary member can invite");
            int notifications=ClanApi.ChatNotifications; Send(a,new ClanRequest{Type=ClanRequestType.SendClanChat,ClanId=group,Message="hello"});
            Check(ClanApi.ChatNotifications==notifications,"Group chat not published as Full clan log event");
            string path=Path.Combine(dir,"simple-groups.yml");Check(File.ReadAllText(path).Contains("format_version: 1") && File.ReadAllText(path).Contains("join_order: 3"),"Group join order stored separately");
            ClanIdentity.Online.Remove(a); ClanRegistry.NotifyPlayerDisconnected(a);Check(Snapshot(a).IsLeader,"Disconnect retains leadership");
            ClanIdentity.Online.Add(a);Restart(ClanPlugin.Mode.Simple);Check(Snapshot(a).IsLeader && Snapshot(a).ClanId==group && Snapshot(a).Roster.Count==3,"Restart restores same group");
            ClanPlugin.ConfiguredMode.Value=ClanPlugin.Mode.Full;Check(Snapshot(a).IsSimple && Snapshot(a).ClanId==group,"Live config does not switch registry");
            ClanIdentity.Online.Remove(b);Leave(a);Check(Snapshot(c).IsLeader && !Snapshot(a).HasClan,"Leader leave chooses online member over earlier offline member");
            ClanRpc.CurrentSnapshot=Snapshot(a);Check(ClanApi.ChatClanId=="" && !ClanApi.CanShareChatWithPeer(group,ClanIdentity.Peers[c.Id].m_uid),"Old itemlink scope rejected immediately after leaving");
            ClanIdentity.Online.Remove(c);ClanRegistry.NotifyPlayerDisconnected(c);Leave(c);Check(Snapshot(b).IsLeader,"All offline succession uses join order");
            ClanIdentity.Online.Add(b);Invite(b,d);Accept(d);Invite(b,e);Accept(e);
            Send(b,new ClanRequest{Type=ClanRequestType.TransferLeadership,ClanId=group,TargetId=d.Id});Check(Snapshot(d).IsLeader && Snapshot(b).SelfRole==ClanRole.Member,"Explicit transfer");
            byte[] committed=File.ReadAllBytes(path);
            using(var locked=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read)) { Leave(d); }
            Check(Snapshot(d).IsLeader && Snapshot(d).Roster.Count==3 && File.ReadAllBytes(path).SequenceEqual(committed),"Save failure rolls back member removal and leader election");
            ClanIdentity.Online.Remove(b);ClanIdentity.Online.Remove(e);Leave(d);Check(Snapshot(b).IsLeader,"Persisted join order survives transfer and restart");
            ClanIdentity.Online.Add(b);ClanIdentity.Online.Add(e);
            Send(b,new ClanRequest{Type=ClanRequestType.KickPlayer,ClanId=group,TargetId=e.Id});Check(!Snapshot(e).HasClan,"Leader can remove member");
            Invite(b,f);Leave(b);Check(!Snapshot(b).HasClan && Snapshot(f).Invite==null,"Last member removes group and invites");
            Restart(ClanPlugin.Mode.Simple);Check(!Snapshot(b).HasClan,"Deleted group stays deleted");
            Check(File.ReadAllBytes(fullPath).SequenceEqual(fullBytes),"Simple never rewrites Full store");
            Check(ClanApi.WardNotifications==simpleNotifications,"Simple mutations do not emit Clan ward invalidations");
            Restart(ClanPlugin.Mode.Full);Check(Snapshot(a).ClanId==full.ClanId && Snapshot(b).SelfRole==ClanRole.Guest,"Full restores original membership");
            ClanRpc.AllowMutation=false;Send(c,new ClanRequest{Type=ClanRequestType.CreateClan,ClanName="Blocked",RequestId=2});Check(!Snapshot(c).HasClan,"Mutation limiter still enforced");ClanRpc.AllowMutation=true;
            ClanRpc.AllowIdentity=false;Send(c,new ClanRequest{Type=ClanRequestType.CreateClan,ClanName="Blocked",RequestId=3});Check(!Snapshot(c).HasClan,"Pinned identity still enforced");ClanRpc.AllowIdentity=true;
            Restart(ClanPlugin.Mode.Simple);ClanIdentity.Online.Add(c);Invite(a,b);Accept(b);Invite(a,c);Accept(c);
            byte[] valid=File.ReadAllBytes(path);string yaml=File.ReadAllText(path);
            foreach(string invalid in new[]{yaml.Replace("join_order: 2","join_order: 1"),yaml.Replace("role: member","role: officer"),yaml.Replace("join_order: 2","join_order: 0")}) {
                bool threw=false;try { Invoke("ParseSave",System.Text.Encoding.UTF8.GetBytes(invalid)); } catch(System.Reflection.TargetInvocationException ex) when(ex.InnerException is InvalidDataException) { threw=true; }
                Check(threw,"Reject invalid group save");
            }
            File.Copy(path,path+".bak",true);File.WriteAllText(path,"invalid save");Restart(ClanPlugin.Mode.Simple);
            Check(Snapshot(a).Roster.Count==3 && File.ReadAllBytes(path).SequenceEqual(valid),"Validated backup recovery");
            var snapshot=Snapshot(a);var packet=new ZPackage();snapshot.Write(packet);packet.SetPos(0);var decoded=ClanClientSnapshot.Read(packet);
            Check(decoded.IsSimple && decoded.ClanId==snapshot.ClanId && decoded.Roster.Count==3 && packet.GetPos()==packet.Size(),"Mode and group snapshot wire roundtrip");
            var req=new ClanRequest{Type=ClanRequestType.InviteToGroup,TargetId=f.Id};packet=new();req.Write(packet);packet.SetPos(0);var read=ClanRequest.Read(packet);
            Check(read.Type==req.Type && read.TargetId==f.Id && read.ClanId=="","Ungrouped invitation wire roundtrip");
            ClanIdentity.Online.Remove(f);Check(!ClanRegistry.BuildDirectoryFor(a,2).Players.Any(p=>p.PlayerId==f.Id),"Offline invitation directory excluded");
            Invite(a,f);Check(Snapshot(f).Invite==null,"Offline target invitation rejected");
            var sameAccount=new ClanPlayerRef(a.PlatformId,999,"Leader");Check(!Snapshot(sameAccount).HasClan,"Different character on same account not a member");
            ZNet.instance=new ZNet();ClanPlugin.ConfiguredMode.Value=(ClanPlugin.Mode)42;
            for(int i=0;i<2;i++) { bool rejected=false;try { ClanRegistry.BeginSession(); } catch(InvalidDataException) { rejected=true; } Check(rejected,"Invalid mode cannot poison session latch"); }
            ClanPlugin.ConfiguredMode.Value=ClanPlugin.Mode.Simple;ClanRegistry.BeginSession();
            Check(Snapshot(a).IsSimple && Snapshot(a).Roster.Count==3,"Valid mode can initialize after rejection");
            return count;
        }
    }
}
'@
$yaml = Join-Path $root 'bin/Debug/YamlDotNet.dll'
if (!(Test-Path -LiteralPath $yaml)) { throw 'Build Debug before this test.' }
Add-Type -LiteralPath $yaml
$refs = @(Get-ChildItem -LiteralPath "$PSHOME/ref" -Filter '*.dll' | ForEach-Object FullName) + $yaml
Add-Type -TypeDefinition $source -ReferencedAssemblies $refs -IgnoreWarnings -WarningAction SilentlyContinue
$testDir = Join-Path ([IO.Path]::GetTempPath()) ('ClanSimpleGroup-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($testDir) | Out-Null
try { "Simple group smoke: $([Clan.SimpleGroupTests]::Run($testDir)) checks passed." }
finally {
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    $resolved = [IO.Path]::GetFullPath($testDir)
    if (!$resolved.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $resolved) -notlike 'ClanSimpleGroup-*') { throw 'Unsafe test cleanup path' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
