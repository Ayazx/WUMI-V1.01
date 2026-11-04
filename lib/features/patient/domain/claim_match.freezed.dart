// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'claim_match.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ClaimMatch {

 String get patientId; String? get givenNameInitial; String? get familyNameInitial; int? get birthYear; String? get cnicMasked;
/// Create a copy of ClaimMatch
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ClaimMatchCopyWith<ClaimMatch> get copyWith => _$ClaimMatchCopyWithImpl<ClaimMatch>(this as ClaimMatch, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClaimMatch&&(identical(other.patientId, patientId) || other.patientId == patientId)&&(identical(other.givenNameInitial, givenNameInitial) || other.givenNameInitial == givenNameInitial)&&(identical(other.familyNameInitial, familyNameInitial) || other.familyNameInitial == familyNameInitial)&&(identical(other.birthYear, birthYear) || other.birthYear == birthYear)&&(identical(other.cnicMasked, cnicMasked) || other.cnicMasked == cnicMasked));
}


@override
int get hashCode => Object.hash(runtimeType,patientId,givenNameInitial,familyNameInitial,birthYear,cnicMasked);

@override
String toString() {
  return 'ClaimMatch(patientId: $patientId, givenNameInitial: $givenNameInitial, familyNameInitial: $familyNameInitial, birthYear: $birthYear, cnicMasked: $cnicMasked)';
}


}

/// @nodoc
abstract mixin class $ClaimMatchCopyWith<$Res>  {
  factory $ClaimMatchCopyWith(ClaimMatch value, $Res Function(ClaimMatch) _then) = _$ClaimMatchCopyWithImpl;
@useResult
$Res call({
 String patientId, String? givenNameInitial, String? familyNameInitial, int? birthYear, String? cnicMasked
});




}
/// @nodoc
class _$ClaimMatchCopyWithImpl<$Res>
    implements $ClaimMatchCopyWith<$Res> {
  _$ClaimMatchCopyWithImpl(this._self, this._then);

  final ClaimMatch _self;
  final $Res Function(ClaimMatch) _then;

/// Create a copy of ClaimMatch
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? patientId = null,Object? givenNameInitial = freezed,Object? familyNameInitial = freezed,Object? birthYear = freezed,Object? cnicMasked = freezed,}) {
  return _then(_self.copyWith(
patientId: null == patientId ? _self.patientId : patientId // ignore: cast_nullable_to_non_nullable
as String,givenNameInitial: freezed == givenNameInitial ? _self.givenNameInitial : givenNameInitial // ignore: cast_nullable_to_non_nullable
as String?,familyNameInitial: freezed == familyNameInitial ? _self.familyNameInitial : familyNameInitial // ignore: cast_nullable_to_non_nullable
as String?,birthYear: freezed == birthYear ? _self.birthYear : birthYear // ignore: cast_nullable_to_non_nullable
as int?,cnicMasked: freezed == cnicMasked ? _self.cnicMasked : cnicMasked // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [ClaimMatch].
extension ClaimMatchPatterns on ClaimMatch {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ClaimMatch value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ClaimMatch() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ClaimMatch value)  $default,){
final _that = this;
switch (_that) {
case _ClaimMatch():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ClaimMatch value)?  $default,){
final _that = this;
switch (_that) {
case _ClaimMatch() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String patientId,  String? givenNameInitial,  String? familyNameInitial,  int? birthYear,  String? cnicMasked)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ClaimMatch() when $default != null:
return $default(_that.patientId,_that.givenNameInitial,_that.familyNameInitial,_that.birthYear,_that.cnicMasked);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String patientId,  String? givenNameInitial,  String? familyNameInitial,  int? birthYear,  String? cnicMasked)  $default,) {final _that = this;
switch (_that) {
case _ClaimMatch():
return $default(_that.patientId,_that.givenNameInitial,_that.familyNameInitial,_that.birthYear,_that.cnicMasked);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String patientId,  String? givenNameInitial,  String? familyNameInitial,  int? birthYear,  String? cnicMasked)?  $default,) {final _that = this;
switch (_that) {
case _ClaimMatch() when $default != null:
return $default(_that.patientId,_that.givenNameInitial,_that.familyNameInitial,_that.birthYear,_that.cnicMasked);case _:
  return null;

}
}

}

/// @nodoc


class _ClaimMatch implements ClaimMatch {
  const _ClaimMatch({required this.patientId, this.givenNameInitial, this.familyNameInitial, this.birthYear, this.cnicMasked});
  

@override final  String patientId;
@override final  String? givenNameInitial;
@override final  String? familyNameInitial;
@override final  int? birthYear;
@override final  String? cnicMasked;

/// Create a copy of ClaimMatch
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ClaimMatchCopyWith<_ClaimMatch> get copyWith => __$ClaimMatchCopyWithImpl<_ClaimMatch>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _ClaimMatch&&(identical(other.patientId, patientId) || other.patientId == patientId)&&(identical(other.givenNameInitial, givenNameInitial) || other.givenNameInitial == givenNameInitial)&&(identical(other.familyNameInitial, familyNameInitial) || other.familyNameInitial == familyNameInitial)&&(identical(other.birthYear, birthYear) || other.birthYear == birthYear)&&(identical(other.cnicMasked, cnicMasked) || other.cnicMasked == cnicMasked));
}


@override
int get hashCode => Object.hash(runtimeType,patientId,givenNameInitial,familyNameInitial,birthYear,cnicMasked);

@override
String toString() {
  return 'ClaimMatch(patientId: $patientId, givenNameInitial: $givenNameInitial, familyNameInitial: $familyNameInitial, birthYear: $birthYear, cnicMasked: $cnicMasked)';
}


}

/// @nodoc
abstract mixin class _$ClaimMatchCopyWith<$Res> implements $ClaimMatchCopyWith<$Res> {
  factory _$ClaimMatchCopyWith(_ClaimMatch value, $Res Function(_ClaimMatch) _then) = __$ClaimMatchCopyWithImpl;
@override @useResult
$Res call({
 String patientId, String? givenNameInitial, String? familyNameInitial, int? birthYear, String? cnicMasked
});




}
/// @nodoc
class __$ClaimMatchCopyWithImpl<$Res>
    implements _$ClaimMatchCopyWith<$Res> {
  __$ClaimMatchCopyWithImpl(this._self, this._then);

  final _ClaimMatch _self;
  final $Res Function(_ClaimMatch) _then;

/// Create a copy of ClaimMatch
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? patientId = null,Object? givenNameInitial = freezed,Object? familyNameInitial = freezed,Object? birthYear = freezed,Object? cnicMasked = freezed,}) {
  return _then(_ClaimMatch(
patientId: null == patientId ? _self.patientId : patientId // ignore: cast_nullable_to_non_nullable
as String,givenNameInitial: freezed == givenNameInitial ? _self.givenNameInitial : givenNameInitial // ignore: cast_nullable_to_non_nullable
as String?,familyNameInitial: freezed == familyNameInitial ? _self.familyNameInitial : familyNameInitial // ignore: cast_nullable_to_non_nullable
as String?,birthYear: freezed == birthYear ? _self.birthYear : birthYear // ignore: cast_nullable_to_non_nullable
as int?,cnicMasked: freezed == cnicMasked ? _self.cnicMasked : cnicMasked // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
