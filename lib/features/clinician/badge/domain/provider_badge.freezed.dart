// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'provider_badge.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ProviderBadge {

 String get badgeToken; String? get label; String? get role; String? get facilityName;
/// Create a copy of ProviderBadge
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ProviderBadgeCopyWith<ProviderBadge> get copyWith => _$ProviderBadgeCopyWithImpl<ProviderBadge>(this as ProviderBadge, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ProviderBadge&&(identical(other.badgeToken, badgeToken) || other.badgeToken == badgeToken)&&(identical(other.label, label) || other.label == label)&&(identical(other.role, role) || other.role == role)&&(identical(other.facilityName, facilityName) || other.facilityName == facilityName));
}


@override
int get hashCode => Object.hash(runtimeType,badgeToken,label,role,facilityName);

@override
String toString() {
  return 'ProviderBadge(badgeToken: $badgeToken, label: $label, role: $role, facilityName: $facilityName)';
}


}

/// @nodoc
abstract mixin class $ProviderBadgeCopyWith<$Res>  {
  factory $ProviderBadgeCopyWith(ProviderBadge value, $Res Function(ProviderBadge) _then) = _$ProviderBadgeCopyWithImpl;
@useResult
$Res call({
 String badgeToken, String? label, String? role, String? facilityName
});




}
/// @nodoc
class _$ProviderBadgeCopyWithImpl<$Res>
    implements $ProviderBadgeCopyWith<$Res> {
  _$ProviderBadgeCopyWithImpl(this._self, this._then);

  final ProviderBadge _self;
  final $Res Function(ProviderBadge) _then;

/// Create a copy of ProviderBadge
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? badgeToken = null,Object? label = freezed,Object? role = freezed,Object? facilityName = freezed,}) {
  return _then(_self.copyWith(
badgeToken: null == badgeToken ? _self.badgeToken : badgeToken // ignore: cast_nullable_to_non_nullable
as String,label: freezed == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String?,role: freezed == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as String?,facilityName: freezed == facilityName ? _self.facilityName : facilityName // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [ProviderBadge].
extension ProviderBadgePatterns on ProviderBadge {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ProviderBadge value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ProviderBadge() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ProviderBadge value)  $default,){
final _that = this;
switch (_that) {
case _ProviderBadge():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ProviderBadge value)?  $default,){
final _that = this;
switch (_that) {
case _ProviderBadge() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String badgeToken,  String? label,  String? role,  String? facilityName)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ProviderBadge() when $default != null:
return $default(_that.badgeToken,_that.label,_that.role,_that.facilityName);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String badgeToken,  String? label,  String? role,  String? facilityName)  $default,) {final _that = this;
switch (_that) {
case _ProviderBadge():
return $default(_that.badgeToken,_that.label,_that.role,_that.facilityName);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String badgeToken,  String? label,  String? role,  String? facilityName)?  $default,) {final _that = this;
switch (_that) {
case _ProviderBadge() when $default != null:
return $default(_that.badgeToken,_that.label,_that.role,_that.facilityName);case _:
  return null;

}
}

}

/// @nodoc


class _ProviderBadge extends ProviderBadge {
  const _ProviderBadge({required this.badgeToken, this.label, this.role, this.facilityName}): super._();
  

@override final  String badgeToken;
@override final  String? label;
@override final  String? role;
@override final  String? facilityName;

/// Create a copy of ProviderBadge
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ProviderBadgeCopyWith<_ProviderBadge> get copyWith => __$ProviderBadgeCopyWithImpl<_ProviderBadge>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _ProviderBadge&&(identical(other.badgeToken, badgeToken) || other.badgeToken == badgeToken)&&(identical(other.label, label) || other.label == label)&&(identical(other.role, role) || other.role == role)&&(identical(other.facilityName, facilityName) || other.facilityName == facilityName));
}


@override
int get hashCode => Object.hash(runtimeType,badgeToken,label,role,facilityName);

@override
String toString() {
  return 'ProviderBadge(badgeToken: $badgeToken, label: $label, role: $role, facilityName: $facilityName)';
}


}

/// @nodoc
abstract mixin class _$ProviderBadgeCopyWith<$Res> implements $ProviderBadgeCopyWith<$Res> {
  factory _$ProviderBadgeCopyWith(_ProviderBadge value, $Res Function(_ProviderBadge) _then) = __$ProviderBadgeCopyWithImpl;
@override @useResult
$Res call({
 String badgeToken, String? label, String? role, String? facilityName
});




}
/// @nodoc
class __$ProviderBadgeCopyWithImpl<$Res>
    implements _$ProviderBadgeCopyWith<$Res> {
  __$ProviderBadgeCopyWithImpl(this._self, this._then);

  final _ProviderBadge _self;
  final $Res Function(_ProviderBadge) _then;

/// Create a copy of ProviderBadge
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? badgeToken = null,Object? label = freezed,Object? role = freezed,Object? facilityName = freezed,}) {
  return _then(_ProviderBadge(
badgeToken: null == badgeToken ? _self.badgeToken : badgeToken // ignore: cast_nullable_to_non_nullable
as String,label: freezed == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String?,role: freezed == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as String?,facilityName: freezed == facilityName ? _self.facilityName : facilityName // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
