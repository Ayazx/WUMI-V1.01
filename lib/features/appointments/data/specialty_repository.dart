import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/auth/supabase_provider.dart';

part 'specialty_repository.g.dart';

/// One row of the PMDC-sourced specialty catalogue (D7-10 / D7-40).
///
/// The list is READ OUT OF *PMDC (Postgraduate Education) Regulations, 2023*,
/// Appendix III and lives in `public.specialties` — see the `…0118` migration
/// header. The client NEVER hard-codes a specialty: doing so would create a
/// second, drifting, unsourced catalogue, which is exactly what the project's
/// data gate forbids.
class Specialty {
  const Specialty({
    required this.code,
    required this.display,
    required this.aliases,
    required this.isBookable,
  });

  /// The project CodeSystem code (derived server-side from the printed name).
  final String code;

  /// The regulated name — always what is shown as the row's title.
  final String display;

  /// Patient-facing search synonyms. These are AUTHORED BY THIS PROJECT, not by
  /// PMDC (Appendix III is a postgraduate *training* list; patients type "child
  /// specialist", not "Pediatrics"). They are a search convenience only and
  /// carry no clinical or regulatory authority.
  final List<String> aliases;

  /// Whether patients may discover and book this specialty. FALSE for the
  /// basic-science subjects — nobody books an "Anatomy" appointment, but a
  /// practitioner record may legitimately carry one, which is why the
  /// onboarding picker shows the whole list and only *discovery* is filtered.
  final bool isBookable;

  factory Specialty.fromJson(Map<String, dynamic> json) => Specialty(
        code: json['code'] as String,
        display: json['display'] as String,
        aliases: (json['aliases'] as List<dynamic>? ?? const [])
            .map((a) => a.toString())
            .toList(growable: false),
        isBookable: json['is_bookable'] as bool? ?? false,
      );

  /// True when [query] matches the display name or any alias. Case- and
  /// whitespace-normalised on both sides, because a patient typing "ENT" and a
  /// doctor typing " ent " are asking the same question.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (display.toLowerCase().contains(q)) return true;
    return aliases.any((a) => a.toLowerCase().contains(q));
  }

  /// The alias worth showing as an "also called …" sub-line: the one the query
  /// matched, else the shortest seeded alias, else null.
  String? aliasHintFor(String query) {
    if (aliases.isEmpty) return null;
    final q = query.trim().toLowerCase();
    final pool = q.isEmpty
        ? aliases
        : aliases.where((a) => a.toLowerCase().contains(q)).toList();
    final candidates = pool.isEmpty ? aliases : pool;
    return candidates.reduce((a, b) => a.length <= b.length ? a : b);
  }
}

/// The specialty catalogue + the two RPCs that write and search it.
///
/// Every method here is a thin wrapper over a SECURITY DEFINER RPC — the DB
/// re-enforces authority regardless of what the UI does.
class SpecialtyRepository {
  const SpecialtyRepository(this._supabase);

  final SupabaseClient _supabase;

  /// The catalogue for a picker. Reachable WITHOUT a session (the RPC is granted
  /// to `anon`) because doctor registration captures specialty before any
  /// session exists — see the `…0118` section (10) header for why that is safe.
  ///
  /// [bookableOnly] stays false for onboarding: a doctor may hold a
  /// basic-science subject; bookability governs discovery, not eligibility.
  Future<List<Specialty>> listSpecialties({bool bookableOnly = false}) async {
    final res = await _supabase.rpc(
      'api_list_specialties',
      params: {'p_bookable_only': bookableOnly},
    );
    return (res as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>()
        .map(Specialty.fromJson)
        .toList(growable: false);
  }

  /// Records a practitioner's specialties (D7-10). Addressing, matching the RPC:
  ///   • [forUserId] set  → the admin approve-with-role path (the DB requires
  ///     `staff.manage` AND `can_admin_user(target)`, and creates the target's
  ///     practitioner row if it does not exist yet).
  ///   • [practitionerId] set → an existing practitioner row.
  ///   • neither → the caller's own record.
  /// An empty [codes] list is REFUSED server-side (`specialties_required`):
  /// specialty is a mandatory doctor attribute, so "none" is not an answer.
  Future<void> setPractitionerSpecialties({
    required List<String> codes,
    String? primaryCode,
    String? practitionerId,
    String? forUserId,
  }) async {
    await _supabase.rpc('api_set_practitioner_specialties', params: {
      'p_practitioner_id': practitionerId,
      'p_codes': codes,
      'p_primary': primaryCode,
      'p_for_user_id': forUserId,
    });
  }

  /// The three discovery paths (D7-09): `specialty` · `provider` · `facility`.
  ///
  /// ⚠ NOTHING IN THE APP CALLS THIS YET. The booking flow's discovery screen is
  /// plan 07-12; this is the data seam it will consume, shipped alongside the
  /// RPC so the two are written against each other rather than months apart. It
  /// is stated here explicitly because a repository method with no call site
  /// reads exactly like a finished feature and is not one (M-045) — APPT-01 is
  /// NOT complete on the strength of this file.
  Future<List<Map<String, dynamic>>> searchProviders({
    required String query,
    required String mode,
    String? organizationId,
    String? specialtyCode,
  }) async {
    final res = await _supabase.rpc('api_search_providers', params: {
      'p_query': query,
      'p_mode': mode,
      'p_organization_id': organizationId,
      'p_specialty_code': specialtyCode,
    });
    return (res as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
  }
}

@Riverpod(keepAlive: true)
SpecialtyRepository specialtyRepository(Ref ref) =>
    SpecialtyRepository(ref.watch(supabaseClientProvider));

/// The full catalogue, fetched once and cached.
///
/// keepAlive because it is immutable reference data seeded by a migration — a
/// per-screen refetch of 57 unchanging government-published rows would be waste
/// on the Pakistani networks this app targets.
@Riverpod(keepAlive: true)
Future<List<Specialty>> specialtyCatalog(Ref ref) =>
    ref.watch(specialtyRepositoryProvider).listSpecialties();
