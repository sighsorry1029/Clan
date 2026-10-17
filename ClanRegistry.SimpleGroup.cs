using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace Clan;

internal static partial class ClanRegistry
{
    private static ZNet? _modeSession;
    private static ClanPlugin.Mode _serverMode;

    internal static ClanPlugin.Mode ServerMode
    {
        get
        {
            BeginSession();
            return _serverMode;
        }
    }

    // Only the authority latches configuration. Clients learn the active mode from snapshots,
    // after ServerSync/connection setup, rather than from their own saved configuration.
    internal static void BeginSession()
    {
        ZNet? session = ZNet.instance;
        if (session == null || !session.IsServer() || ReferenceEquals(session, _modeSession)) return;
        ClanPlugin.Mode mode = ClanDataRules.RequireEnum(ClanPlugin.ConfiguredMode.Value, "mode");
        bool modeChanged = mode != _serverMode;
        _modeSession = session;
        _serverMode = mode;
        _loadedSaveFile = null;
        SwapState(new RegistryData());
        LastPositionUpdateByPlayer.Clear();
        ResetOnlinePresence();
        if (modeChanged) ClanApi.NotifyRegistryChanged();
    }

    internal static string ResolveSocialGroup(ClanPlayerRef player)
    {
        if (!player.IsValid || ZNet.instance?.IsServer() != true) return "";
        EnsureLoaded();
        return FindActiveClan(player)?.ClanId ?? "";
    }

    private static string HandleSimpleRequest(ClanPlayerRef actor, ClanRequest request)
    {
        return request.Type switch
        {
            ClanRequestType.InviteToGroup or ClanRequestType.Invite =>
                InviteToSimpleGroup(actor, request.ClanId, request.TargetId),
            ClanRequestType.AcceptInvite => AcceptSimpleInvite(actor, request.InviteId),
            ClanRequestType.DeclineInvite => DeclineSimpleInvite(actor, request.InviteId),
            ClanRequestType.LeaveClan => RemoveSimpleMember(actor, request.ClanId, actor.Id, false),
            ClanRequestType.KickPlayer => RemoveSimpleMember(actor, request.ClanId, request.TargetId, true),
            ClanRequestType.TransferLeadership => TransferLeadership(actor, request.ClanId, request.TargetId),
            _ => ClanLocalization.EncodeStatus("group_status_action_unavailable")
        };
    }

    private static string InviteToSimpleGroup(ClanPlayerRef actor, string expectedGroupId, string targetId)
    {
        ClanState? group = FindActiveClan(actor);
        if (!StringComparer.Ordinal.Equals(group?.ClanId ?? "", expectedGroupId))
            return ClanLocalization.EncodeStatus("group_status_changed");

        ClanPlayerRef target = ClanIdentity.GetOnlinePlayerRefs()
            .FirstOrDefault(player => StringComparer.Ordinal.Equals(player.Id, targetId));
        if (!target.IsValid || target == actor || FindActiveClan(target) != null)
            return ClanLocalization.EncodeStatus("group_status_invite_target_unavailable");
        // A pending invitation is never silently replaced by a different inviter/group.
        if (PendingInvitesByTarget.ContainsKey(target.Id))
            return ClanLocalization.EncodeStatus("group_status_invite_pending");
        if (PendingInvitesByTarget.Count >= ClanDataRules.MaxInvites)
            return ClanLocalization.EncodeStatus("clan_status_server_invite_limit");
        if (group != null && group.Members.Count >= ClanDataRules.MaxMembersPerClan)
            return ClanLocalization.EncodeStatus("group_status_full");

        if (group == null)
        {
            if (ClansById.Count >= ClanDataRules.MaxClans)
                return ClanLocalization.EncodeStatus("group_status_limit");
            string id = Guid.NewGuid().ToString("N");
            group = new ClanState(id) { Name = id, CreationOrder = GetNextClanCreationOrder() };
            group.Members.Add(actor.Id, new ClanMember { Player = actor, Role = ClanRole.Leader, JoinOrder = 1 });
            ClansById.Add(id, group);
            ClansByName.Add(group.Name, group);
            PrimaryClanByPlayerId.Add(actor.Id, group);
            PendingInvitesByTarget.Remove(actor.Id);
        }

        PendingInvitesByTarget.Add(target.Id, new ClanInvite
        {
            ClanId = group.ClanId, FromName = actor.Name, Target = target
        });
        Save();
        SendSnapshotUpdate(target, ClanLocalization.EncodeStatus("group_status_invited", actor.Name));
        return ClanLocalization.EncodeStatus("clan_status_invite_sent", target.Name);
    }

    private static string AcceptSimpleInvite(ClanPlayerRef actor, string inviteId)
    {
        if (!PendingInvitesByTarget.TryGetValue(actor.Id, out ClanInvite invite) ||
            !StringComparer.Ordinal.Equals(invite.InviteId, inviteId))
            return ClanLocalization.EncodeStatus("clan_status_invite_missing");
        if (FindActiveClan(actor) != null)
            return ClanLocalization.EncodeStatus("group_status_leave_first");
        if (!ClansById.TryGetValue(invite.ClanId, out ClanState group))
            return ClanLocalization.EncodeStatus("clan_status_invite_missing");
        if (group.Members.Count >= ClanDataRules.MaxMembersPerClan)
            return ClanLocalization.EncodeStatus("group_status_full");

        long joinOrder = checked(group.Members.Values.Max(member => member.JoinOrder) + 1);
        group.Members.Add(actor.Id, new ClanMember { Player = actor, Role = ClanRole.Member, JoinOrder = joinOrder });
        PrimaryClanByPlayerId.Add(actor.Id, group);
        PendingInvitesByTarget.Remove(actor.Id);
        Save();
        BroadcastSnapshots(group, ClanLocalization.EncodeStatus("group_status_joined_notice", actor.Name), actor.Id);
        return ClanLocalization.EncodeStatus("group_status_joined");
    }

