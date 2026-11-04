// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'app_user.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$AppUser {

/// Supabase `auth.users.id` (UUID).
 String get id;/// Verified login email.
 String get email;/// Coarse role from the JWT claim (used only for shell routing).
 String get role;/// Account status: `active` | `pending` (drives the awaiting-approval gate).
 String get status;/// Cosmetic permission version from the JWT (drives the D-38 staleness check).
 int get permVersion;/// Computed: whether this role MUST complete MFA (the 8 staff roles).
 bool get requiresMfa;/// Whether the current session has already satisfied MFA (AAL2).
///
/// Set from the live Supabase MFA assurance level by the caller; defaults to
/// false. The GoRouter redirect sends `requiresMfa && !hasMfaVerified` users
/// to the MFA challenge screen.
 bool get hasMfaVerified;
/// Create a copy of AppUser
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AppUserCopyWith<AppUser> get copyWith => _$AppUserCopyWithImpl<AppUser>(this as AppUser, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AppUser&&(identical(other.id, id) || other.id == id)&&(identical(other.email, email) || other.email == email)&&(identical(other.role, role) || other.role == role)&&(identical(other.status, status) || other.status == status)&&(identical(other.permVersion, permVersion) || other.permVersion == permVersion)&&(identical(other.requiresMfa, requiresMfa) || other.requiresMfa == requiresMfa)&&(identical(other.hasMfaVerified, hasMfaVerified) || other.hasMfaVerified == hasMfaVerified));
}


@override
int get hashCode => Object.hash(runtimeType,id,email,role,status,permVersion,requiresMfa,hasMfaVerified);

@override
String toString() {
  return 'AppUser(id: $id, email: $email, role: $role, status: $status, permVersion: $permVersion, requiresMfa: $requiresMfa, hasMfaVerified: $hasMfaVerified)';
}


}

/// @nodoc
abstract mixin class $AppUserCopyWith<$Res>  {
  factory $AppUserCopyWith(AppUser value, $Res Function(AppUser) _then) = _$AppUserCopyWithImpl;
@useResult
$Res call({
 String id, String email, String role, String status, int permVersion, bool requiresMfa, bool hasMfaVerified
});




}
/// @nodoc
class _$AppUserCopyWithImpl<$Res>
    implements $AppUserCopyWith<$Res> {
  _$AppUserCopyWithImpl(this._self, this._then);

  final AppUser _self;
  final $Res Function(AppUser) _then;

/// Create a copy of AppUser
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? email = null,Object? role = null,Object? status = null,Object? permVersion = null,Object? requiresMfa = null,Object? hasMfaVerified = null,}) {
  return _then(_self.copyWith(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,email: null == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String,role: null == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as String,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String,permVersion: null == permVersion ? _self.permVersion : permVersion // ignore: cast_nullable_to_non_nullable
as int,requiresMfa: null == requiresMfa ? _self.requiresMfa : requiresMfa // ignore: cast_nullable_to_non_nullable
as bool,hasMfaVerified: null == hasMfaVerified ? _self.hasMfaVerified : hasMfaVerified // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [AppUser].
extension AppUserPatterns on AppUser {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AppUser value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AppUser() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AppUser value)  $default,){
final _that = this;
switch (_that) {
case _AppUser():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AppUser value)?  $default,){
final _that = this;
switch (_that) {
case _AppUser() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String email,  String role,  String status,  int permVersion,  bool requiresMfa,  bool hasMfaVerified)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AppUser() when $default != null:
return $default(_that.id,_that.email,_that.role,_that.status,_that.permVersion,_that.requiresMfa,_that.hasMfaVerified);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String email,  String role,  String status,  int permVersion,  bool requiresMfa,  bool hasMfaVerified)  $default,) {final _that = this;
switch (_that) {
case _AppUser():
return $default(_that.id,_that.email,_that.role,_that.status,_that.permVersion,_that.requiresMfa,_that.hasMfaVerified);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String email,  String role,  String status,  int permVersion,  bool requiresMfa,  bool hasMfaVerified)?  $default,) {final _that = this;
switch (_that) {
case _AppUser() when $default != null:
return $default(_that.id,_that.email,_that.role,_that.status,_that.permVersion,_that.requiresMfa,_that.hasMfaVerified);case _:
  return null;

}
}

}

/// @nodoc


class _AppUser extends AppUser {
  const _AppUser({required this.id, required this.email, required this.role, required this.status, required this.permVersion, required this.requiresMfa, required this.hasMfaVerified}): super._();
  

/// Supabase `auth.users.id` (UUID).
@override final  String id;
/// Verified login email.
@override final  String email;
/// Coarse role from the JWT claim (used only for shell routing).
@override final  String role;
/// Account status: `active` | `pending` (drives the awaiting-approval gate).
@override final  String status;
/// Cosmetic permission version from the JWT (drives the D-38 staleness check).
@override final  int permVersion;
/// Computed: whether this role MUST complete MFA (the 8 staff roles).
@override final  bool requiresMfa;
/// Whether the current session has already satisfied MFA (AAL2).
///
/// Set from the live Supabase MFA assurance level by the caller; defaults to
/// false. The GoRouter redirect sends `requiresMfa && !hasMfaVerified` users
/// to the MFA challenge screen.
@override final  bool hasMfaVerified;

/// Create a copy of AppUser
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AppUserCopyWith<_AppUser> get copyWith => __$AppUserCopyWithImpl<_AppUser>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _AppUser&&(identical(other.id, id) || other.id == id)&&(identical(other.email, email) || other.email == email)&&(identical(other.role, role) || other.role == role)&&(identical(other.status, status) || other.status == status)&&(identical(other.permVersion, permVersion) || other.permVersion == permVersion)&&(identical(other.requiresMfa, requiresMfa) || other.requiresMfa == requiresMfa)&&(identical(other.hasMfaVerified, hasMfaVerified) || other.hasMfaVerified == hasMfaVerified));
}


@override
int get hashCode => Object.hash(runtimeType,id,email,role,status,permVersion,requiresMfa,hasMfaVerified);

@override
String toString() {
  return 'AppUser(id: $id, email: $email, role: $role, status: $status, permVersion: $permVersion, requiresMfa: $requiresMfa, hasMfaVerified: $hasMfaVerified)';
}


}

/// @nodoc
abstract mixin class _$AppUserCopyWith<$Res> implements $AppUserCopyWith<$Res> {
  factory _$AppUserCopyWith(_AppUser value, $Res Function(_AppUser) _then) = __$AppUserCopyWithImpl;
@override @useResult
$Res call({
 String id, String email, String role, String status, int permVersion, bool requiresMfa, bool hasMfaVerified
});




}
/// @nodoc
class __$AppUserCopyWithImpl<$Res>
    implements _$AppUserCopyWith<$Res> {
  __$AppUserCopyWithImpl(this._self, this._then);

  final _AppUser _self;
  final $Res Function(_AppUser) _then;

/// Create a copy of AppUser
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? email = null,Object? role = null,Object? status = null,Object? permVersion = null,Object? requiresMfa = null,Object? hasMfaVerified = null,}) {
  return _then(_AppUser(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,email: null == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String,role: null == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as String,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String,permVersion: null == permVersion ? _self.permVersion : permVersion // ignore: cast_nullable_to_non_nullable
as int,requiresMfa: null == requiresMfa ? _self.requiresMfa : requiresMfa // ignore: cast_nullable_to_non_nullable
as bool,hasMfaVerified: null == hasMfaVerified ? _self.hasMfaVerified : hasMfaVerified // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
