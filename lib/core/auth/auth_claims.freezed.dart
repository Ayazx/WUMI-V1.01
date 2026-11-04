// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'auth_claims.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$AppClaims {

/// Coarse role from `app_metadata.role`. Empty string when absent.
 String get role;/// `app_metadata.perm_version`. 0 when absent.
 int get permVersion;/// `app_metadata.status` (`active` | `pending`). Defaults to `active`.
 String get status;
/// Create a copy of AppClaims
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppClaimsCopyWith<AppClaims> get copyWith => _$AppClaimsCopyWithImpl<AppClaims>(this as AppClaims, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppClaims&&(identical(other.role, role) || other.role == role)&&(identical(other.permVersion, permVersion) || other.permVersion == permVersion)&&(identical(other.status, status) || other.status == status));
}


@override
int get hashCode => Object.hash(runtimeType,role,permVersion,status);

@override
String toString() {
  return 'AppClaims(role: $role, permVersion: $permVersion, status: $status)';
}


}

/// @nodoc
abstract mixin class $AppClaimsCopyWith<$Res>  {
  factory $AppClaimsCopyWith(AppClaims value, $Res Function(AppClaims) _then) = _$AppClaimsCopyWithImpl;
@useResult
$Res call({
 String role, int permVersion, String status
});




}
/// @nodoc
class _$AppClaimsCopyWithImpl<$Res>
    implements $AppClaimsCopyWith<$Res> {
  _$AppClaimsCopyWithImpl(this._self, this._then);

  final AppClaims _self;
  final $Res Function(AppClaims) _then;

/// Create a copy of AppClaims
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? role = null,Object? permVersion = null,Object? status = null,}) {
  return _then(_self.copyWith(
role: null == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as String,permVersion: null == permVersion ? _self.permVersion : permVersion // ignore: cast_nullable_to_non_nullable
as int,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [AppClaims].
extension AppClaimsPatterns on AppClaims {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppClaims value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppClaims() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppClaims value)  $default,){
final _that = this;
switch (_that) {
case _AppClaims():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppClaims value)?  $default,){
final _that = this;
switch (_that) {
case _AppClaims() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String role,  int permVersion,  String status)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppClaims() when $default != null:
return $default(_that.role,_that.permVersion,_that.status);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String role,  int permVersion,  String status)  $default,) {final _that = this;
switch (_that) {
case _AppClaims():
return $default(_that.role,_that.permVersion,_that.status);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String role,  int permVersion,  String status)?  $default,) {final _that = this;
switch (_that) {
case _AppClaims() when $default != null:
return $default(_that.role,_that.permVersion,_that.status);case _:
  return null;

}
}

}

/// @nodoc


class _AppClaims extends AppClaims {
  const _AppClaims({required this.role, required this.permVersion, required this.status}): super._();
  

/// Coarse role from `app_metadata.role`. Empty string when absent.
@override final  String role;
/// `app_metadata.perm_version`. 0 when absent.
@override final  int permVersion;
/// `app_metadata.status` (`active` | `pending`). Defaults to `active`.
@override final  String status;

/// Create a copy of AppClaims
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppClaimsCopyWith<_AppClaims> get copyWith => __$AppClaimsCopyWithImpl<_AppClaims>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppClaims&&(identical(other.role, role) || other.role == role)&&(identical(other.permVersion, permVersion) || other.permVersion == permVersion)&&(identical(other.status, status) || other.status == status));
}


@override
int get hashCode => Object.hash(runtimeType,role,permVersion,status);

@override
String toString() {
  return 'AppClaims(role: $role, permVersion: $permVersion, status: $status)';
}


}

/// @nodoc
abstract mixin class _$AppClaimsCopyWith<$Res> implements $AppClaimsCopyWith<$Res> {
  factory _$AppClaimsCopyWith(_AppClaims value, $Res Function(_AppClaims) _then) = __$AppClaimsCopyWithImpl;
@override @useResult
$Res call({
 String role, int permVersion, String status
});




}
/// @nodoc
class __$AppClaimsCopyWithImpl<$Res>
    implements _$AppClaimsCopyWith<$Res> {
  __$AppClaimsCopyWithImpl(this._self, this._then);

  final _AppClaims _self;
  final $Res Function(_AppClaims) _then;

/// Create a copy of AppClaims
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? role = null,Object? permVersion = null,Object? status = null,}) {
  return _then(_AppClaims(
role: null == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as String,permVersion: null == permVersion ? _self.permVersion : permVersion // ignore: cast_nullable_to_non_nullable
as int,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
