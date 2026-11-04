// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'asserted_fact.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$FactProvenance {

 String? get recorderName; String? get recorderRole; String? get facilityName; DateTime? get visitDate;
/// Create a copy of FactProvenance
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$FactProvenanceCopyWith<FactProvenance> get copyWith => _$FactProvenanceCopyWithImpl<FactProvenance>(this as FactProvenance, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is FactProvenance&&(identical(other.recorderName, recorderName) || other.recorderName == recorderName)&&(identical(other.recorderRole, recorderRole) || other.recorderRole == recorderRole)&&(identical(other.facilityName, facilityName) || other.facilityName == facilityName)&&(identical(other.visitDate, visitDate) || other.visitDate == visitDate));
}


@override
int get hashCode => Object.hash(runtimeType,recorderName,recorderRole,facilityName,visitDate);

@override
String toString() {
  return 'FactProvenance(recorderName: $recorderName, recorderRole: $recorderRole, facilityName: $facilityName, visitDate: $visitDate)';
}


}

/// @nodoc
abstract mixin class $FactProvenanceCopyWith<$Res>  {
  factory $FactProvenanceCopyWith(FactProvenance value, $Res Function(FactProvenance) _then) = _$FactProvenanceCopyWithImpl;
@useResult
$Res call({
 String? recorderName, String? recorderRole, String? facilityName, DateTime? visitDate
});




}
/// @nodoc
class _$FactProvenanceCopyWithImpl<$Res>
    implements $FactProvenanceCopyWith<$Res> {
  _$FactProvenanceCopyWithImpl(this._self, this._then);

  final FactProvenance _self;
  final $Res Function(FactProvenance) _then;

/// Create a copy of FactProvenance
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? recorderName = freezed,Object? recorderRole = freezed,Object? facilityName = freezed,Object? visitDate = freezed,}) {
  return _then(_self.copyWith(
recorderName: freezed == recorderName ? _self.recorderName : recorderName // ignore: cast_nullable_to_non_nullable
as String?,recorderRole: freezed == recorderRole ? _self.recorderRole : recorderRole // ignore: cast_nullable_to_non_nullable
as String?,facilityName: freezed == facilityName ? _self.facilityName : facilityName // ignore: cast_nullable_to_non_nullable
as String?,visitDate: freezed == visitDate ? _self.visitDate : visitDate // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

}


/// Adds pattern-matching-related methods to [FactProvenance].
extension FactProvenancePatterns on FactProvenance {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _FactProvenance value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _FactProvenance() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _FactProvenance value)  $default,){
final _that = this;
switch (_that) {
case _FactProvenance():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _FactProvenance value)?  $default,){
final _that = this;
switch (_that) {
case _FactProvenance() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String? recorderName,  String? recorderRole,  String? facilityName,  DateTime? visitDate)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _FactProvenance() when $default != null:
return $default(_that.recorderName,_that.recorderRole,_that.facilityName,_that.visitDate);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String? recorderName,  String? recorderRole,  String? facilityName,  DateTime? visitDate)  $default,) {final _that = this;
switch (_that) {
case _FactProvenance():
return $default(_that.recorderName,_that.recorderRole,_that.facilityName,_that.visitDate);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String? recorderName,  String? recorderRole,  String? facilityName,  DateTime? visitDate)?  $default,) {final _that = this;
switch (_that) {
case _FactProvenance() when $default != null:
return $default(_that.recorderName,_that.recorderRole,_that.facilityName,_that.visitDate);case _:
  return null;

}
}

}

/// @nodoc


class _FactProvenance implements FactProvenance {
  const _FactProvenance({this.recorderName, this.recorderRole, this.facilityName, this.visitDate});
  

@override final  String? recorderName;
@override final  String? recorderRole;
@override final  String? facilityName;
@override final  DateTime? visitDate;

/// Create a copy of FactProvenance
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$FactProvenanceCopyWith<_FactProvenance> get copyWith => __$FactProvenanceCopyWithImpl<_FactProvenance>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _FactProvenance&&(identical(other.recorderName, recorderName) || other.recorderName == recorderName)&&(identical(other.recorderRole, recorderRole) || other.recorderRole == recorderRole)&&(identical(other.facilityName, facilityName) || other.facilityName == facilityName)&&(identical(other.visitDate, visitDate) || other.visitDate == visitDate));
}


