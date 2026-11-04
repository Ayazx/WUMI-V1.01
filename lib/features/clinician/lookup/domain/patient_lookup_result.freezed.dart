// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'patient_lookup_result.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PatientLookupResult {

 bool get found; String? get patientId; String? get appId; String? get givenName; String? get familyName; String? get gender; DateTime? get birthDate; String? get photoPath; String? get claimState;
/// Create a copy of PatientLookupResult
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PatientLookupResultCopyWith<PatientLookupResult> get copyWith => _$PatientLookupResultCopyWithImpl<PatientLookupResult>(this as PatientLookupResult, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PatientLookupResult&&(identical(other.found, found) || other.found == found)&&(identical(other.patientId, patientId) || other.patientId == patientId)&&(identical(other.appId, appId) || other.appId == appId)&&(identical(other.givenName, givenName) || other.givenName == givenName)&&(identical(other.familyName, familyName) || other.familyName == familyName)&&(identical(other.gender, gender) || other.gender == gender)&&(identical(other.birthDate, birthDate) || other.birthDate == birthDate)&&(identical(other.photoPath, photoPath) || other.photoPath == photoPath)&&(identical(other.claimState, claimState) || other.claimState == claimState));
}


@override
int get hashCode => Object.hash(runtimeType,found,patientId,appId,givenName,familyName,gender,birthDate,photoPath,claimState);

@override
String toString() {
  return 'PatientLookupResult(found: $found, patientId: $patientId, appId: $appId, givenName: $givenName, familyName: $familyName, gender: $gender, birthDate: $birthDate, photoPath: $photoPath, claimState: $claimState)';
}


}

