// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'patient_profile.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PatientProfile {

/// The patient's App ID (`WMH-XXXXXXX`, plaintext) — the QR/text identity key.
 String get appId;/// The patient's own `patients.id` (from the self-scoped SELECT) — the target
/// the patient photo is set against (D4-09). Null until the self-row resolves.
 String? get patientId;/// The canonical photo pointer `patients.fhir_extensions->>'photo_path'` (D4-09)
/// — the private-bucket object path the patient's own photo lives at. Null when
/// no photo has been set (the honest initials avatar shows).
 String? get photoPath;/// Given (first) name — read-only in Phase 3 (document-verified change is
/// DF-47/Phase-8).
 String? get givenName;/// Family (last) name — read-only in Phase 3 (DF-47/Phase-8).
 String? get familyName;/// The verified login email (from the auth session, NOT the patient row) —
/// OTP-verified change (D3-13).
 String? get email;/// Administrative gender — read-only in Phase 3 (DF-47/Phase-8).
 String? get gender;/// Date of birth — read-only in Phase 3 (DF-47/Phase-8).
 DateTime? get birthDate;/// CNIC (raw 13 digits, server-decrypted from `identifiers`) — NEVER editable;
/// shown formatted `XXXXX-XXXXXXX-X` by the edit screen.
 String? get cnic;/// Verified phone (E.164 or normalized; from the patient row) — OTP-verified
/// change (D3-13). Null when the patient has not added a number.
 String? get phone;/// Emergency-contact name (from `fhir_extensions.emergency_contact.name`) —
/// FREE edit.
 String? get emergencyContactName;/// Emergency-contact phone (from `fhir_extensions.emergency_contact.phone`) —
/// FREE edit.
 String? get emergencyContactPhone;
/// Create a copy of PatientProfile
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PatientProfileCopyWith<PatientProfile> get copyWith => _$PatientProfileCopyWithImpl<PatientProfile>(this as PatientProfile, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PatientProfile&&(identical(other.appId, appId) || other.appId == appId)&&(identical(other.patientId, patientId) || other.patientId == patientId)&&(identical(other.photoPath, photoPath) || other.photoPath == photoPath)&&(identical(other.givenName, givenName) || other.givenName == givenName)&&(identical(other.familyName, familyName) || other.familyName == familyName)&&(identical(other.email, email) || other.email == email)&&(identical(other.gender, gender) || other.gender == gender)&&(identical(other.birthDate, birthDate) || other.birthDate == birthDate)&&(identical(other.cnic, cnic) || other.cnic == cnic)&&(identical(other.phone, phone) || other.phone == phone)&&(identical(other.emergencyContactName, emergencyContactName) || other.emergencyContactName == emergencyContactName)&&(identical(other.emergencyContactPhone, emergencyContactPhone) || other.emergencyContactPhone == emergencyContactPhone));
}


@override
int get hashCode => Object.hash(runtimeType,appId,patientId,photoPath,givenName,familyName,email,gender,birthDate,cnic,phone,emergencyContactName,emergencyContactPhone);

@override
String toString() {
  return 'PatientProfile(appId: $appId, patientId: $patientId, photoPath: $photoPath, givenName: $givenName, familyName: $familyName, email: $email, gender: $gender, birthDate: $birthDate, cnic: $cnic, phone: $phone, emergencyContactName: $emergencyContactName, emergencyContactPhone: $emergencyContactPhone)';
}


}

