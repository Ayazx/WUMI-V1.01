// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'security_settings_provider.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$SecuritySettingsState {

/// Biometric app-unlock enabled (D-52).
 bool get biometricEnabled;/// Session mode = lock/log-out on app close (D-54). false = stay signed in.
 bool get sessionLockEnabled;/// Idle-timeout in minutes before re-lock (D-54).
 int get idleTimeoutMinutes;/// The chosen Vault unlock method (D-53). The lock is not toggleable.
 VaultUnlockMethod get vaultUnlockMethod;
/// Create a copy of SecuritySettingsState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SecuritySettingsStateCopyWith<SecuritySettingsState> get copyWith => _$SecuritySettingsStateCopyWithImpl<SecuritySettingsState>(this as SecuritySettingsState, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SecuritySettingsState&&(identical(other.biometricEnabled, biometricEnabled) || other.biometricEnabled == biometricEnabled)&&(identical(other.sessionLockEnabled, sessionLockEnabled) || other.sessionLockEnabled == sessionLockEnabled)&&(identical(other.idleTimeoutMinutes, idleTimeoutMinutes) || other.idleTimeoutMinutes == idleTimeoutMinutes)&&(identical(other.vaultUnlockMethod, vaultUnlockMethod) || other.vaultUnlockMethod == vaultUnlockMethod));
}


@override
int get hashCode => Object.hash(runtimeType,biometricEnabled,sessionLockEnabled,idleTimeoutMinutes,vaultUnlockMethod);

@override
String toString() {
  return 'SecuritySettingsState(biometricEnabled: $biometricEnabled, sessionLockEnabled: $sessionLockEnabled, idleTimeoutMinutes: $idleTimeoutMinutes, vaultUnlockMethod: $vaultUnlockMethod)';
}


}

/// @nodoc
abstract mixin class $SecuritySettingsStateCopyWith<$Res>  {
  factory $SecuritySettingsStateCopyWith(SecuritySettingsState value, $Res Function(SecuritySettingsState) _then) = _$SecuritySettingsStateCopyWithImpl;
@useResult
$Res call({
 bool biometricEnabled, bool sessionLockEnabled, int idleTimeoutMinutes, VaultUnlockMethod vaultUnlockMethod
});




}
/// @nodoc
class _$SecuritySettingsStateCopyWithImpl<$Res>
    implements $SecuritySettingsStateCopyWith<$Res> {
  _$SecuritySettingsStateCopyWithImpl(this._self, this._then);

  final SecuritySettingsState _self;
  final $Res Function(SecuritySettingsState) _then;

/// Create a copy of SecuritySettingsState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? biometricEnabled = null,Object? sessionLockEnabled = null,Object? idleTimeoutMinutes = null,Object? vaultUnlockMethod = null,}) {
  return _then(_self.copyWith(
biometricEnabled: null == biometricEnabled ? _self.biometricEnabled : biometricEnabled // ignore: cast_nullable_to_non_nullable
as bool,sessionLockEnabled: null == sessionLockEnabled ? _self.sessionLockEnabled : sessionLockEnabled // ignore: cast_nullable_to_non_nullable
as bool,idleTimeoutMinutes: null == idleTimeoutMinutes ? _self.idleTimeoutMinutes : idleTimeoutMinutes // ignore: cast_nullable_to_non_nullable
as int,vaultUnlockMethod: null == vaultUnlockMethod ? _self.vaultUnlockMethod : vaultUnlockMethod // ignore: cast_nullable_to_non_nullable
as VaultUnlockMethod,
  ));
}

}