/// @nodoc
abstract mixin class $PatientLookupResultCopyWith<$Res>  {
  factory $PatientLookupResultCopyWith(PatientLookupResult value, $Res Function(PatientLookupResult) _then) = _$PatientLookupResultCopyWithImpl;
@useResult
$Res call({
 bool found, String? patientId, String? appId, String? givenName, String? familyName, String? gender, DateTime? birthDate, String? photoPath, String? claimState
});




}
/// @nodoc
class _$PatientLookupResultCopyWithImpl<$Res>
    implements $PatientLookupResultCopyWith<$Res> {
  _$PatientLookupResultCopyWithImpl(this._self, this._then);

  final PatientLookupResult _self;
  final $Res Function(PatientLookupResult) _then;

/// Create a copy of PatientLookupResult
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? found = null,Object? patientId = freezed,Object? appId = freezed,Object? givenName = freezed,Object? familyName = freezed,Object? gender = freezed,Object? birthDate = freezed,Object? photoPath = freezed,Object? claimState = freezed,}) {
  return _then(_self.copyWith(
found: null == found ? _self.found : found // ignore: cast_nullable_to_non_nullable
as bool,patientId: freezed == patientId ? _self.patientId : patientId // ignore: cast_nullable_to_non_nullable
as String?,appId: freezed == appId ? _self.appId : appId // ignore: cast_nullable_to_non_nullable
as String?,givenName: freezed == givenName ? _self.givenName : givenName // ignore: cast_nullable_to_non_nullable
as String?,familyName: freezed == familyName ? _self.familyName : familyName // ignore: cast_nullable_to_non_nullable
as String?,gender: freezed == gender ? _self.gender : gender // ignore: cast_nullable_to_non_nullable
as String?,birthDate: freezed == birthDate ? _self.birthDate : birthDate // ignore: cast_nullable_to_non_nullable
as DateTime?,photoPath: freezed == photoPath ? _self.photoPath : photoPath // ignore: cast_nullable_to_non_nullable
as String?,claimState: freezed == claimState ? _self.claimState : claimState // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [PatientLookupResult].
extension PatientLookupResultPatterns on PatientLookupResult {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PatientLookupResult value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PatientLookupResult() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PatientLookupResult value)  $default,){
final _that = this;
switch (_that) {
case _PatientLookupResult():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PatientLookupResult value)?  $default,){
final _that = this;
switch (_that) {
case _PatientLookupResult() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( bool found,  String? patientId,  String? appId,  String? givenName,  String? familyName,  String? gender,  DateTime? birthDate,  String? photoPath,  String? claimState)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PatientLookupResult() when $default != null:
return $default(_that.found,_that.patientId,_that.appId,_that.givenName,_that.familyName,_that.gender,_that.birthDate,_that.photoPath,_that.claimState);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( bool found,  String? patientId,  String? appId,  String? givenName,  String? familyName,  String? gender,  DateTime? birthDate,  String? photoPath,  String? claimState)  $default,) {final _that = this;
switch (_that) {
case _PatientLookupResult():
return $default(_that.found,_that.patientId,_that.appId,_that.givenName,_that.familyName,_that.gender,_that.birthDate,_that.photoPath,_that.claimState);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( bool found,  String? patientId,  String? appId,  String? givenName,  String? familyName,  String? gender,  DateTime? birthDate,  String? photoPath,  String? claimState)?  $default,) {final _that = this;
switch (_that) {
case _PatientLookupResult() when $default != null:
return $default(_that.found,_that.patientId,_that.appId,_that.givenName,_that.familyName,_that.gender,_that.birthDate,_that.photoPath,_that.claimState);case _:
  return null;

}
}

}

/// @nodoc


class _PatientLookupResult extends PatientLookupResult {
  const _PatientLookupResult({required this.found, this.patientId, this.appId, this.givenName, this.familyName, this.gender, this.birthDate, this.photoPath, this.claimState}): super._();
  

@override final  bool found;
@override final  String? patientId;
@override final  String? appId;
@override final  String? givenName;
@override final  String? familyName;
@override final  String? gender;
@override final  DateTime? birthDate;
@override final  String? photoPath;
@override final  String? claimState;

/// Create a copy of PatientLookupResult
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PatientLookupResultCopyWith<_PatientLookupResult> get copyWith => __$PatientLookupResultCopyWithImpl<_PatientLookupResult>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PatientLookupResult&&(identical(other.found, found) || other.found == found)&&(identical(other.patientId, patientId) || other.patientId == patientId)&&(identical(other.appId, appId) || other.appId == appId)&&(identical(other.givenName, givenName) || other.givenName == givenName)&&(identical(other.familyName, familyName) || other.familyName == familyName)&&(identical(other.gender, gender) || other.gender == gender)&&(identical(other.birthDate, birthDate) || other.birthDate == birthDate)&&(identical(other.photoPath, photoPath) || other.photoPath == photoPath)&&(identical(other.claimState, claimState) || other.claimState == claimState));
}


@override
int get hashCode => Object.hash(runtimeType,found,patientId,appId,givenName,familyName,gender,birthDate,photoPath,claimState);

@override
String toString() {
  return 'PatientLookupResult(found: $found, patientId: $patientId, appId: $appId, givenName: $givenName, familyName: $familyName, gender: $gender, birthDate: $birthDate, photoPath: $photoPath, claimState: $claimState)';
}


}

/// @nodoc
abstract mixin class _$PatientLookupResultCopyWith<$Res> implements $PatientLookupResultCopyWith<$Res> {
  factory _$PatientLookupResultCopyWith(_PatientLookupResult value, $Res Function(_PatientLookupResult) _then) = __$PatientLookupResultCopyWithImpl;
@override @useResult
$Res call({
 bool found, String? patientId, String? appId, String? givenName, String? familyName, String? gender, DateTime? birthDate, String? photoPath, String? claimState
});




}
/// @nodoc
class __$PatientLookupResultCopyWithImpl<$Res>
    implements _$PatientLookupResultCopyWith<$Res> {
  __$PatientLookupResultCopyWithImpl(this._self, this._then);

  final _PatientLookupResult _self;
  final $Res Function(_PatientLookupResult) _then;

/// Create a copy of PatientLookupResult
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? found = null,Object? patientId = freezed,Object? appId = freezed,Object? givenName = freezed,Object? familyName = freezed,Object? gender = freezed,Object? birthDate = freezed,Object? photoPath = freezed,Object? claimState = freezed,}) {
  return _then(_PatientLookupResult(
found: null == found ? _self.found : found // ignore: cast_nullable_to_non_nullable
as bool,patientId: freezed == patientId ? _self.patientId : patientId // ignore: cast_nullable_to_non_nullable
as String?,appId: freezed == appId ? _self.appId : appId // ignore: cast_nullable_to_non_nullable
as String?,givenName: freezed == givenName ? _self.givenName : givenName // ignore: cast_nullable_to_non_nullable
as String?,familyName: freezed == familyName ? _self.familyName : familyName // ignore: cast_nullable_to_non_nullable
as String?,gender: freezed == gender ? _self.gender : gender // ignore: cast_nullable_to_non_nullable
as String?,birthDate: freezed == birthDate ? _self.birthDate : birthDate // ignore: cast_nullable_to_non_nullable
as DateTime?,photoPath: freezed == photoPath ? _self.photoPath : photoPath // ignore: cast_nullable_to_non_nullable
as String?,claimState: freezed == claimState ? _self.claimState : claimState // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
