// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'timeline_entry.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TimelineEntry {

/// The source discriminator (`entry_type`). CLOSED server vocabulary —
/// an unrecognized non-null value throws in [fromJson] (contract-drift
/// fails loudly, never a silently mis-typed row).
 TimelineEntryType get entryType;/// The source row's primary key (`resource_id`) — used as a stable list key
/// and, later, to open the per-type detail / curate into the Vault.
 String get resourceId;/// When the clinical event occurred (`occurred_at`). Nullable defensively:
/// a source row with a null timestamp sorts last (the RPC uses
/// `NULLS LAST`) rather than crashing the projection.
 DateTime? get occurredAt;/// The already-resolved, human title (`title`) — e.g. the diagnosis display,
/// the medication name, the observation code display. Never a raw code.
 String get title;/// The server-decrypted free-text narrative (`narrative`), plaintext. Null
/// when the source row carried no note. Shown only in the detail sheet.
 String? get narrative;/// The owning facility/organization (`facility_id`) — drives the visit-card
/// header and the facility filter. Null for a facility-less entry.
 String? get facilityId;/// The source row's FHIR resource status (`status`) — e.g. an encounter's
/// `finished`, a report's `final`, a prescription's `active`. This is the
/// RESOURCE lifecycle status, NOT a lab-result clinical status (normal /
/// abnormal / critical), so it renders as a NEUTRAL status chip here; the
/// D3-33 clinical-status hues are owned by the trends surface (Plan 03-05).
 String? get status;/// The server's clinical provisional flag, independent of display status.
 bool get isProvisional;/// True iff the patient authored this row (asserter='patient'). Every
/// timeline source table emits FALSE today (Plan 02 — the four source
/// tables are clinician-authored); the flag is the Phase-4 seam and the
/// discriminator the "Added by you · self-reported" badge renders on.
 bool get isSelfAuthored;/// True iff this row is a Vault-masked placeholder (`is_vaulted`). `…0055`
/// (Plan 03-10) emits `is_vaulted=true` for a locked row while no live grant
/// is held (the shared 7-table deny + masked-placeholder branch); absent →
/// FALSE (not vaulted). The UI renders a masked "Protected record" row (never
/// silently hidden — D3-07) whose tap opens the inline Vault step-up sheet and,
/// on unlock, resolves the row to its real content in place (founder 2026-07-09).
 bool get isVaulted;/// True iff the record is genuinely a MEMBER of the Vault (`is_vault_member`,
/// …0073) — orthogonal to [isVaulted] (masking). A vaulted row reads
/// member=TRUE whether it is currently masked (locked) OR resolved in place
/// (a live grant flips `is_vaulted`→false but membership is unchanged). The
/// detail sheet chooses "Remove from Vault"/reveal vs "Add to Vault"/hide on
/// THIS flag, never on the masking flag (DF-64 — founder 2026-07-10).
 bool get isVaultMember;
/// Create a copy of TimelineEntry
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TimelineEntryCopyWith<TimelineEntry> get copyWith => _$TimelineEntryCopyWithImpl<TimelineEntry>(this as TimelineEntry, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TimelineEntry&&(identical(other.entryType, entryType) || other.entryType == entryType)&&(identical(other.resourceId, resourceId) || other.resourceId == resourceId)&&(identical(other.occurredAt, occurredAt) || other.occurredAt == occurredAt)&&(identical(other.title, title) || other.title == title)&&(identical(other.narrative, narrative) || other.narrative == narrative)&&(identical(other.facilityId, facilityId) || other.facilityId == facilityId)&&(identical(other.status, status) || other.status == status)&&(identical(other.isProvisional, isProvisional) || other.isProvisional == isProvisional)&&(identical(other.isSelfAuthored, isSelfAuthored) || other.isSelfAuthored == isSelfAuthored)&&(identical(other.isVaulted, isVaulted) || other.isVaulted == isVaulted)&&(identical(other.isVaultMember, isVaultMember) || other.isVaultMember == isVaultMember));
}


@override
int get hashCode => Object.hash(runtimeType,entryType,resourceId,occurredAt,title,narrative,facilityId,status,isProvisional,isSelfAuthored,isVaulted,isVaultMember);