@override
int get hashCode => Object.hash(runtimeType,recorderName,recorderRole,facilityName,visitDate);

@override
String toString() {
  return 'FactProvenance(recorderName: $recorderName, recorderRole: $recorderRole, facilityName: $facilityName, visitDate: $visitDate)';
}


}

/// @nodoc
abstract mixin class _$FactProvenanceCopyWith<$Res> implements $FactProvenanceCopyWith<$Res> {
  factory _$FactProvenanceCopyWith(_FactProvenance value, $Res Function(_FactProvenance) _then) = __$FactProvenanceCopyWithImpl;
@override @useResult
$Res call({
 String? recorderName, String? recorderRole, String? facilityName, DateTime? visitDate
});




}
/// @nodoc
class __$FactProvenanceCopyWithImpl<$Res>
    implements _$FactProvenanceCopyWith<$Res> {
  __$FactProvenanceCopyWithImpl(this._self, this._then);

  final _FactProvenance _self;
  final $Res Function(_FactProvenance) _then;

/// Create a copy of FactProvenance
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? recorderName = freezed,Object? recorderRole = freezed,Object? facilityName = freezed,Object? visitDate = freezed,}) {
  return _then(_FactProvenance(
recorderName: freezed == recorderName ? _self.recorderName : recorderName // ignore: cast_nullable_to_non_nullable
as String?,recorderRole: freezed == recorderRole ? _self.recorderRole : recorderRole // ignore: cast_nullable_to_non_nullable
as String?,facilityName: freezed == facilityName ? _self.facilityName : facilityName // ignore: cast_nullable_to_non_nullable
as String?,visitDate: freezed == visitDate ? _self.visitDate : visitDate // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}


}

/// @nodoc
mixin _$AssertedFact {

/// Which …0049 table the fact lives in (`kind`).
 AssertedFactKind get kind;/// The source row's primary key (`id`) — the target of an edit/delete.
 String get id;/// The coded system|code|display of the fact (the FK-validated catalog pick).
/// [codeSystem]/[codeCode] may be null for a legacy row that predates coding.
 String? get codeSystem; String? get codeCode; String get codeDisplay;/// The fact's clinical status (`clinical_status`). Null when the source row
/// left it unset.
 ClinicalStatus? get clinicalStatus;/// The fact's verification status (`verification_status`). Patient-asserted
/// facts default `unconfirmed` (…0049); provider facts may be `confirmed`.
 VerificationStatus? get verificationStatus;/// The server-decrypted free-text note (`note`), plaintext. Null when the
/// source row carried no note.
 String? get note;/// When the fact was recorded (`recorded_date`).
 DateTime? get recordedDate;/// The visit the fact was recorded during (`source_encounter_id`), if any —
/// the link-to-source-visit the provider drill-down surfaces (D3-16).
 String? get sourceEncounterId;/// Who asserted the fact (`asserter`) — the PAT-05 discriminator.
 AsserterKind get asserter;/// The minimal provenance label — present ONLY on a provider-recorded fact
/// (…0051 emits `provenance: null` for patient rows).
 FactProvenance? get provenance;
/// Create a copy of AssertedFact
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AssertedFactCopyWith<AssertedFact> get copyWith => _$AssertedFactCopyWithImpl<AssertedFact>(this as AssertedFact, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AssertedFact&&(identical(other.kind, kind) || other.kind == kind)&&(identical(other.id, id) || other.id == id)&&(identical(other.codeSystem, codeSystem) || other.codeSystem == codeSystem)&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.codeDisplay, codeDisplay) || other.codeDisplay == codeDisplay)&&(identical(other.clinicalStatus, clinicalStatus) || other.clinicalStatus == clinicalStatus)&&(identical(other.verificationStatus, verificationStatus) || other.verificationStatus == verificationStatus)&&(identical(other.note, note) || other.note == note)&&(identical(other.recordedDate, recordedDate) || other.recordedDate == recordedDate)&&(identical(other.sourceEncounterId, sourceEncounterId) || other.sourceEncounterId == sourceEncounterId)&&(identical(other.asserter, asserter) || other.asserter == asserter)&&(identical(other.provenance, provenance) || other.provenance == provenance));
}


