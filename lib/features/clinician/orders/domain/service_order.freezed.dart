// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'service_order.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$SelectedTest {

/// The FHIR CodeSystem URI (LOINC) — null for the free-text fallback.
 String? get codeSystem;/// The LOINC code — null/empty for the free-text fallback.
 String? get codeCode;/// The human-readable test/panel name shown on the removable chip.
 String get display;
/// Create a copy of SelectedTest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SelectedTestCopyWith<SelectedTest> get copyWith => _$SelectedTestCopyWithImpl<SelectedTest>(this as SelectedTest, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SelectedTest&&(identical(other.codeSystem, codeSystem) || other.codeSystem == codeSystem)&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.display, display) || other.display == display));
}


@override
int get hashCode => Object.hash(runtimeType,codeSystem,codeCode,display);

@override
String toString() {
  return 'SelectedTest(codeSystem: $codeSystem, codeCode: $codeCode, display: $display)';
}


}

/// @nodoc
abstract mixin class $SelectedTestCopyWith<$Res>  {
  factory $SelectedTestCopyWith(SelectedTest value, $Res Function(SelectedTest) _then) = _$SelectedTestCopyWithImpl;
@useResult
$Res call({
 String? codeSystem, String? codeCode, String display
});




}
/// @nodoc
class _$SelectedTestCopyWithImpl<$Res>
    implements $SelectedTestCopyWith<$Res> {
  _$SelectedTestCopyWithImpl(this._self, this._then);

  final SelectedTest _self;
  final $Res Function(SelectedTest) _then;

/// Create a copy of SelectedTest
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


/// Adds pattern-matching-related methods to [SelectedTest].
extension SelectedTestPatterns on SelectedTest {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _SelectedTest value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _SelectedTest() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _SelectedTest value)  $default,){
final _that = this;
switch (_that) {
case _SelectedTest():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _SelectedTest value)?  $default,){
final _that = this;
switch (_that) {
case _SelectedTest() when $default != null:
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
case _SelectedTest() when $default != null:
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
case _SelectedTest():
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
case _SelectedTest() when $default != null:
return $default(_that.codeSystem,_that.codeCode,_that.display);case _:
  return null;

}
}

}

/// @nodoc


class _SelectedTest extends SelectedTest {
  const _SelectedTest({this.codeSystem, this.codeCode, required this.display}): super._();
  

/// The FHIR CodeSystem URI (LOINC) — null for the free-text fallback.
@override final  String? codeSystem;
/// The LOINC code — null/empty for the free-text fallback.
@override final  String? codeCode;
/// The human-readable test/panel name shown on the removable chip.
@override final  String display;

/// Create a copy of SelectedTest
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$SelectedTestCopyWith<_SelectedTest> get copyWith => __$SelectedTestCopyWithImpl<_SelectedTest>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _SelectedTest&&(identical(other.codeSystem, codeSystem) || other.codeSystem == codeSystem)&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.display, display) || other.display == display));
}


@override
int get hashCode => Object.hash(runtimeType,codeSystem,codeCode,display);

@override
String toString() {
  return 'SelectedTest(codeSystem: $codeSystem, codeCode: $codeCode, display: $display)';
}


}

/// @nodoc
abstract mixin class _$SelectedTestCopyWith<$Res> implements $SelectedTestCopyWith<$Res> {
  factory _$SelectedTestCopyWith(_SelectedTest value, $Res Function(_SelectedTest) _then) = __$SelectedTestCopyWithImpl;
@override @useResult
$Res call({
 String? codeSystem, String? codeCode, String display
});




}
/// @nodoc
class __$SelectedTestCopyWithImpl<$Res>
    implements _$SelectedTestCopyWith<$Res> {
  __$SelectedTestCopyWithImpl(this._self, this._then);

  final _SelectedTest _self;
  final $Res Function(_SelectedTest) _then;

/// Create a copy of SelectedTest
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? codeSystem = freezed,Object? codeCode = freezed,Object? display = null,}) {
  return _then(_SelectedTest(
codeSystem: freezed == codeSystem ? _self.codeSystem : codeSystem // ignore: cast_nullable_to_non_nullable
as String?,codeCode: freezed == codeCode ? _self.codeCode : codeCode // ignore: cast_nullable_to_non_nullable
as String?,display: null == display ? _self.display : display // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
