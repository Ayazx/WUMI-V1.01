// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'biometric_provider.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$BiometricState {

/// Whether the app is currently locked behind the biometric gate.
 bool get isLocked;/// GUARD: an `authenticate()` call is in flight. Prevents re-entrant unlock
/// calls from the router / lifecycle listener.
 bool get isUnlocking;/// Cumulative hardware-failure count this lock session. 3 → sign-out.
 int get failCount;/// Whether the device can do biometrics at all (resolved in `build()`).
 bool get isAvailable;
/// Create a copy of BiometricState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BiometricStateCopyWith<BiometricState> get copyWith => _$BiometricStateCopyWithImpl<BiometricState>(this as BiometricState, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BiometricState&&(identical(other.isLocked, isLocked) || other.isLocked == isLocked)&&(identical(other.isUnlocking, isUnlocking) || other.isUnlocking == isUnlocking)&&(identical(other.failCount, failCount) || other.failCount == failCount)&&(identical(other.isAvailable, isAvailable) || other.isAvailable == isAvailable));
}


@override
int get hashCode => Object.hash(runtimeType,isLocked,isUnlocking,failCount,isAvailable);

@override
String toString() {
  return 'BiometricState(isLocked: $isLocked, isUnlocking: $isUnlocking, failCount: $failCount, isAvailable: $isAvailable)';
}


}

/// @nodoc
abstract mixin class $BiometricStateCopyWith<$Res>  {
  factory $BiometricStateCopyWith(BiometricState value, $Res Function(BiometricState) _then) = _$BiometricStateCopyWithImpl;
@useResult
$Res call({
 bool isLocked, bool isUnlocking, int failCount, bool isAvailable
});




}
/// @nodoc
class _$BiometricStateCopyWithImpl<$Res>
    implements $BiometricStateCopyWith<$Res> {
  _$BiometricStateCopyWithImpl(this._self, this._then);

  final BiometricState _self;
  final $Res Function(BiometricState) _then;

/// Create a copy of BiometricState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? isLocked = null,Object? isUnlocking = null,Object? failCount = null,Object? isAvailable = null,}) {
  return _then(_self.copyWith(
isLocked: null == isLocked ? _self.isLocked : isLocked // ignore: cast_nullable_to_non_nullable
as bool,isUnlocking: null == isUnlocking ? _self.isUnlocking : isUnlocking // ignore: cast_nullable_to_non_nullable
as bool,failCount: null == failCount ? _self.failCount : failCount // ignore: cast_nullable_to_non_nullable
as int,isAvailable: null == isAvailable ? _self.isAvailable : isAvailable // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [BiometricState].
extension BiometricStatePatterns on BiometricState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _BiometricState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _BiometricState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _BiometricState value)  $default,){
final _that = this;
switch (_that) {
case _BiometricState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _BiometricState value)?  $default,){
final _that = this;
switch (_that) {
case _BiometricState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( bool isLocked,  bool isUnlocking,  int failCount,  bool isAvailable)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _BiometricState() when $default != null:
return $default(_that.isLocked,_that.isUnlocking,_that.failCount,_that.isAvailable);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( bool isLocked,  bool isUnlocking,  int failCount,  bool isAvailable)  $default,) {final _that = this;
switch (_that) {
case _BiometricState():
return $default(_that.isLocked,_that.isUnlocking,_that.failCount,_that.isAvailable);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( bool isLocked,  bool isUnlocking,  int failCount,  bool isAvailable)?  $default,) {final _that = this;
switch (_that) {
case _BiometricState() when $default != null:
return $default(_that.isLocked,_that.isUnlocking,_that.failCount,_that.isAvailable);case _:
  return null;

}
}

}

/// @nodoc


class _BiometricState implements BiometricState {
  const _BiometricState({this.isLocked = false, this.isUnlocking = false, this.failCount = 0, this.isAvailable = false});
  

/// Whether the app is currently locked behind the biometric gate.
@override@JsonKey() final  bool isLocked;
/// GUARD: an `authenticate()` call is in flight. Prevents re-entrant unlock
/// calls from the router / lifecycle listener.
@override@JsonKey() final  bool isUnlocking;
/// Cumulative hardware-failure count this lock session. 3 → sign-out.
@override@JsonKey() final  int failCount;
/// Whether the device can do biometrics at all (resolved in `build()`).
@override@JsonKey() final  bool isAvailable;

/// Create a copy of BiometricState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$BiometricStateCopyWith<_BiometricState> get copyWith => __$BiometricStateCopyWithImpl<_BiometricState>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _BiometricState&&(identical(other.isLocked, isLocked) || other.isLocked == isLocked)&&(identical(other.isUnlocking, isUnlocking) || other.isUnlocking == isUnlocking)&&(identical(other.failCount, failCount) || other.failCount == failCount)&&(identical(other.isAvailable, isAvailable) || other.isAvailable == isAvailable));
}


@override
int get hashCode => Object.hash(runtimeType,isLocked,isUnlocking,failCount,isAvailable);

@override
String toString() {
  return 'BiometricState(isLocked: $isLocked, isUnlocking: $isUnlocking, failCount: $failCount, isAvailable: $isAvailable)';
}


}

/// @nodoc
abstract mixin class _$BiometricStateCopyWith<$Res> implements $BiometricStateCopyWith<$Res> {
  factory _$BiometricStateCopyWith(_BiometricState value, $Res Function(_BiometricState) _then) = __$BiometricStateCopyWithImpl;
@override @useResult
$Res call({
 bool isLocked, bool isUnlocking, int failCount, bool isAvailable
});




}
/// @nodoc
class __$BiometricStateCopyWithImpl<$Res>
    implements _$BiometricStateCopyWith<$Res> {
  __$BiometricStateCopyWithImpl(this._self, this._then);

  final _BiometricState _self;
  final $Res Function(_BiometricState) _then;

/// Create a copy of BiometricState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? isLocked = null,Object? isUnlocking = null,Object? failCount = null,Object? isAvailable = null,}) {
  return _then(_BiometricState(
isLocked: null == isLocked ? _self.isLocked : isLocked // ignore: cast_nullable_to_non_nullable
as bool,isUnlocking: null == isUnlocking ? _self.isUnlocking : isUnlocking // ignore: cast_nullable_to_non_nullable
as bool,failCount: null == failCount ? _self.failCount : failCount // ignore: cast_nullable_to_non_nullable
as int,isAvailable: null == isAvailable ? _self.isAvailable : isAvailable // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