@override
int get hashCode => Object.hash(runtimeType,kind,id,codeSystem,codeCode,codeDisplay,clinicalStatus,verificationStatus,note,recordedDate,sourceEncounterId,asserter,provenance);

@override
String toString() {
  return 'AssertedFact(kind: $kind, id: $id, codeSystem: $codeSystem, codeCode: $codeCode, codeDisplay: $codeDisplay, clinicalStatus: $clinicalStatus, verificationStatus: $verificationStatus, note: $note, recordedDate: $recordedDate, sourceEncounterId: $sourceEncounterId, asserter: $asserter, provenance: $provenance)';
}


}

/// @nodoc
abstract mixin class $AssertedFactCopyWith<$Res>  {
  factory $AssertedFactCopyWith(AssertedFact value, $Res Function(AssertedFact) _then) = _$AssertedFactCopyWithImpl;
@useResult
$Res call({
 AssertedFactKind kind, String id, String? codeSystem, String? codeCode, String codeDisplay, ClinicalStatus? clinicalStatus, VerificationStatus? verificationStatus, String? note, DateTime? recordedDate, String? sourceEncounterId, AsserterKind asserter, FactProvenance? provenance
});


$FactProvenanceCopyWith<$Res>? get provenance;

}
/// @nodoc
class _$AssertedFactCopyWithImpl<$Res>
    implements $AssertedFactCopyWith<$Res> {
  _$AssertedFactCopyWithImpl(this._self, this._then);

  final AssertedFact _self;
  final $Res Function(AssertedFact) _then;

/// Create a copy of AssertedFact
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? kind = null,Object? id = null,Object? codeSystem = freezed,Object? codeCode = freezed,Object? codeDisplay = null,Object? clinicalStatus = freezed,Object? verificationStatus = freezed,Object? note = freezed,Object? recordedDate = freezed,Object? sourceEncounterId = freezed,Object? asserter = null,Object? provenance = freezed,}) {
  return _then(_self.copyWith(
kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as AssertedFactKind,id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,codeSystem: freezed == codeSystem ? _self.codeSystem : codeSystem // ignore: cast_nullable_to_non_nullable
as String?,codeCode: freezed == codeCode ? _self.codeCode : codeCode // ignore: cast_nullable_to_non_nullable
as String?,codeDisplay: null == codeDisplay ? _self.codeDisplay : codeDisplay // ignore: cast_nullable_to_non_nullable
as String,clinicalStatus: freezed == clinicalStatus ? _self.clinicalStatus : clinicalStatus // ignore: cast_nullable_to_non_nullable
as ClinicalStatus?,verificationStatus: freezed == verificationStatus ? _self.verificationStatus : verificationStatus // ignore: cast_nullable_to_non_nullable
as VerificationStatus?,note: freezed == note ? _self.note : note // ignore: cast_nullable_to_non_nullable
as String?,recordedDate: freezed == recordedDate ? _self.recordedDate : recordedDate // ignore: cast_nullable_to_non_nullable
as DateTime?,sourceEncounterId: freezed == sourceEncounterId ? _self.sourceEncounterId : sourceEncounterId // ignore: cast_nullable_to_non_nullable
as String?,asserter: null == asserter ? _self.asserter : asserter // ignore: cast_nullable_to_non_nullable
as AsserterKind,provenance: freezed == provenance ? _self.provenance : provenance // ignore: cast_nullable_to_non_nullable
as FactProvenance?,
  ));
}
/// Create a copy of AssertedFact
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$FactProvenanceCopyWith<$Res>? get provenance {
    if (_self.provenance == null) {
    return null;
  }

  return $FactProvenanceCopyWith<$Res>(_self.provenance!, (value) {
    return _then(_self.copyWith(provenance: value));
  });
}
}