@override
String toString() {
  return 'TimelineEntry(entryType: $entryType, resourceId: $resourceId, occurredAt: $occurredAt, title: $title, narrative: $narrative, facilityId: $facilityId, status: $status, isProvisional: $isProvisional, isSelfAuthored: $isSelfAuthored, isVaulted: $isVaulted, isVaultMember: $isVaultMember)';
}


}

/// @nodoc
abstract mixin class $TimelineEntryCopyWith<$Res>  {
  factory $TimelineEntryCopyWith(TimelineEntry value, $Res Function(TimelineEntry) _then) = _$TimelineEntryCopyWithImpl;
@useResult
$Res call({
 TimelineEntryType entryType, String resourceId, DateTime? occurredAt, String title, String? narrative, String? facilityId, String? status, bool isProvisional, bool isSelfAuthored, bool isVaulted, bool isVaultMember
});




}
/// @nodoc
class _$TimelineEntryCopyWithImpl<$Res>
    implements $TimelineEntryCopyWith<$Res> {
  _$TimelineEntryCopyWithImpl(this._self, this._then);

  final TimelineEntry _self;
  final $Res Function(TimelineEntry) _then;

/// Create a copy of TimelineEntry
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? entryType = null,Object? resourceId = null,Object? occurredAt = freezed,Object? title = null,Object? narrative = freezed,Object? facilityId = freezed,Object? status = freezed,Object? isProvisional = null,Object? isSelfAuthored = null,Object? isVaulted = null,Object? isVaultMember = null,}) {
  return _then(_self.copyWith(
entryType: null == entryType ? _self.entryType : entryType // ignore: cast_nullable_to_non_nullable
as TimelineEntryType,resourceId: null == resourceId ? _self.resourceId : resourceId // ignore: cast_nullable_to_non_nullable
as String,occurredAt: freezed == occurredAt ? _self.occurredAt : occurredAt // ignore: cast_nullable_to_non_nullable
as DateTime?,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,narrative: freezed == narrative ? _self.narrative : narrative // ignore: cast_nullable_to_non_nullable
as String?,facilityId: freezed == facilityId ? _self.facilityId : facilityId // ignore: cast_nullable_to_non_nullable
as String?,status: freezed == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String?,isProvisional: null == isProvisional ? _self.isProvisional : isProvisional // ignore: cast_nullable_to_non_nullable
as bool,isSelfAuthored: null == isSelfAuthored ? _self.isSelfAuthored : isSelfAuthored // ignore: cast_nullable_to_non_nullable
as bool,isVaulted: null == isVaulted ? _self.isVaulted : isVaulted // ignore: cast_nullable_to_non_nullable
as bool,isVaultMember: null == isVaultMember ? _self.isVaultMember : isVaultMember // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [TimelineEntry].
extension TimelineEntryPatterns on TimelineEntry {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TimelineEntry value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TimelineEntry() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TimelineEntry value)  $default,){
final _that = this;
switch (_that) {
case _TimelineEntry():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TimelineEntry value)?  $default,){
final _that = this;
switch (_that) {
case _TimelineEntry() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( TimelineEntryType entryType,  String resourceId,  DateTime? occurredAt,  String title,  String? narrative,  String? facilityId,  String? status,  bool isProvisional,  bool isSelfAuthored,  bool isVaulted,  bool isVaultMember)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TimelineEntry() when $default != null:
return $default(_that.entryType,_that.resourceId,_that.occurredAt,_that.title,_that.narrative,_that.facilityId,_that.status,_that.isProvisional,_that.isSelfAuthored,_that.isVaulted,_that.isVaultMember);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( TimelineEntryType entryType,  String resourceId,  DateTime? occurredAt,  String title,  String? narrative,  String? facilityId,  String? status,  bool isProvisional,  bool isSelfAuthored,  bool isVaulted,  bool isVaultMember)  $default,) {final _that = this;
switch (_that) {
case _TimelineEntry():
return $default(_that.entryType,_that.resourceId,_that.occurredAt,_that.title,_that.narrative,_that.facilityId,_that.status,_that.isProvisional,_that.isSelfAuthored,_that.isVaulted,_that.isVaultMember);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( TimelineEntryType entryType,  String resourceId,  DateTime? occurredAt,  String title,  String? narrative,  String? facilityId,  String? status,  bool isProvisional,  bool isSelfAuthored,  bool isVaulted,  bool isVaultMember)?  $default,) {final _that = this;
switch (_that) {
case _TimelineEntry() when $default != null:
return $default(_that.entryType,_that.resourceId,_that.occurredAt,_that.title,_that.narrative,_that.facilityId,_that.status,_that.isProvisional,_that.isSelfAuthored,_that.isVaulted,_that.isVaultMember);case _:
  return null;

}
}

}

/// @nodoc


class _TimelineEntry extends TimelineEntry {
  const _TimelineEntry({required this.entryType, required this.resourceId, this.occurredAt, required this.title, this.narrative, this.facilityId, this.status, this.isProvisional = false, this.isSelfAuthored = false, this.isVaulted = false, this.isVaultMember = false}): super._();
  

/// The source discriminator (`entry_type`). CLOSED server vocabulary —
/// an unrecognized non-null value throws in [fromJson] (contract-drift
/// fails loudly, never a silently mis-typed row).
@override final  TimelineEntryType entryType;
/// The source row's primary key (`resource_id`) — used as a stable list key
/// and, later, to open the per-type detail / curate into the Vault.
@override final  String resourceId;
/// When the clinical event occurred (`occurred_at`). Nullable defensively:
/// a source row with a null timestamp sorts last (the RPC uses
/// `NULLS LAST`) rather than crashing the projection.
@override final  DateTime? occurredAt;
/// The already-resolved, human title (`title`) — e.g. the diagnosis display,
/// the medication name, the observation code display. Never a raw code.
@override final  String title;
/// The server-decrypted free-text narrative (`narrative`), plaintext. Null
/// when the source row carried no note. Shown only in the detail sheet.
@override final  String? narrative;
/// The owning facility/organization (`facility_id`) — drives the visit-card
/// header and the facility filter. Null for a facility-less entry.
@override final  String? facilityId;
/// The source row's FHIR resource status (`status`) — e.g. an encounter's
/// `finished`, a report's `final`, a prescription's `active`. This is the
/// RESOURCE lifecycle status, NOT a lab-result clinical status (normal /
/// abnormal / critical), so it renders as a NEUTRAL status chip here; the
/// D3-33 clinical-status hues are owned by the trends surface (Plan 03-05).
@override final  String? status;
/// The server's clinical provisional flag, independent of display status.
@override@JsonKey() final  bool isProvisional;
/// True iff the patient authored this row (asserter='patient'). Every
/// timeline source table emits FALSE today (Plan 02 — the four source
/// tables are clinician-authored); the flag is the Phase-4 seam and the
/// discriminator the "Added by you · self-reported" badge renders on.
@override@JsonKey() final  bool isSelfAuthored;
/// True iff this row is a Vault-masked placeholder (`is_vaulted`). `…0055`
/// (Plan 03-10) emits `is_vaulted=true` for a locked row while no live grant
/// is held (the shared 7-table deny + masked-placeholder branch); absent →
/// FALSE (not vaulted). The UI renders a masked "Protected record" row (never
/// silently hidden — D3-07) whose tap opens the inline Vault step-up sheet and,
/// on unlock, resolves the row to its real content in place (founder 2026-07-09).
@override@JsonKey() final  bool isVaulted;
/// True iff the record is genuinely a MEMBER of the Vault (`is_vault_member`,
/// …0073) — orthogonal to [isVaulted] (masking). A vaulted row reads
/// member=TRUE whether it is currently masked (locked) OR resolved in place
/// (a live grant flips `is_vaulted`→false but membership is unchanged). The
/// detail sheet chooses "Remove from Vault"/reveal vs "Add to Vault"/hide on
/// THIS flag, never on the masking flag (DF-64 — founder 2026-07-10).
@override@JsonKey() final  bool isVaultMember;

/// Create a copy of TimelineEntry
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TimelineEntryCopyWith<_TimelineEntry> get copyWith => __$TimelineEntryCopyWithImpl<_TimelineEntry>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _TimelineEntry&&(identical(other.entryType, entryType) || other.entryType == entryType)&&(identical(other.resourceId, resourceId) || other.resourceId == resourceId)&&(identical(other.occurredAt, occurredAt) || other.occurredAt == occurredAt)&&(identical(other.title, title) || other.title == title)&&(identical(other.narrative, narrative) || other.narrative == narrative)&&(identical(other.facilityId, facilityId) || other.facilityId == facilityId)&&(identical(other.status, status) || other.status == status)&&(identical(other.isProvisional, isProvisional) || other.isProvisional == isProvisional)&&(identical(other.isSelfAuthored, isSelfAuthored) || other.isSelfAuthored == isSelfAuthored)&&(identical(other.isVaulted, isVaulted) || other.isVaulted == isVaulted)&&(identical(other.isVaultMember, isVaultMember) || other.isVaultMember == isVaultMember));
}


@override
int get hashCode => Object.hash(runtimeType,entryType,resourceId,occurredAt,title,narrative,facilityId,status,isProvisional,isSelfAuthored,isVaulted,isVaultMember);

@override
String toString() {
  return 'TimelineEntry(entryType: $entryType, resourceId: $resourceId, occurredAt: $occurredAt, title: $title, narrative: $narrative, facilityId: $facilityId, status: $status, isProvisional: $isProvisional, isSelfAuthored: $isSelfAuthored, isVaulted: $isVaulted, isVaultMember: $isVaultMember)';
}


}

/// @nodoc
abstract mixin class _$TimelineEntryCopyWith<$Res> implements $TimelineEntryCopyWith<$Res> {
  factory _$TimelineEntryCopyWith(_TimelineEntry value, $Res Function(_TimelineEntry) _then) = __$TimelineEntryCopyWithImpl;
@override @useResult
$Res call({
 TimelineEntryType entryType, String resourceId, DateTime? occurredAt, String title, String? narrative, String? facilityId, String? status, bool isProvisional, bool isSelfAuthored, bool isVaulted, bool isVaultMember
});




}
/// @nodoc
class __$TimelineEntryCopyWithImpl<$Res>
    implements _$TimelineEntryCopyWith<$Res> {
  __$TimelineEntryCopyWithImpl(this._self, this._then);

  final _TimelineEntry _self;
  final $Res Function(_TimelineEntry) _then;

/// Create a copy of TimelineEntry
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? entryType = null,Object? resourceId = null,Object? occurredAt = freezed,Object? title = null,Object? narrative = freezed,Object? facilityId = freezed,Object? status = freezed,Object? isProvisional = null,Object? isSelfAuthored = null,Object? isVaulted = null,Object? isVaultMember = null,}) {
  return _then(_TimelineEntry(
entryType: null == entryType ? _self.entryType : entryType // ignore: cast_nullable_to_non_nullable
as TimelineEntryType,resourceId: null == resourceId ? _self.resourceId : resourceId // ignore: cast_nullable_to_non_nullable
as String,occurredAt: freezed == occurredAt ? _self.occurredAt : occurredAt // ignore: cast_nullable_to_non_nullable
as DateTime?,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,narrative: freezed == narrative ? _self.narrative : narrative // ignore: cast_nullable_to_non_nullable
as String?,facilityId: freezed == facilityId ? _self.facilityId : facilityId // ignore: cast_nullable_to_non_nullable
as String?,status: freezed == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String?,isProvisional: null == isProvisional ? _self.isProvisional : isProvisional // ignore: cast_nullable_to_non_nullable
as bool,isSelfAuthored: null == isSelfAuthored ? _self.isSelfAuthored : isSelfAuthored // ignore: cast_nullable_to_non_nullable
as bool,isVaulted: null == isVaulted ? _self.isVaulted : isVaulted // ignore: cast_nullable_to_non_nullable
as bool,isVaultMember: null == isVaultMember ? _self.isVaultMember : isVaultMember // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
