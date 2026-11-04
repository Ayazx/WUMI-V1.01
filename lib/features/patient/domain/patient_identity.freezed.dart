// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'patient_identity.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PatientIdentifier {

 PatientIdentifierType get type;/// The FHIR identifier system URI (e.g. the NADRA CNIC system for `cnic`).
 String get system;/// A caller-supplied display string (masked or fully decrypted, per the caller's audited
/// read path) — never the raw ciphertext/blind-index bytes.
 String get displayValue;
/// Create a copy of PatientIdentifier
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PatientIdentifierCopyWith<PatientIdentifier> get copyWith => _$PatientIdentifierCopyWithImpl<PatientIdentifier>(this as PatientIdentifier, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PatientIdentifier&&(identical(other.type, type) || other.type == type)&&(identical(other.system, system) || other.system == system)&&(identical(other.displayValue, displayValue) || other.displayValue == displayValue));
}


@override
int get hashCode => Object.hash(runtimeType,type,system,displayValue);

@override
String toString() {
  return 'PatientIdentifier(type: $type, system: $system, displayValue: $displayValue)';
}


}

/// @nodoc
abstract mixin class $PatientIdentifierCopyWith<$Res>  {
  factory $PatientIdentifierCopyWith(PatientIdentifier value, $Res Function(PatientIdentifier) _then) = _$PatientIdentifierCopyWithImpl;
@useResult
$Res call({
 PatientIdentifierType type, String system, String displayValue
});




}
/// @nodoc
class _$PatientIdentifierCopyWithImpl<$Res>
    implements $PatientIdentifierCopyWith<$Res> {
  _$PatientIdentifierCopyWithImpl(this._self, this._then);

  final PatientIdentifier _self;
  final $Res Function(PatientIdentifier) _then;

/// Create a copy of PatientIdentifier
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? type = null,Object? system = null,Object? displayValue = null,}) {
  return _then(_self.copyWith(
type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as PatientIdentifierType,system: null == system ? _self.system : system // ignore: cast_nullable_to_non_nullable
as String,displayValue: null == displayValue ? _self.displayValue : displayValue // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [PatientIdentifier].
extension PatientIdentifierPatterns on PatientIdentifier {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PatientIdentifier value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PatientIdentifier() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PatientIdentifier value)  $default,){
final _that = this;
switch (_that) {
case _PatientIdentifier():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PatientIdentifier value)?  $default,){
final _that = this;
switch (_that) {
case _PatientIdentifier() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( PatientIdentifierType type,  String system,  String displayValue)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PatientIdentifier() when $default != null:
return $default(_that.type,_that.system,_that.displayValue);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( PatientIdentifierType type,  String system,  String displayValue)  $default,) {final _that = this;
switch (_that) {
case _PatientIdentifier():
return $default(_that.type,_that.system,_that.displayValue);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( PatientIdentifierType type,  String system,  String displayValue)?  $default,) {final _that = this;
switch (_that) {
case _PatientIdentifier() when $default != null:
return $default(_that.type,_that.system,_that.displayValue);case _:
  return null;

}
}

}

/// @nodoc


class _PatientIdentifier implements PatientIdentifier {
  const _PatientIdentifier({required this.type, required this.system, required this.displayValue});
  

@override final  PatientIdentifierType type;
/// The FHIR identifier system URI (e.g. the NADRA CNIC system for `cnic`).
@override final  String system;
/// A caller-supplied display string (masked or fully decrypted, per the caller's audited
/// read path) — never the raw ciphertext/blind-index bytes.
@override final  String displayValue;

/// Create a copy of PatientIdentifier
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PatientIdentifierCopyWith<_PatientIdentifier> get copyWith => __$PatientIdentifierCopyWithImpl<_PatientIdentifier>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PatientIdentifier&&(identical(other.type, type) || other.type == type)&&(identical(other.system, system) || other.system == system)&&(identical(other.displayValue, displayValue) || other.displayValue == displayValue));
}


@override
int get hashCode => Object.hash(runtimeType,type,system,displayValue);

@override
String toString() {
  return 'PatientIdentifier(type: $type, system: $system, displayValue: $displayValue)';
}


}

/// @nodoc
abstract mixin class _$PatientIdentifierCopyWith<$Res> implements $PatientIdentifierCopyWith<$Res> {
  factory _$PatientIdentifierCopyWith(_PatientIdentifier value, $Res Function(_PatientIdentifier) _then) = __$PatientIdentifierCopyWithImpl;
@override @useResult
$Res call({
 PatientIdentifierType type, String system, String displayValue
});




}
/// @nodoc
class __$PatientIdentifierCopyWithImpl<$Res>
    implements _$PatientIdentifierCopyWith<$Res> {
  __$PatientIdentifierCopyWithImpl(this._self, this._then);

  final _PatientIdentifier _self;
  final $Res Function(_PatientIdentifier) _then;

/// Create a copy of PatientIdentifier
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? type = null,Object? system = null,Object? displayValue = null,}) {
  return _then(_PatientIdentifier(
type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as PatientIdentifierType,system: null == system ? _self.system : system // ignore: cast_nullable_to_non_nullable
as String,displayValue: null == displayValue ? _self.displayValue : displayValue // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$PatientIdentity {

/// `public.patients.id` (UUID).
 String get id;/// The Wumi Health App ID (D2-03), formatted `WMH-XXXXXXXX`.
 String get appId;/// The opaque, rotatable QR health-card token (D2-04) — never parsed/derived from [appId].
 String get cardToken;/// The zero-or-more identifiers this patient currently holds (CNIC/B-Form/Passport).
 List<PatientIdentifier> get identifiers; String? get givenName; String? get familyName; String? get gender; DateTime? get birthDate;
/// Create a copy of PatientIdentity
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PatientIdentityCopyWith<PatientIdentity> get copyWith => _$PatientIdentityCopyWithImpl<PatientIdentity>(this as PatientIdentity, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PatientIdentity&&(identical(other.id, id) || other.id == id)&&(identical(other.appId, appId) || other.appId == appId)&&(identical(other.cardToken, cardToken) || other.cardToken == cardToken)&&const DeepCollectionEquality().equals(other.identifiers, identifiers)&&(identical(other.givenName, givenName) || other.givenName == givenName)&&(identical(other.familyName, familyName) || other.familyName == familyName)&&(identical(other.gender, gender) || other.gender == gender)&&(identical(other.birthDate, birthDate) || other.birthDate == birthDate));
}


@override
int get hashCode => Object.hash(runtimeType,id,appId,cardToken,const DeepCollectionEquality().hash(identifiers),givenName,familyName,gender,birthDate);

@override
String toString() {
  return 'PatientIdentity(id: $id, appId: $appId, cardToken: $cardToken, identifiers: $identifiers, givenName: $givenName, familyName: $familyName, gender: $gender, birthDate: $birthDate)';
}


}

/// @nodoc
abstract mixin class $PatientIdentityCopyWith<$Res>  {
  factory $PatientIdentityCopyWith(PatientIdentity value, $Res Function(PatientIdentity) _then) = _$PatientIdentityCopyWithImpl;
@useResult
$Res call({
 String id, String appId, String cardToken, List<PatientIdentifier> identifiers, String? givenName, String? familyName, String? gender, DateTime? birthDate
});




}
/// @nodoc
class _$PatientIdentityCopyWithImpl<$Res>
    implements $PatientIdentityCopyWith<$Res> {
  _$PatientIdentityCopyWithImpl(this._self, this._then);

  final PatientIdentity _self;
  final $Res Function(PatientIdentity) _then;

/// Create a copy of PatientIdentity
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? appId = null,Object? cardToken = null,Object? identifiers = null,Object? givenName = freezed,Object? familyName = freezed,Object? gender = freezed,Object? birthDate = freezed,}) {
  return _then(_self.copyWith(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,appId: null == appId ? _self.appId : appId // ignore: cast_nullable_to_non_nullable
as String,cardToken: null == cardToken ? _self.cardToken : cardToken // ignore: cast_nullable_to_non_nullable
as String,identifiers: null == identifiers ? _self.identifiers : identifiers // ignore: cast_nullable_to_non_nullable
as List<PatientIdentifier>,givenName: freezed == givenName ? _self.givenName : givenName // ignore: cast_nullable_to_non_nullable
as String?,familyName: freezed == familyName ? _self.familyName : familyName // ignore: cast_nullable_to_non_nullable
as String?,gender: freezed == gender ? _self.gender : gender // ignore: cast_nullable_to_non_nullable
as String?,birthDate: freezed == birthDate ? _self.birthDate : birthDate // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

}


/// Adds pattern-matching-related methods to [PatientIdentity].
extension PatientIdentityPatterns on PatientIdentity {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PatientIdentity value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PatientIdentity() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PatientIdentity value)  $default,){
final _that = this;
switch (_that) {
case _PatientIdentity():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PatientIdentity value)?  $default,){
final _that = this;
switch (_that) {
case _PatientIdentity() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String appId,  String cardToken,  List<PatientIdentifier> identifiers,  String? givenName,  String? familyName,  String? gender,  DateTime? birthDate)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PatientIdentity() when $default != null:
return $default(_that.id,_that.appId,_that.cardToken,_that.identifiers,_that.givenName,_that.familyName,_that.gender,_that.birthDate);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String appId,  String cardToken,  List<PatientIdentifier> identifiers,  String? givenName,  String? familyName,  String? gender,  DateTime? birthDate)  $default,) {final _that = this;
switch (_that) {
case _PatientIdentity():
return $default(_that.id,_that.appId,_that.cardToken,_that.identifiers,_that.givenName,_that.familyName,_that.gender,_that.birthDate);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String appId,  String cardToken,  List<PatientIdentifier> identifiers,  String? givenName,  String? familyName,  String? gender,  DateTime? birthDate)?  $default,) {final _that = this;
switch (_that) {
case _PatientIdentity() when $default != null:
return $default(_that.id,_that.appId,_that.cardToken,_that.identifiers,_that.givenName,_that.familyName,_that.gender,_that.birthDate);case _:
  return null;

}
}

}