/// Adds pattern-matching-related methods to [AssertedFact].
extension AssertedFactPatterns on AssertedFact {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AssertedFact value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AssertedFact() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AssertedFact value)  $default,){
final _that = this;
switch (_that) {
case _AssertedFact():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AssertedFact value)?  $default,){
final _that = this;
switch (_that) {
case _AssertedFact() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( AssertedFactKind kind,  String id,  String? codeSystem,  String? codeCode,  String codeDisplay,  ClinicalStatus? clinicalStatus,  VerificationStatus? verificationStatus,  String? note,  DateTime? recordedDate,  String? sourceEncounterId,  AsserterKind asserter,  FactProvenance? provenance)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AssertedFact() when $default != null:
return $default(_that.kind,_that.id,_that.codeSystem,_that.codeCode,_that.codeDisplay,_that.clinicalStatus,_that.verificationStatus,_that.note,_that.recordedDate,_that.sourceEncounterId,_that.asserter,_that.provenance);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( AssertedFactKind kind,  String id,  String? codeSystem,  String? codeCode,  String codeDisplay,  ClinicalStatus? clinicalStatus,  VerificationStatus? verificationStatus,  String? note,  DateTime? recordedDate,  String? sourceEncounterId,  AsserterKind asserter,  FactProvenance? provenance)  $default,) {final _that = this;
switch (_that) {
case _AssertedFact():
return $default(_that.kind,_that.id,_that.codeSystem,_that.codeCode,_that.codeDisplay,_that.clinicalStatus,_that.verificationStatus,_that.note,_that.recordedDate,_that.sourceEncounterId,_that.asserter,_that.provenance);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( AssertedFactKind kind,  String id,  String? codeSystem,  String? codeCode,  String codeDisplay,  ClinicalStatus? clinicalStatus,  VerificationStatus? verificationStatus,  String? note,  DateTime? recordedDate,  String? sourceEncounterId,  AsserterKind asserter,  FactProvenance? provenance)?  $default,) {final _that = this;
switch (_that) {
case _AssertedFact() when $default != null:
return $default(_that.kind,_that.id,_that.codeSystem,_that.codeCode,_that.codeDisplay,_that.clinicalStatus,_that.verificationStatus,_that.note,_that.recordedDate,_that.sourceEncounterId,_that.asserter,_that.provenance);case _:
  return null;

}
}

}

/// @nodoc


class _AssertedFact extends AssertedFact {
  const _AssertedFact({required this.kind, required this.id, this.codeSystem, this.codeCode, required this.codeDisplay, this.clinicalStatus, this.verificationStatus, this.note, this.recordedDate, this.sourceEncounterId, required this.asserter, this.provenance}): super._();
  

/// Which …0049 table the fact lives in (`kind`).
@override final  AssertedFactKind kind;
/// The source row's primary key (`id`) — the target of an edit/delete.
@override final  String id;
/// The coded system|code|display of the fact (the FK-validated catalog pick).
/// [codeSystem]/[codeCode] may be null for a legacy row that predates coding.
@override final  String? codeSystem;
@override final  String? codeCode;
@override final  String codeDisplay;
/// The fact's clinical status (`clinical_status`). Null when the source row
/// left it unset.
@override final  ClinicalStatus? clinicalStatus;
/// The fact's verification status (`verification_status`). Patient-asserted
/// facts default `unconfirmed` (…0049); provider facts may be `confirmed`.
@override final  VerificationStatus? verificationStatus;
/// The server-decrypted free-text note (`note`), plaintext. Null when the
/// source row carried no note.
@override final  String? note;
/// When the fact was recorded (`recorded_date`).
@override final  DateTime? recordedDate;
/// The visit the fact was recorded during (`source_encounter_id`), if any —
/// the link-to-source-visit the provider drill-down surfaces (D3-16).
@override final  String? sourceEncounterId;
/// Who asserted the fact (`asserter`) — the PAT-05 discriminator.
@override final  AsserterKind asserter;
/// The minimal provenance label — present ONLY on a provider-recorded fact
/// (…0051 emits `provenance: null` for patient rows).
@override final  FactProvenance? provenance;

/// Create a copy of AssertedFact
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AssertedFactCopyWith<_AssertedFact> get copyWith => __$AssertedFactCopyWithImpl<_AssertedFact>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _AssertedFact&&(identical(other.kind, kind) || other.kind == kind)&&(identical(other.id, id) || other.id == id)&&(identical(other.codeSystem, codeSystem) || other.codeSystem == codeSystem)&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.codeDisplay, codeDisplay) || other.codeDisplay == codeDisplay)&&(identical(other.clinicalStatus, clinicalStatus) || other.clinicalStatus == clinicalStatus)&&(identical(other.verificationStatus, verificationStatus) || other.verificationStatus == verificationStatus)&&(identical(other.note, note) || other.note == note)&&(identical(other.recordedDate, recordedDate) || other.recordedDate == recordedDate)&&(identical(other.sourceEncounterId, sourceEncounterId) || other.sourceEncounterId == sourceEncounterId)&&(identical(other.asserter, asserter) || other.asserter == asserter)&&(identical(other.provenance, provenance) || other.provenance == provenance));
}


