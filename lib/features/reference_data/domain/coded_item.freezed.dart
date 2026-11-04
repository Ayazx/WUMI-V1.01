// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'coded_item.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$CodedItem {

/// The FHIR CodeSystem URI (`system`) — e.g. `urn:wumi:allergen`,
/// `http://hl7.org/fhir/sid/icd-10`, `urn:wumi:clinical-fact`.
 String get system;/// The code within [system] (`code`). Empty ONLY for the [freeNote] fallback.
 String get code;/// The human-readable display (`display`) shown in the search results list.
 String get display;
/// Create a copy of CodedItem
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CodedItemCopyWith<CodedItem> get copyWith => _$CodedItemCopyWithImpl<CodedItem>(this as CodedItem, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CodedItem&&(identical(other.system, system) || other.system == system)&&(identical(other.code, code) || other.code == code)&&(identical(other.display, display) || other.display == display));
}


@override
int get hashCode => Object.hash(runtimeType,system,code,display);

@override
String toString() {
  return 'CodedItem(system: $system, code: $code, display: $display)';
}


}

/// @nodoc
abstract mixin class $CodedItemCopyWith<$Res>  {
  factory $CodedItemCopyWith(CodedItem value, $Res Function(CodedItem) _then) = _$CodedItemCopyWithImpl;
@useResult
$Res call({
 String system, String code, String display
});




}
/// @nodoc
class _$CodedItemCopyWithImpl<$Res>
    implements $CodedItemCopyWith<$Res> {
  _$CodedItemCopyWithImpl(this._self, this._then);

  final CodedItem _self;
  final $Res Function(CodedItem) _then;

/// Create a copy of CodedItem
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? system = null,Object? code = null,Object? display = null,}) {
  return _then(_self.copyWith(
system: null == system ? _self.system : system // ignore: cast_nullable_to_non_nullable
as String,code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as String,display: null == display ? _self.display : display // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [CodedItem].
extension CodedItemPatterns on CodedItem {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _CodedItem value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _CodedItem() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _CodedItem value)  $default,){
final _that = this;
switch (_that) {
case _CodedItem():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _CodedItem value)?  $default,){
final _that = this;
switch (_that) {
case _CodedItem() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String system,  String code,  String display)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _CodedItem() when $default != null:
return $default(_that.system,_that.code,_that.display);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String system,  String code,  String display)  $default,) {final _that = this;
switch (_that) {
case _CodedItem():
return $default(_that.system,_that.code,_that.display);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String system,  String code,  String display)?  $default,) {final _that = this;
switch (_that) {
case _CodedItem() when $default != null:
return $default(_that.system,_that.code,_that.display);case _:
  return null;

}
}

}

/// @nodoc


class _CodedItem extends CodedItem {
  const _CodedItem({required this.system, required this.code, required this.display}): super._();
  

/// The FHIR CodeSystem URI (`system`) — e.g. `urn:wumi:allergen`,
/// `http://hl7.org/fhir/sid/icd-10`, `urn:wumi:clinical-fact`.
@override final  String system;
/// The code within [system] (`code`). Empty ONLY for the [freeNote] fallback.
@override final  String code;
/// The human-readable display (`display`) shown in the search results list.
@override final  String display;

/// Create a copy of CodedItem
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$CodedItemCopyWith<_CodedItem> get copyWith => __$CodedItemCopyWithImpl<_CodedItem>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _CodedItem&&(identical(other.system, system) || other.system == system)&&(identical(other.code, code) || other.code == code)&&(identical(other.display, display) || other.display == display));
}


@override
int get hashCode => Object.hash(runtimeType,system,code,display);

@override
String toString() {
  return 'CodedItem(system: $system, code: $code, display: $display)';
}


}

/// @nodoc
abstract mixin class _$CodedItemCopyWith<$Res> implements $CodedItemCopyWith<$Res> {
  factory _$CodedItemCopyWith(_CodedItem value, $Res Function(_CodedItem) _then) = __$CodedItemCopyWithImpl;
@override @useResult
$Res call({
 String system, String code, String display
});




}
/// @nodoc
class __$CodedItemCopyWithImpl<$Res>
    implements _$CodedItemCopyWith<$Res> {
  __$CodedItemCopyWithImpl(this._self, this._then);

  final _CodedItem _self;
  final $Res Function(_CodedItem) _then;

/// Create a copy of CodedItem
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? system = null,Object? code = null,Object? display = null,}) {
  return _then(_CodedItem(
system: null == system ? _self.system : system // ignore: cast_nullable_to_non_nullable
as String,code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as String,display: null == display ? _self.display : display // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
