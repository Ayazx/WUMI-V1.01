import '../../features/patient/domain/cnic_value_object.dart';

/// The result of a [CnicVerificationService.verify] call (AUTH-09).
///
/// [unverified] is the ONLY value any implementation may return until NADRA "Nishan Pakistan"
/// e-KYC API credentials are obtained (PROJECT.md "Active — but blocked on external access").
/// ENGINEERING.md §2.1 ("no placeholders ... no fake data ... STOP and tell the user what's needed")
/// forbids any code path from fabricating a [verified] result without a real provider
/// integration — [UnverifiedCnicVerificationService] is therefore the only implementation that
/// exists today, and it always returns [unverified].
enum CnicVerificationResult {
  /// No e-KYC provider is configured (no credentials yet) — the honest default. This is NOT a
  /// failure of the CNIC itself; it means verification was never attempted.
  unverified,

  /// A real provider (NADRA) was called and confirmed the CNIC. Only ever returned by a FUTURE
  /// implementation wired to real NADRA credentials — never by [UnverifiedCnicVerificationService].
  verified,

  /// A real provider (NADRA) was called and explicitly declined/rejected the CNIC. Distinct
  /// from [unverified] so a caller can tell "we never checked" apart from "we checked and it
  /// failed" once a real provider exists.
  failed,
}

/// The AUTH-09 NADRA e-KYC integration seam.
///
/// This interface exists so the eventual "Nishan Pakistan" integration has a stable seam to
/// implement against; until the founders obtain NADRA API credentials, every registered
/// implementation MUST be [UnverifiedCnicVerificationService] (never a stub that fakes
/// [CnicVerificationResult.verified] — ENGINEERING.md §2.1).
///
/// The seam NEVER blocks patient registration on its result — verification is an enhancement
/// (a "verified" badge / trust signal), not a signup gate, so [verify] never throws for a
/// well-formed [CnicValueObject].
abstract interface class CnicVerificationService {
  /// Attempts to verify [cnic] against a real e-KYC provider. Returns
  /// [CnicVerificationResult.unverified] when no provider is configured; never throws for a
  /// well-formed [cnic] (a malformed CNIC is rejected earlier, by [CnicValueObject]'s own
  /// constructor, before this is ever called).
  Future<CnicVerificationResult> verify(CnicValueObject cnic);
}

/// The default (and, until NADRA credentials exist, ONLY) [CnicVerificationService]
/// implementation. Always returns [CnicVerificationResult.unverified] — never a fake "verified"
/// pass (ENGINEERING.md §2.1). Swapping this for a real NADRA-backed implementation is a later,
/// purely additive change (a new class implementing this same interface); it requires the
/// founders to obtain "Nishan Pakistan" API credentials first (PROJECT.md).
class UnverifiedCnicVerificationService implements CnicVerificationService {
  const UnverifiedCnicVerificationService();

  @override
  Future<CnicVerificationResult> verify(CnicValueObject cnic) async {
    return CnicVerificationResult.unverified;
  }
}