/// Adds pattern-matching-related methods to [SecuritySettingsState].
extension SecuritySettingsStatePatterns on SecuritySettingsState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SecuritySettingsState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SecuritySettingsState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SecuritySettingsState value)  $default,){
final _that = this;
switch (_that) {
case _SecuritySettingsState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SecuritySettingsState value)?  $default,){
final _that = this;
switch (_that) {
case _SecuritySettingsState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( bool biometricEnabled,  bool sessionLockEnabled,  int idleTimeoutMinutes,  VaultUnlockMethod vaultUnlockMethod)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _SecuritySettingsState() when $default != null:
return $default(_that.biometricEnabled,_that.sessionLockEnabled,_that.idleTimeoutMinutes,_that.vaultUnlockMethod);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( bool biometricEnabled,  bool sessionLockEnabled,  int idleTimeoutMinutes,  VaultUnlockMethod vaultUnlockMethod)  $default,) {final _that = this;
switch (_that) {
case _SecuritySettingsState():
return $default(_that.biometricEnabled,_that.sessionLockEnabled,_that.idleTimeoutMinutes,_that.vaultUnlockMethod);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( bool biometricEnabled,  bool sessionLockEnabled,  int idleTimeoutMinutes,  VaultUnlockMethod vaultUnlockMethod)?  $default,) {final _that = this;
switch (_that) {
case _SecuritySettingsState() when $default != null:
return $default(_that.biometricEnabled,_that.sessionLockEnabled,_that.idleTimeoutMinutes,_that.vaultUnlockMethod);case _:
  return null;

}
}

}

/// @nodoc


class _SecuritySettingsState implements SecuritySettingsState {
  const _SecuritySettingsState({this.biometricEnabled = false, this.sessionLockEnabled = false, this.idleTimeoutMinutes = kDefaultIdleTimeoutMinutes, this.vaultUnlockMethod = VaultUnlockMethod.biometric});
  

/// Biometric app-unlock enabled (D-52).
@override@JsonKey() final  bool biometricEnabled;
/// Session mode = lock/log-out on app close (D-54). false = stay signed in.
@override@JsonKey() final  bool sessionLockEnabled;
/// Idle-timeout in minutes before re-lock (D-54).
@override@JsonKey() final  int idleTimeoutMinutes;
/// The chosen Vault unlock method (D-53). The lock is not toggleable.
@override@JsonKey() final  VaultUnlockMethod vaultUnlockMethod;

/// Create a copy of SecuritySettingsState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SecuritySettingsStateCopyWith<_SecuritySettingsState> get copyWith => __$SecuritySettingsStateCopyWithImpl<_SecuritySettingsState>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _SecuritySettingsState&&(identical(other.biometricEnabled, biometricEnabled) || other.biometricEnabled == biometricEnabled)&&(identical(other.sessionLockEnabled, sessionLockEnabled) || other.sessionLockEnabled == sessionLockEnabled)&&(identical(other.idleTimeoutMinutes, idleTimeoutMinutes) || other.idleTimeoutMinutes == idleTimeoutMinutes)&&(identical(other.vaultUnlockMethod, vaultUnlockMethod) || other.vaultUnlockMethod == vaultUnlockMethod));
}


@override
int get hashCode => Object.hash(runtimeType,biometricEnabled,sessionLockEnabled,idleTimeoutMinutes,vaultUnlockMethod);

@override
String toString() {
  return 'SecuritySettingsState(biometricEnabled: $biometricEnabled, sessionLockEnabled: $sessionLockEnabled, idleTimeoutMinutes: $idleTimeoutMinutes, vaultUnlockMethod: $vaultUnlockMethod)';
}


}

/// @nodoc
abstract mixin class _$SecuritySettingsStateCopyWith<$Res> implements $SecuritySettingsStateCopyWith<$Res> {
  factory _$SecuritySettingsStateCopyWith(_SecuritySettingsState value, $Res Function(_SecuritySettingsState) _then) = __$SecuritySettingsStateCopyWithImpl;
@override @useResult
$Res call({
 bool biometricEnabled, bool sessionLockEnabled, int idleTimeoutMinutes, VaultUnlockMethod vaultUnlockMethod
});




}
/// @nodoc
class __$SecuritySettingsStateCopyWithImpl<$Res>
    implements _$SecuritySettingsStateCopyWith<$Res> {
  __$SecuritySettingsStateCopyWithImpl(this._self, this._then);

  final _SecuritySettingsState _self;
  final $Res Function(_SecuritySettingsState) _then;

/// Create a copy of SecuritySettingsState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? biometricEnabled = null,Object? sessionLockEnabled = null,Object? idleTimeoutMinutes = null,Object? vaultUnlockMethod = null,}) {
  return _then(_SecuritySettingsState(
biometricEnabled: null == biometricEnabled ? _self.biometricEnabled : biometricEnabled // ignore: cast_nullable_to_non_nullable
as bool,sessionLockEnabled: null == sessionLockEnabled ? _self.sessionLockEnabled : sessionLockEnabled // ignore: cast_nullable_to_non_nullable
as bool,idleTimeoutMinutes: null == idleTimeoutMinutes ? _self.idleTimeoutMinutes : idleTimeoutMinutes // ignore: cast_nullable_to_non_nullable
as int,vaultUnlockMethod: null == vaultUnlockMethod ? _self.vaultUnlockMethod : vaultUnlockMethod // ignore: cast_nullable_to_non_nullable
as VaultUnlockMethod,
  ));
}


}

// dart format on
