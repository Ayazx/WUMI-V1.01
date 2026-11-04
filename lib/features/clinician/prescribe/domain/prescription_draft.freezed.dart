// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'prescription_draft.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$SelectedMedication {

/// The FHIR CodeSystem URI (RxNorm or `urn:wumi:formulary`) — null for free text.
 String? get codeSystem;/// The RxNorm / formulary code — null/empty for the free-text fallback.
 String? get codeCode;/// The human-readable medication name shown on the selected-medicine row.
 String get display;
/// Create a copy of SelectedMedication
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SelectedMedicationCopyWith<SelectedMedication> get copyWith => _$SelectedMedicationCopyWithImpl<SelectedMedication>(this as SelectedMedication, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SelectedMedication&&(identical(other.codeSystem, codeSystem) || other.codeSystem == codeSystem)&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.display, display) || other.display == display));
}


@override
int get hashCode => Object.hash(runtimeType,codeSystem,codeCode,display);

@override
String toString() {
  return 'SelectedMedication(codeSystem: $codeSystem, codeCode: $codeCode, display: $display)';
}


}

/// @nodoc
abstract mixin class $SelectedMedicationCopyWith<$Res>  {
  factory $SelectedMedicationCopyWith(SelectedMedication value, $Res Function(SelectedMedication) _then) = _$SelectedMedicationCopyWithImpl;
@useResult
$Res call({
 String? codeSystem, String? codeCode, String display
});




}
/// @nodoc
class _$SelectedMedicationCopyWithImpl<$Res>
    implements $SelectedMedicationCopyWith<$Res> {
  _$SelectedMedicationCopyWithImpl(this._self, this._then);

  final SelectedMedication _self;
  final $Res Function(SelectedMedication) _then;

/// Create a copy of SelectedMedication
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? codeSystem = freezed,Object? codeCode = freezed,Object? display = null,}) {
  return _then(_self.copyWith(
codeSystem: freezed == codeSystem ? _self.codeSystem : codeSystem // ignore: cast_nullable_to_non_nullable
as String?,codeCode: freezed == codeCode ? _self.codeCode : codeCode // ignore: cast_nullable_to_non_nullable
as String?,display: null == display ? _self.display : display // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [SelectedMedication].
extension SelectedMedicationPatterns on SelectedMedication {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SelectedMedication value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SelectedMedication() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SelectedMedication value)  $default,){
final _that = this;
switch (_that) {
case _SelectedMedication():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SelectedMedication value)?  $default,){
final _that = this;
switch (_that) {
case _SelectedMedication() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String? codeSystem,  String? codeCode,  String display)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SelectedMedication() when $default != null:
return $default(_that.codeSystem,_that.codeCode,_that.display);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String? codeSystem,  String? codeCode,  String display)  $default,) {final _that = this;
switch (_that) {
case _SelectedMedication():
return $default(_that.codeSystem,_that.codeCode,_that.display);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String? codeSystem,  String? codeCode,  String display)?  $default,) {final _that = this;
switch (_that) {
case _SelectedMedication() when $default != null:
return $default(_that.codeSystem,_that.codeCode,_that.display);case _:
  return null;

}
}

}

/// @nodoc


class _SelectedMedication extends SelectedMedication {
  const _SelectedMedication({this.codeSystem, this.codeCode, required this.display}): super._();
  

/// The FHIR CodeSystem URI (RxNorm or `urn:wumi:formulary`) — null for free text.
@override final  String? codeSystem;
/// The RxNorm / formulary code — null/empty for the free-text fallback.
@override final  String? codeCode;
/// The human-readable medication name shown on the selected-medicine row.
@override final  String display;

/// Create a copy of SelectedMedication
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SelectedMedicationCopyWith<_SelectedMedication> get copyWith => __$SelectedMedicationCopyWithImpl<_SelectedMedication>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _SelectedMedication&&(identical(other.codeSystem, codeSystem) || other.codeSystem == codeSystem)&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.display, display) || other.display == display));
}


@override
int get hashCode => Object.hash(runtimeType,codeSystem,codeCode,display);

@override
String toString() {
  return 'SelectedMedication(codeSystem: $codeSystem, codeCode: $codeCode, display: $display)';
}


}

