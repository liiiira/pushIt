import 'package:pushit/domain/entities/tiktok_settings.dart';
import 'package:pushit/domain/enums/tiktok_privacy.dart';

/// TikTok needs an explicit privacy choice; there is no default.
bool isTikTokReady(TikTokSettings settings) => settings.privacy != null;

/// TikTok asks what commercial content promotes: one kind at least.
bool hasCommercialKind(TikTokSettings settings) =>
    !settings.isCommercial || settings.yourBrand || settings.brandedContent;

/// Branded content, counted only while the commercial toggle is on.
bool isBrandedContent(TikTokSettings settings) =>
    settings.isCommercial && settings.brandedContent;

/// TikTok refuses branded content that only the creator can see: it needs
/// a privacy other than Only me, among those the account [offered].
bool canBeBrandedContent(
  TikTokSettings settings, {
  required List<TikTokPrivacy> offered,
}) =>
    settings.privacy != TikTokPrivacy.onlyMe &&
    offered.any((privacy) => privacy != TikTokPrivacy.onlyMe);