/// @nodoc
abstract mixin class $PatientProfileCopyWith<$Res>  {
  factory $PatientProfileCopyWith(PatientProfile value, $Res Function(PatientProfile) _then) = _$PatientProfileCopyWithImpl;
@useResult
$Res call({
 String appId, String? patientId, String? photoPath, String? givenName, String? familyName, String? email, String? gender, DateTime? birthDate, String? cnic, String? phone, String? emergencyContactName, String? emergencyContactPhone
});




}
/// @nodoc
class _$PatientProfileCopyWithImpl<$Res>
    implements $PatientProfileCopyWith<$Res> {
  _$PatientProfileCopyWithImpl(this._self, this._then);

  final PatientProfile _self;
  final $Res Function(PatientProfile) _then;

/// Create a copy of PatientProfile
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? appId = null,Object? patientId = freezed,Object? photoPath = freezed,Object? givenName = freezed,Object? familyName = freezed,Object? email = freezed,Object? gender = freezed,Object? birthDate = freezed,Object? cnic = freezed,Object? phone = freezed,Object? emergencyContactName = freezed,Object? emergencyContactPhone = freezed,}) {
  return _then(_self.copyWith(
appId: null == appId ? _self.appId : appId // ignore: cast_nullable_to_non_nullable
as String,patientId: freezed == patientId ? _self.patientId : patientId // ignore: cast_nullable_to_non_nullable
as String?,photoPath: freezed == photoPath ? _self.photoPath : photoPath // ignore: cast_nullable_to_non_nullable
as String?,givenName: freezed == givenName ? _self.givenName : givenName // ignore: cast_nullable_to_non_nullable
as String?,familyName: freezed == familyName ? _self.familyName : familyName // ignore: cast_nullable_to_non_nullable
as String?,email: freezed == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String?,gender: freezed == gender ? _self.gender : gender // ignore: cast_nullable_to_non_nullable
as String?,birthDate: freezed == birthDate ? _self.birthDate : birthDate // ignore: cast_nullable_to_non_nullable
as DateTime?,cnic: freezed == cnic ? _self.cnic : cnic // ignore: cast_nullable_to_non_nullable
as String?,phone: freezed == phone ? _self.phone : phone // ignore: cast_nullable_to_non_nullable
as String?,emergencyContactName: freezed == emergencyContactName ? _self.emergencyContactName : emergencyContactName // ignore: cast_nullable_to_non_nullable
as String?,emergencyContactPhone: freezed == emergencyContactPhone ? _self.emergencyContactPhone : emergencyContactPhone // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [PatientProfile].
extension PatientProfilePatterns on PatientProfile {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PatientProfile value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PatientProfile() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PatientProfile value)  $default,){
final _that = this;
switch (_that) {
case _PatientProfile():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PatientProfile value)?  $default,){
final _that = this;
switch (_that) {
case _PatientProfile() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String appId,  String? patientId,  String? photoPath,  String? givenName,  String? familyName,  String? email,  String? gender,  DateTime? birthDate,  String? cnic,  String? phone,  String? emergencyContactName,  String? emergencyContactPhone)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PatientProfile() when $default != null:
return $default(_that.appId,_that.patientId,_that.photoPath,_that.givenName,_that.familyName,_that.email,_that.gender,_that.birthDate,_that.cnic,_that.phone,_that.emergencyContactName,_that.emergencyContactPhone);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String appId,  String? patientId,  String? photoPath,  String? givenName,  String? familyName,  String? email,  String? gender,  DateTime? birthDate,  String? cnic,  String? phone,  String? emergencyContactName,  String? emergencyContactPhone)  $default,) {final _that = this;
switch (_that) {
case _PatientProfile():
return $default(_that.appId,_that.patientId,_that.photoPath,_that.givenName,_that.familyName,_that.email,_that.gender,_that.birthDate,_that.cnic,_that.phone,_that.emergencyContactName,_that.emergencyContactPhone);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String appId,  String? patientId,  String? photoPath,  String? givenName,  String? familyName,  String? email,  String? gender,  DateTime? birthDate,  String? cnic,  String? phone,  String? emergencyContactName,  String? emergencyContactPhone)?  $default,) {final _that = this;
switch (_that) {
case _PatientProfile() when $default != null:
return $default(_that.appId,_that.patientId,_that.photoPath,_that.givenName,_that.familyName,_that.email,_that.gender,_that.birthDate,_that.cnic,_that.phone,_that.emergencyContactName,_that.emergencyContactPhone);case _:
  return null;

}
}

}

/// @nodoc