/// @nodoc
abstract mixin class _$SelectedMedicationCopyWith<$Res> implements $SelectedMedicationCopyWith<$Res> {
  factory _$SelectedMedicationCopyWith(_SelectedMedication value, $Res Function(_SelectedMedication) _then) = __$SelectedMedicationCopyWithImpl;
@override @useResult
$Res call({
 String? codeSystem, String? codeCode, String display
});




}
/// @nodoc
class __$SelectedMedicationCopyWithImpl<$Res>
    implements _$SelectedMedicationCopyWith<$Res> {
  __$SelectedMedicationCopyWithImpl(this._self, this._then);

  final _SelectedMedication _self;
  final $Res Function(_SelectedMedication) _then;

/// Create a copy of SelectedMedication
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? codeSystem = freezed,Object? codeCode = freezed,Object? display = null,}) {
  return _then(_SelectedMedication(
codeSystem: freezed == codeSystem ? _self.codeSystem : codeSystem // ignore: cast_nullable_to_non_nullable
as String?,codeCode: freezed == codeCode ? _self.codeCode : codeCode // ignore: cast_nullable_to_non_nullable
as String?,display: null == display ? _self.display : display // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$PrescriptionDraft {

 SelectedMedication? get medication; String get doseQuantity; String get doseUnit; String get route; String get frequency; String get durationDays; String get dispenseQuantity; String get refillsAllowed; String get instructions; bool get allergyOverride; String? get overrideReason;
/// Create a copy of PrescriptionDraft
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PrescriptionDraftCopyWith<PrescriptionDraft> get copyWith => _$PrescriptionDraftCopyWithImpl<PrescriptionDraft>(this as PrescriptionDraft, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PrescriptionDraft&&(identical(other.medication, medication) || other.medication == medication)&&(identical(other.doseQuantity, doseQuantity) || other.doseQuantity == doseQuantity)&&(identical(other.doseUnit, doseUnit) || other.doseUnit == doseUnit)&&(identical(other.route, route) || other.route == route)&&(identical(other.frequency, frequency) || other.frequency == frequency)&&(identical(other.durationDays, durationDays) || other.durationDays == durationDays)&&(identical(other.dispenseQuantity, dispenseQuantity) || other.dispenseQuantity == dispenseQuantity)&&(identical(other.refillsAllowed, refillsAllowed) || other.refillsAllowed == refillsAllowed)&&(identical(other.instructions, instructions) || other.instructions == instructions)&&(identical(other.allergyOverride, allergyOverride) || other.allergyOverride == allergyOverride)&&(identical(other.overrideReason, overrideReason) || other.overrideReason == overrideReason));
}


@override
int get hashCode => Object.hash(runtimeType,medication,doseQuantity,doseUnit,route,frequency,durationDays,dispenseQuantity,refillsAllowed,instructions,allergyOverride,overrideReason);

@override
String toString() {
  return 'PrescriptionDraft(medication: $medication, doseQuantity: $doseQuantity, doseUnit: $doseUnit, route: $route, frequency: $frequency, durationDays: $durationDays, dispenseQuantity: $dispenseQuantity, refillsAllowed: $refillsAllowed, instructions: $instructions, allergyOverride: $allergyOverride, overrideReason: $overrideReason)';
}


}

/// @nodoc
abstract mixin class $PrescriptionDraftCopyWith<$Res>  {
  factory $PrescriptionDraftCopyWith(PrescriptionDraft value, $Res Function(PrescriptionDraft) _then) = _$PrescriptionDraftCopyWithImpl;
@useResult
$Res call({
 SelectedMedication? medication, String doseQuantity, String doseUnit, String route, String frequency, String durationDays, String dispenseQuantity, String refillsAllowed, String instructions, bool allergyOverride, String? overrideReason
});


$SelectedMedicationCopyWith<$Res>? get medication;

}
/// @nodoc
class _$PrescriptionDraftCopyWithImpl<$Res>
    implements $PrescriptionDraftCopyWith<$Res> {
  _$PrescriptionDraftCopyWithImpl(this._self, this._then);

  final PrescriptionDraft _self;
  final $Res Function(PrescriptionDraft) _then;

/// Create a copy of PrescriptionDraft
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? medication = freezed,Object? doseQuantity = null,Object? doseUnit = null,Object? route = null,Object? frequency = null,Object? durationDays = null,Object? dispenseQuantity = null,Object? refillsAllowed = null,Object? instructions = null,Object? allergyOverride = null,Object? overrideReason = freezed,}) {
  return _then(_self.copyWith(
medication: freezed == medication ? _self.medication : medication // ignore: cast_nullable_to_non_nullable
as SelectedMedication?,doseQuantity: null == doseQuantity ? _self.doseQuantity : doseQuantity // ignore: cast_nullable_to_non_nullable
as String,doseUnit: null == doseUnit ? _self.doseUnit : doseUnit // ignore: cast_nullable_to_non_nullable
as String,route: null == route ? _self.route : route // ignore: cast_nullable_to_non_nullable
as String,frequency: null == frequency ? _self.frequency : frequency // ignore: cast_nullable_to_non_nullable
as String,durationDays: null == durationDays ? _self.durationDays : durationDays // ignore: cast_nullable_to_non_nullable
as String,dispenseQuantity: null == dispenseQuantity ? _self.dispenseQuantity : dispenseQuantity // ignore: cast_nullable_to_non_nullable
as String,refillsAllowed: null == refillsAllowed ? _self.refillsAllowed : refillsAllowed // ignore: cast_nullable_to_non_nullable
as String,instructions: null == instructions ? _self.instructions : instructions // ignore: cast_nullable_to_non_nullable
as String,allergyOverride: null == allergyOverride ? _self.allergyOverride : allergyOverride // ignore: cast_nullable_to_non_nullable
as bool,overrideReason: freezed == overrideReason ? _self.overrideReason : overrideReason // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}
/// Create a copy of PrescriptionDraft
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SelectedMedicationCopyWith<$Res>? get medication {
    if (_self.medication == null) {
    return null;
  }

  return $SelectedMedicationCopyWith<$Res>(_self.medication!, (value) {
    return _then(_self.copyWith(medication: value));
  });
}
}


/// Adds pattern-matching-related methods to [PrescriptionDraft].
extension PrescriptionDraftPatterns on PrescriptionDraft {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PrescriptionDraft value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PrescriptionDraft() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PrescriptionDraft value)  $default,){
final _that = this;
switch (_that) {
case _PrescriptionDraft():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PrescriptionDraft value)?  $default,){
final _that = this;
switch (_that) {
case _PrescriptionDraft() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( SelectedMedication? medication,  String doseQuantity,  String doseUnit,  String route,  String frequency,  String durationDays,  String dispenseQuantity,  String refillsAllowed,  String instructions,  bool allergyOverride,  String? overrideReason)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PrescriptionDraft() when $default != null:
return $default(_that.medication,_that.doseQuantity,_that.doseUnit,_that.route,_that.frequency,_that.durationDays,_that.dispenseQuantity,_that.refillsAllowed,_that.instructions,_that.allergyOverride,_that.overrideReason);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( SelectedMedication? medication,  String doseQuantity,  String doseUnit,  String route,  String frequency,  String durationDays,  String dispenseQuantity,  String refillsAllowed,  String instructions,  bool allergyOverride,  String? overrideReason)  $default,) {final _that = this;
switch (_that) {
case _PrescriptionDraft():
return $default(_that.medication,_that.doseQuantity,_that.doseUnit,_that.route,_that.frequency,_that.durationDays,_that.dispenseQuantity,_that.refillsAllowed,_that.instructions,_that.allergyOverride,_that.overrideReason);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( SelectedMedication? medication,  String doseQuantity,  String doseUnit,  String route,  String frequency,  String durationDays,  String dispenseQuantity,  String refillsAllowed,  String instructions,  bool allergyOverride,  String? overrideReason)?  $default,) {final _that = this;
switch (_that) {
case _PrescriptionDraft() when $default != null:
return $default(_that.medication,_that.doseQuantity,_that.doseUnit,_that.route,_that.frequency,_that.durationDays,_that.dispenseQuantity,_that.refillsAllowed,_that.instructions,_that.allergyOverride,_that.overrideReason);case _:
  return null;

}
}

}

/// @nodoc


class _PrescriptionDraft extends PrescriptionDraft {
  const _PrescriptionDraft({this.medication, this.doseQuantity = '', this.doseUnit = '', this.route = '', this.frequency = '', this.durationDays = '', this.dispenseQuantity = '', this.refillsAllowed = '', this.instructions = '', this.allergyOverride = false, this.overrideReason}): super._();
  

@override final  SelectedMedication? medication;
@override@JsonKey() final  String doseQuantity;
@override@JsonKey() final  String doseUnit;
@override@JsonKey() final  String route;
@override@JsonKey() final  String frequency;
@override@JsonKey() final  String durationDays;
@override@JsonKey() final  String dispenseQuantity;
@override@JsonKey() final  String refillsAllowed;
@override@JsonKey() final  String instructions;
@override@JsonKey() final  bool allergyOverride;
@override final  String? overrideReason;

/// Create a copy of PrescriptionDraft
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PrescriptionDraftCopyWith<_PrescriptionDraft> get copyWith => __$PrescriptionDraftCopyWithImpl<_PrescriptionDraft>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PrescriptionDraft&&(identical(other.medication, medication) || other.medication == medication)&&(identical(other.doseQuantity, doseQuantity) || other.doseQuantity == doseQuantity)&&(identical(other.doseUnit, doseUnit) || other.doseUnit == doseUnit)&&(identical(other.route, route) || other.route == route)&&(identical(other.frequency, frequency) || other.frequency == frequency)&&(identical(other.durationDays, durationDays) || other.durationDays == durationDays)&&(identical(other.dispenseQuantity, dispenseQuantity) || other.dispenseQuantity == dispenseQuantity)&&(identical(other.refillsAllowed, refillsAllowed) || other.refillsAllowed == refillsAllowed)&&(identical(other.instructions, instructions) || other.instructions == instructions)&&(identical(other.allergyOverride, allergyOverride) || other.allergyOverride == allergyOverride)&&(identical(other.overrideReason, overrideReason) || other.overrideReason == overrideReason));
}


@override
int get hashCode => Object.hash(runtimeType,medication,doseQuantity,doseUnit,route,frequency,durationDays,dispenseQuantity,refillsAllowed,instructions,allergyOverride,overrideReason);

@override
String toString() {
  return 'PrescriptionDraft(medication: $medication, doseQuantity: $doseQuantity, doseUnit: $doseUnit, route: $route, frequency: $frequency, durationDays: $durationDays, dispenseQuantity: $dispenseQuantity, refillsAllowed: $refillsAllowed, instructions: $instructions, allergyOverride: $allergyOverride, overrideReason: $overrideReason)';
}


}