/// @nodoc


class _PatientIdentity implements PatientIdentity {
  const _PatientIdentity({required this.id, required this.appId, required this.cardToken, required final  List<PatientIdentifier> identifiers, this.givenName, this.familyName, this.gender, this.birthDate}): _identifiers = identifiers;
  

/// `public.patients.id` (UUID).
@override final  String id;
/// The Wumi Health App ID (D2-03), formatted `WMH-XXXXXXXX`.
@override final  String appId;
/// The opaque, rotatable QR health-card token (D2-04) — never parsed/derived from [appId].
@override final  String cardToken;
/// The zero-or-more identifiers this patient currently holds (CNIC/B-Form/Passport).
 final  List<PatientIdentifier> _identifiers;
/// The zero-or-more identifiers this patient currently holds (CNIC/B-Form/Passport).
@override List<PatientIdentifier> get identifiers {
  if (_identifiers is EqualUnmodifiableListView) return _identifiers;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_identifiers);
}

@override final  String? givenName;
@override final  String? familyName;
@override final  String? gender;
@override final  DateTime? birthDate;

/// Create a copy of PatientIdentity
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PatientIdentityCopyWith<_PatientIdentity> get copyWith => __$PatientIdentityCopyWithImpl<_PatientIdentity>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PatientIdentity&&(identical(other.id, id) || other.id == id)&&(identical(other.appId, appId) || other.appId == appId)&&(identical(other.cardToken, cardToken) || other.cardToken == cardToken)&&const DeepCollectionEquality().equals(other._identifiers, _identifiers)&&(identical(other.givenName, givenName) || other.givenName == givenName)&&(identical(other.familyName, familyName) || other.familyName == familyName)&&(identical(other.gender, gender) || other.gender == gender)&&(identical(other.birthDate, birthDate) || other.birthDate == birthDate));
}


