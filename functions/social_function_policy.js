"use strict";

const entries = {
  renderPublicPlacePage: ["public-read", "Read-only published business landing page; no social actions or private fields."],
  renderPlacesSitemap: ["public-read", "Read-only public place URLs for search indexing; no account or social content."],
  renderPublicGroupPage: ["public-read", "Read-only link preview for public group invite pages; private groups keep generic art; no social actions."],
  confirmAdultAge: ["essential", "Required to complete age verification."],
  deleteMyAccount: ["essential", "Account deletion must remain available."],
  revokeShareExtensionSessions: ["essential", "Logout/security token revocation."],
  syncRevenueCatEntitlement: ["essential", "Preserves purchases; does not expose social content."],
  revenueCatWebhook: ["service", "Secret-authenticated purchase webhook."],
  audioRoomWebhook: ["service", "LiveKit-signed webhook; only updates audio room presence."],
  onAudioRoomOpened: ["trigger", "Automatic system message/push; recipients are age-filtered."],
  reconcilePresenceCountersNow: ["admin", "Explicit portal/platform admin maintenance."],
  approveEventPendingChanges: ["admin", "Portal event moderation."],
  setGroupAudioRoom: ["admin", "App admin turns a group's audio room on/off."],
  rejectEventPendingChanges: ["admin", "Portal event moderation."],
  purgeExpiredShareExtensionData: ["maintenance", "Scheduled security cleanup."],
  onPresenceConnectionWritten: ["maintenance", "Automatic presence aggregation/cleanup."],
  reconcilePresenceCounters: ["maintenance", "Scheduled presence reconciliation."],
  flushPresenceDisplayCounters: ["maintenance", "Scheduled display counter publish to RTDB."],
  onGroupMessageCreated: ["trigger", "Automatic unread/push; recipients are age-filtered."],
  onPrivateMessageCreated: ["trigger", "Automatic unread/push; recipients are age-filtered."],
  onGroupJoinRequestCreated: ["trigger", "Automatic push; recipients are age-filtered."],
  onGroupJoinRequestUpdated: [
    "trigger",
    "Push when pending status is re-requested after reject/approve (client update path).",
  ],
  onEventUpdated: ["trigger", "Automatic moderation/push; recipients are age-filtered."],
  onPublicUserInterestsWritten: ["trigger", "Interest-match push; recipients are age-filtered (pushPolicyBlockCode)."],
  onPlaceModerated: ["trigger", "Owner push after place moderation; recipient is age-filtered."],
  onPlacePendingNotifyAdmins: ["trigger", "Admin-only push when a place enters review; no private data."],
  onPlaceDescriptionApproved: ["trigger", "Translates a published place description once per text hash; no push, no user data."],
  moderateChatImage: ["trigger", "Automatic image moderation; no client callable and no content in logs."],
  moderateMessageText: ["trigger", "Automatic DM text moderation after a verified sender create."],
  moderateGroupMessageText: ["trigger", "Automatic group text moderation after a verified sender create."],
  // b44 (segurança)
  markPhoneVerified: ["essential", "Verified badge: reads the phone from Firebase Auth server-side; no social content."],
  unlinkVerifiedPhone: ["essential", "User removes their own phone/badge; must stay available."],
  revokeVerification: ["admin", "Admin-only (admins.permissions.verification or super admin)."],
  adjustModeration: ["admin", "Admin-only forgive/unmute/confirm ban (admins.permissions.moderation)."],
  onUserVerificationGuard: ["trigger", "Revokes the badge on ban; no content."],
  onGroupMembersWelcomeBot: ["trigger", "Group bot welcome visible only to the new member; no push."],
  onReportCreated: ["trigger", "Automatic report enrichment and ops notice; no message text in the push."],
};

for (const name of [
  "forwardMessage", "sendDmMessage", "issueShareExtensionSession",
  "listShareDestinations", "sendShareMessage", "claimInvitePremiumReward",
  "applyInviteCode", "searchUsers", "fetchLinkPreview", "askRemi",
  "joinOpenGroup", "joinGroupByInviteCode", "banGroupMember",
  "unbanGroupMember", "promoteGroupAdmin", "demoteGroupAdmin",
  "removeGroupMember", "transferGroupOwnership", "leaveGroup",
  "deleteGroup", "updateGroupSettings", "createGroup",
  "approveGroupJoinRequest", "rejectGroupJoinRequest", "markGroupAsRead",
  "joinEvent", "leaveEvent", "createEventComment",
  "exportEventParticipants", "toggleEventLike", "toggleEventCommentLike",
  "deleteEventComment", "createEvent", "abortIncompleteEvent",
  "updateEvent", "registerEventView", "cancelEvent", "archiveEvent",
  "restoreEvent", "duplicateEvent", "deleteEventPermanently",
  "submitPlaceReview", "replyPlaceReview", "claimPlaceForAccount",
  "listPlaceReviews", "submitPlace", "updateMyPlace", "getMyPlace",
  "listMyPlaces", "listPendingPlaces", "moderatePlace", "translatePlaceDescription",
  "audioRoomAction", "updateGroupModBot",
]) {
  entries[name] = ["adult", "User-initiated social operation; verified adult required."];
}

module.exports = { entries };