@override
int get hashCode => Object.hash(runtimeType,kind,id,codeSystem,codeCode,codeDisplay,clinicalStatus,verificationStatus,note,recordedDate,sourceEncounterId,asserter,provenance);

@override
String toString() {
  return 'AssertedFact(kind: $kind, id: $id, codeSystem: $codeSystem, codeCode: $codeCode, codeDisplay: $codeDisplay, clinicalStatus: $clinicalStatus, verificationStatus: $verificationStatus, note: $note, recordedDate: $recordedDate, sourceEncounterId: $sourceEncounterId, asserter: $asserter, provenance: $provenance)';
}


}

/// @nodoc
abstract mixin class _$AssertedFactCopyWith<$Res> implements $AssertedFactCopyWith<$Res> {
  factory _$AssertedFactCopyWith(_AssertedFact value, $Res Function(_AssertedFact) _then) = __$AssertedFactCopyWithImpl;
@override @useResult
$Res call({
 AssertedFactKind kind, String id, String? codeSystem, String? codeCode, String codeDisplay, ClinicalStatus? clinicalStatus, VerificationStatus? verificationStatus, String? note, DateTime? recordedDate, String? sourceEncounterId, AsserterKind asserter, FactProvenance? provenance
});


@override $FactProvenanceCopyWith<$Res>? get provenance;

}
/// @nodoc
class __$AssertedFactCopyWithImpl<$Res>
    implements _$AssertedFactCopyWith<$Res> {
  __$AssertedFactCopyWithImpl(this._self, this._then);

  final _AssertedFact _self;
  final $Res Function(_AssertedFact) _then;

/// Create a copy of AssertedFact
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? kind = null,Object? id = null,Object? codeSystem = freezed,Object? codeCode = freezed,Object? codeDisplay = null,Object? clinicalStatus = freezed,Object? verificationStatus = freezed,Object? note = freezed,Object? recordedDate = freezed,Object? sourceEncounterId = freezed,Object? asserter = null,Object? provenance = freezed,}) {
  return _then(_AssertedFact(
kind: null == kind ? _self.kind : kind // ignore: cast_nullable_to_non_nullable
as AssertedFactKind,id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,codeSystem: freezed == codeSystem ? _self.codeSystem : codeSystem // ignore: cast_nullable_to_non_nullable
as String?,codeCode: freezed == codeCode ? _self.codeCode : codeCode // ignore: cast_nullable_to_non_nullable
as String?,codeDisplay: null == codeDisplay ? _self.codeDisplay : codeDisplay // ignore: cast_nullable_to_non_nullable
as String,clinicalStatus: freezed == clinicalStatus ? _self.clinicalStatus : clinicalStatus // ignore: cast_nullable_to_non_nullable
as ClinicalStatus?,verificationStatus: freezed == verificationStatus ? _self.verificationStatus : verificationStatus // ignore: cast_nullable_to_non_nullable
as VerificationStatus?,note: freezed == note ? _self.note : note // ignore: cast_nullable_to_non_nullable
as String?,recordedDate: freezed == recordedDate ? _self.recordedDate : recordedDate // ignore: cast_nullable_to_non_nullable
as DateTime?,sourceEncounterId: freezed == sourceEncounterId ? _self.sourceEncounterId : sourceEncounterId // ignore: cast_nullable_to_non_nullable
as String?,asserter: null == asserter ? _self.asserter : asserter // ignore: cast_nullable_to_non_nullable
as AsserterKind,provenance: freezed == provenance ? _self.provenance : provenance // ignore: cast_nullable_to_non_nullable
as FactProvenance?,
  ));
}

/// Create a copy of AssertedFact
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$FactProvenanceCopyWith<$Res>? get provenance {
    if (_self.provenance == null) {
    return null;
  }

  return $FactProvenanceCopyWith<$Res>(_self.provenance!, (value) {
    return _then(_self.copyWith(provenance: value));
  });
}
}

// dart format on
