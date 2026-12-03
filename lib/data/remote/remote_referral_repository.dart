import 'package:pushit/data/remote/billing_json.dart';
import 'package:pushit/data/remote/http/api_client.dart';
import 'package:pushit/data/remote/http/json.dart';
import 'package:pushit/domain/domain.dart';

/// The creator's referral code and what it earned (docs/API.md §4.3).
final class RemoteReferralRepository implements ReferralRepository {
  const new(this._api);

  final ApiClient _api;

  @override
  Future<Referral> referral() async =>
      decodeObject<Referral>(await _api.get('referral'), referralFromJson);
}