    private static string DeclineSimpleInvite(ClanPlayerRef actor, string inviteId)
    {
        if (!PendingInvitesByTarget.TryGetValue(actor.Id, out ClanInvite invite) ||
            !StringComparer.Ordinal.Equals(invite.InviteId, inviteId))
            return ClanLocalization.EncodeStatus("clan_status_invite_missing");
        PendingInvitesByTarget.Remove(actor.Id);
        Save();
        return ClanLocalization.EncodeStatus("group_status_declined");
    }

    private static string RemoveSimpleMember(ClanPlayerRef actor, string groupId, string targetId, bool kick)
    {
        ClanState? group = FindEffectiveClan(actor, groupId);
        if (group == null || !group.Members.TryGetValue(targetId, out ClanMember target))
            return ClanLocalization.EncodeStatus("group_status_changed");
        if (kick && (!group.IsLeader(actor) || target.Role == ClanRole.Leader || target.Player == actor))
            return ClanLocalization.EncodeStatus("group_status_only_leader");

        // Compute succession before mutating so a failed presence lookup leaves no partial removal.
        ClanMember? successor = null;
        if (target.Role == ClanRole.Leader && group.Members.Count > 1)
        {
            HashSet<string> online = new(ClanIdentity.GetOnlinePlayerRefs().Select(player => player.Id), StringComparer.Ordinal);
            successor = group.Members.Values.Where(member => member != target)
                .OrderByDescending(member => online.Contains(member.Player.Id))
                .ThenBy(member => member.JoinOrder).First();
        }
        group.Members.Remove(targetId);
        PrimaryClanByPlayerId.Remove(targetId);
        LastPositionUpdateByPlayer.Remove(targetId);
        InvalidateHudCachesForDisconnectedPlayer(targetId);
        if (successor != null) successor.Role = ClanRole.Leader;

        ClanPlayerRef[] inviteTargets = Array.Empty<ClanPlayerRef>();
        if (group.Members.Count == 0)
        {
            inviteTargets = PendingInvitesByTarget.Values.Where(invite => invite.ClanId == groupId)
                .Select(invite => invite.Target).ToArray();
            RemoveClan(group);
        }
        Save();
        foreach (ClanPlayerRef invited in inviteTargets) SendSnapshotUpdate(invited, "");
        if (kick) SendSnapshotUpdate(target.Player, ClanLocalization.EncodeStatus("group_status_removed"));
        if (group.Members.Count > 0)
            BroadcastSnapshots(group, ClanLocalization.EncodeStatus("group_status_left_notice", target.Player.Name), actor.Id);
        return kick ? ClanLocalization.EncodeStatus("clan_status_removed", target.Player.Name)
            : ClanLocalization.EncodeStatus("group_status_left");
    }

    private static ClanDirectorySnapshot BuildSimpleDirectory(ClanPlayerRef viewer, long requestId, string status)
    {
        ClanDirectorySnapshot result = new() { RequestId = requestId, ResultCode = ClanOperationResultCode.Success, Status = status };
        foreach (ClanPlayerRef player in ClanIdentity.GetOnlinePlayerRefs()
                     .OrderByDescending(player => player == viewer)
                     .ThenBy(player => player.Name, StringComparer.OrdinalIgnoreCase)
                     .Take(ClanDataRules.MaxDirectoryPlayers))
        {
            result.Players.Add(new ClanDirectoryPlayerSummary
            {
                PlayerId = player.Id, PlayerName = player.Name, IsSelf = player == viewer, IsOnline = true,
                CanInvite = player != viewer && FindActiveClan(player) == null && !PendingInvitesByTarget.ContainsKey(player.Id)
            });
        }
        return result;
    }

    private static void ValidateSimpleGroups(RegistryData data)
    {
        if (data.GuestClanByPlayerId.Count != 0) throw new InvalidDataException("Groups cannot contain Guests.");
        foreach (ClanState group in data.ClansById.Values)
        {
            if (group.Name != group.ClanId || group.Description.Length != 0 || group.EmblemKey.Length != 0 || group.Applications.Count != 0)
                throw new InvalidDataException("Groups cannot contain clan profiles or applications.");
            HashSet<long> order = new();
            foreach (ClanMember member in group.Members.Values)
                if (member.Role is not ClanRole.Leader and not ClanRole.Member || member.JoinOrder <= 0 || !order.Add(member.JoinOrder))
                    throw new InvalidDataException("Invalid group role or join order.");
        }
        foreach (ClanInvite invite in data.PendingInvitesByTarget.Values)
            if (data.PrimaryClanByPlayerId.ContainsKey(invite.Target.Id))
                throw new InvalidDataException("An invitation target already belongs to a group.");
    }
}