@override
int get hashCode => Object.hash(runtimeType,id,appId,cardToken,const DeepCollectionEquality().hash(_identifiers),givenName,familyName,gender,birthDate);

@override
String toString() {
  return 'PatientIdentity(id: $id, appId: $appId, cardToken: $cardToken, identifiers: $identifiers, givenName: $givenName, familyName: $familyName, gender: $gender, birthDate: $birthDate)';
}


}

/// @nodoc
abstract mixin class _$PatientIdentityCopyWith<$Res> implements $PatientIdentityCopyWith<$Res> {
  factory _$PatientIdentityCopyWith(_PatientIdentity value, $Res Function(_PatientIdentity) _then) = __$PatientIdentityCopyWithImpl;
@override @useResult
$Res call({
 String id, String appId, String cardToken, List<PatientIdentifier> identifiers, String? givenName, String? familyName, String? gender, DateTime? birthDate
});




}
/// @nodoc
class __$PatientIdentityCopyWithImpl<$Res>
    implements _$PatientIdentityCopyWith<$Res> {
  __$PatientIdentityCopyWithImpl(this._self, this._then);

  final _PatientIdentity _self;
  final $Res Function(_PatientIdentity) _then;

/// Create a copy of PatientIdentity
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? appId = null,Object? cardToken = null,Object? identifiers = null,Object? givenName = freezed,Object? familyName = freezed,Object? gender = freezed,Object? birthDate = freezed,}) {
  return _then(_PatientIdentity(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,appId: null == appId ? _self.appId : appId // ignore: cast_nullable_to_non_nullable
as String,cardToken: null == cardToken ? _self.cardToken : cardToken // ignore: cast_nullable_to_non_nullable
as String,identifiers: null == identifiers ? _self._identifiers : identifiers // ignore: cast_nullable_to_non_nullable
as List<PatientIdentifier>,givenName: freezed == givenName ? _self.givenName : givenName // ignore: cast_nullable_to_non_nullable
as String?,familyName: freezed == familyName ? _self.familyName : familyName // ignore: cast_nullable_to_non_nullable
as String?,gender: freezed == gender ? _self.gender : gender // ignore: cast_nullable_to_non_nullable
as String?,birthDate: freezed == birthDate ? _self.birthDate : birthDate // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}


}

// dart format on
