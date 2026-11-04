// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'record_sharing.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$RecordSharingState {

 RecordSharingPosture get posture; bool get saving; String? get error;
/// Create a copy of RecordSharingState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RecordSharingStateCopyWith<RecordSharingState> get copyWith => _$RecordSharingStateCopyWithImpl<RecordSharingState>(this as RecordSharingState, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecordSharingState&&(identical(other.posture, posture) || other.posture == posture)&&(identical(other.saving, saving) || other.saving == saving)&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,posture,saving,error);

@override
String toString() {
  return 'RecordSharingState(posture: $posture, saving: $saving, error: $error)';
}


}

/// @nodoc
abstract mixin class $RecordSharingStateCopyWith<$Res>  {
  factory $RecordSharingStateCopyWith(RecordSharingState value, $Res Function(RecordSharingState) _then) = _$RecordSharingStateCopyWithImpl;
@useResult
$Res call({
 RecordSharingPosture posture, bool saving, String? error
});




}
/// @nodoc
class _$RecordSharingStateCopyWithImpl<$Res>
    implements $RecordSharingStateCopyWith<$Res> {
  _$RecordSharingStateCopyWithImpl(this._self, this._then);

  final RecordSharingState _self;
  final $Res Function(RecordSharingState) _then;

/// Create a copy of RecordSharingState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? posture = null,Object? saving = null,Object? error = freezed,}) {
  return _then(_self.copyWith(
posture: null == posture ? _self.posture : posture // ignore: cast_nullable_to_non_nullable
as RecordSharingPosture,saving: null == saving ? _self.saving : saving // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [RecordSharingState].
extension RecordSharingStatePatterns on RecordSharingState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _RecordSharingState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _RecordSharingState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _RecordSharingState value)  $default,){
final _that = this;
switch (_that) {
case _RecordSharingState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _RecordSharingState value)?  $default,){
final _that = this;
switch (_that) {
case _RecordSharingState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( RecordSharingPosture posture,  bool saving,  String? error)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _RecordSharingState() when $default != null:
return $default(_that.posture,_that.saving,_that.error);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( RecordSharingPosture posture,  bool saving,  String? error)  $default,) {final _that = this;
switch (_that) {
case _RecordSharingState():
return $default(_that.posture,_that.saving,_that.error);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( RecordSharingPosture posture,  bool saving,  String? error)?  $default,) {final _that = this;
switch (_that) {
case _RecordSharingState() when $default != null:
return $default(_that.posture,_that.saving,_that.error);case _:
  return null;

}
}

}

/// @nodoc


class _RecordSharingState implements RecordSharingState {
  const _RecordSharingState({this.posture = RecordSharingPosture.private, this.saving = false, this.error});
  

@override@JsonKey() final  RecordSharingPosture posture;
@override@JsonKey() final  bool saving;
@override final  String? error;

/// Create a copy of RecordSharingState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$RecordSharingStateCopyWith<_RecordSharingState> get copyWith => __$RecordSharingStateCopyWithImpl<_RecordSharingState>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _RecordSharingState&&(identical(other.posture, posture) || other.posture == posture)&&(identical(other.saving, saving) || other.saving == saving)&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,posture,saving,error);

@override
String toString() {
  return 'RecordSharingState(posture: $posture, saving: $saving, error: $error)';
}


}

/// @nodoc
abstract mixin class _$RecordSharingStateCopyWith<$Res> implements $RecordSharingStateCopyWith<$Res> {
  factory _$RecordSharingStateCopyWith(_RecordSharingState value, $Res Function(_RecordSharingState) _then) = __$RecordSharingStateCopyWithImpl;
@override @useResult
$Res call({
 RecordSharingPosture posture, bool saving, String? error
});




}
/// @nodoc
class __$RecordSharingStateCopyWithImpl<$Res>
    implements _$RecordSharingStateCopyWith<$Res> {
  __$RecordSharingStateCopyWithImpl(this._self, this._then);

  final _RecordSharingState _self;
  final $Res Function(_RecordSharingState) _then;

/// Create a copy of RecordSharingState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? posture = null,Object? saving = null,Object? error = freezed,}) {
  return _then(_RecordSharingState(
posture: null == posture ? _self.posture : posture // ignore: cast_nullable_to_non_nullable
as RecordSharingPosture,saving: null == saving ? _self.saving : saving // ignore: cast_nullable_to_non_nullable
as bool,error: freezed == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