class _PatientProfile extends PatientProfile {
  const _PatientProfile({required this.appId, this.patientId, this.photoPath, this.givenName, this.familyName, this.email, this.gender, this.birthDate, this.cnic, this.phone, this.emergencyContactName, this.emergencyContactPhone}): super._();
  

/// The patient's App ID (`WMH-XXXXXXX`, plaintext) — the QR/text identity key.
@override final  String appId;
/// The patient's own `patients.id` (from the self-scoped SELECT) — the target
/// the patient photo is set against (D4-09). Null until the self-row resolves.
@override final  String? patientId;
/// The canonical photo pointer `patients.fhir_extensions->>'photo_path'` (D4-09)
/// — the private-bucket object path the patient's own photo lives at. Null when
/// no photo has been set (the honest initials avatar shows).
@override final  String? photoPath;
/// Given (first) name — read-only in Phase 3 (document-verified change is
/// DF-47/Phase-8).
@override final  String? givenName;
/// Family (last) name — read-only in Phase 3 (DF-47/Phase-8).
@override final  String? familyName;
/// The verified login email (from the auth session, NOT the patient row) —
/// OTP-verified change (D3-13).
@override final  String? email;
/// Administrative gender — read-only in Phase 3 (DF-47/Phase-8).
@override final  String? gender;
/// Date of birth — read-only in Phase 3 (DF-47/Phase-8).
@override final  DateTime? birthDate;
/// CNIC (raw 13 digits, server-decrypted from `identifiers`) — NEVER editable;
/// shown formatted `XXXXX-XXXXXXX-X` by the edit screen.
@override final  String? cnic;
/// Verified phone (E.164 or normalized; from the patient row) — OTP-verified
/// change (D3-13). Null when the patient has not added a number.
@override final  String? phone;
/// Emergency-contact name (from `fhir_extensions.emergency_contact.name`) —
/// FREE edit.
@override final  String? emergencyContactName;
/// Emergency-contact phone (from `fhir_extensions.emergency_contact.phone`) —
/// FREE edit.
@override final  String? emergencyContactPhone;

/// Create a copy of PatientProfile
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PatientProfileCopyWith<_PatientProfile> get copyWith => __$PatientProfileCopyWithImpl<_PatientProfile>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PatientProfile&&(identical(other.appId, appId) || other.appId == appId)&&(identical(other.patientId, patientId) || other.patientId == patientId)&&(identical(other.photoPath, photoPath) || other.photoPath == photoPath)&&(identical(other.givenName, givenName) || other.givenName == givenName)&&(identical(other.familyName, familyName) || other.familyName == familyName)&&(identical(other.email, email) || other.email == email)&&(identical(other.gender, gender) || other.gender == gender)&&(identical(other.birthDate, birthDate) || other.birthDate == birthDate)&&(identical(other.cnic, cnic) || other.cnic == cnic)&&(identical(other.phone, phone) || other.phone == phone)&&(identical(other.emergencyContactName, emergencyContactName) || other.emergencyContactName == emergencyContactName)&&(identical(other.emergencyContactPhone, emergencyContactPhone) || other.emergencyContactPhone == emergencyContactPhone));
}


@override
int get hashCode => Object.hash(runtimeType,appId,patientId,photoPath,givenName,familyName,email,gender,birthDate,cnic,phone,emergencyContactName,emergencyContactPhone);

@override
String toString() {
  return 'PatientProfile(appId: $appId, patientId: $patientId, photoPath: $photoPath, givenName: $givenName, familyName: $familyName, email: $email, gender: $gender, birthDate: $birthDate, cnic: $cnic, phone: $phone, emergencyContactName: $emergencyContactName, emergencyContactPhone: $emergencyContactPhone)';
}


}

/// @nodoc
abstract mixin class _$PatientProfileCopyWith<$Res> implements $PatientProfileCopyWith<$Res> {
  factory _$PatientProfileCopyWith(_PatientProfile value, $Res Function(_PatientProfile) _then) = __$PatientProfileCopyWithImpl;
@override @useResult
$Res call({
 String appId, String? patientId, String? photoPath, String? givenName, String? familyName, String? email, String? gender, DateTime? birthDate, String? cnic, String? phone, String? emergencyContactName, String? emergencyContactPhone
});




}
/// @nodoc
class __$PatientProfileCopyWithImpl<$Res>
    implements _$PatientProfileCopyWith<$Res> {
  __$PatientProfileCopyWithImpl(this._self, this._then);

  final _PatientProfile _self;
  final $Res Function(_PatientProfile) _then;

/// Create a copy of PatientProfile
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? appId = null,Object? patientId = freezed,Object? photoPath = freezed,Object? givenName = freezed,Object? familyName = freezed,Object? email = freezed,Object? gender = freezed,Object? birthDate = freezed,Object? cnic = freezed,Object? phone = freezed,Object? emergencyContactName = freezed,Object? emergencyContactPhone = freezed,}) {
  return _then(_PatientProfile(
appId: null == appId ? _self.appId : appId // ignore: cast_nullable_to_non_nullable
as String,patientId: freezed == patientId ? _self.patientId : patientId // ignore: cast_nullable_to_non_nullable
as String?,photoPath: freezed == photoPath ? _self.photoPath : photoPath // ignore: cast_nullable_to_non_nullable
as String?,givenName: freezed == givenName ? _self.givenName : givenName // ignore: cast_nullable_to_non_nullable
as String?,familyName: freezed == familyName ? _self.familyName : familyName // ignore: cast_nullable_to_non_nullable
as String?,email: freezed == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String?,gender: freezed == gender ? _self.gender : gender // ignore: cast_nullable_to_non_nullable
as String?,birthDate: freezed == birthDate ? _self.birthDate : birthDate // ignore: cast_nullable_to_non_nullable
as DateTime?,cnic: freezed == cnic ? _self.cnic : cnic // ignore: cast_nullable_to_non_nullable
as String?,phone: freezed == phone ? _self.phone : phone // ignore: cast_nullable_to_non_nullable
as String?,emergencyContactName: freezed == emergencyContactName ? _self.emergencyContactName : emergencyContactName // ignore: cast_nullable_to_non_nullable
as String?,emergencyContactPhone: freezed == emergencyContactPhone ? _self.emergencyContactPhone : emergencyContactPhone // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