/// @nodoc
abstract mixin class _$PrescriptionDraftCopyWith<$Res> implements $PrescriptionDraftCopyWith<$Res> {
  factory _$PrescriptionDraftCopyWith(_PrescriptionDraft value, $Res Function(_PrescriptionDraft) _then) = __$PrescriptionDraftCopyWithImpl;
@override @useResult
$Res call({
 SelectedMedication? medication, String doseQuantity, String doseUnit, String route, String frequency, String durationDays, String dispenseQuantity, String refillsAllowed, String instructions, bool allergyOverride, String? overrideReason
});


@override $SelectedMedicationCopyWith<$Res>? get medication;

}
/// @nodoc
class __$PrescriptionDraftCopyWithImpl<$Res>
    implements _$PrescriptionDraftCopyWith<$Res> {
  __$PrescriptionDraftCopyWithImpl(this._self, this._then);

  final _PrescriptionDraft _self;
  final $Res Function(_PrescriptionDraft) _then;

/// Create a copy of PrescriptionDraft
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? medication = freezed,Object? doseQuantity = null,Object? doseUnit = null,Object? route = null,Object? frequency = null,Object? durationDays = null,Object? dispenseQuantity = null,Object? refillsAllowed = null,Object? instructions = null,Object? allergyOverride = null,Object? overrideReason = freezed,}) {
  return _then(_PrescriptionDraft(
medication: freezed == medication ? _self.medication : medication // ignore: cast_nullable_to_non_nullable
as SelectedMedication?,doseQuantity: null == doseQuantity ? _self.doseQuantity : doseQuantity // ignore: cast_nullable_to_non_nullable
as String,doseUnit: null == doseUnit ? _self.doseUnit : doseUnit // ignore: cast_nullable_to_non_nullable
as String,route: null == route ? _self.route : route // ignore: cast_nullable_to_non_nullable
as String,frequency: null == frequency ? _self.frequency : frequency // ignore: cast_nullable_to_non_nullable
as String,durationDays: null == durationDays ? _self.durationDays : durationDays // ignore: cast_nullable_to_non_nullable
as String,dispenseQuantity: null == dispenseQuantity ? _self.dispenseQuantity : dispenseQuantity // ignore: cast_nullable_to_non_nullable
as String,refillsAllowed: null == refillsAllowed ? _self.refillsAllowed : refillsAllowed // ignore: cast_nullable_to_non_nullable
as String,instructions: null == instructions ? _self.instructions : instructions // ignore: cast_nullable_to_non_nullable
as String,allergyOverride: null == allergyOverride ? _self.allergyOverride : allergyOverride // ignore: cast_nullable_to_non_nullable
as bool,overrideReason: freezed == overrideReason ? _self.overrideReason : overrideReason // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

/// Create a copy of PrescriptionDraft
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$SelectedMedicationCopyWith<$Res>? get medication {
    if (_self.medication == null) {
    return null;
  }

  return $SelectedMedicationCopyWith<$Res>(_self.medication!, (value) {
    return _then(_self.copyWith(medication: value));
  });
}
}

// dart format on
