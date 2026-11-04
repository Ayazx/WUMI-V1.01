// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'grantee_search_result.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$GranteeSearchResult {

/// Whether this row targets a provider (person) or a facility.
 ConsentGranteeType get type;/// The concrete grant target: `auth.users.id` for a provider,
/// `facilities.id` for a facility — exactly what
/// `api_grant_consent(p_grantee_user_id / p_grantee_facility_id)` needs.
 String get id;/// Display name only (provider `display_name` / facility name) — never
/// contact info or PHI.
 String get label;/// Raw role token (provider) or facility type (facility); nullable because
/// `facilities.type` is nullable until Phase-8 facility management fills
/// it. The client renders/localizes it.
 String? get sublabel;
/// Create a copy of GranteeSearchResult
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GranteeSearchResultCopyWith<GranteeSearchResult> get copyWith => _$GranteeSearchResultCopyWithImpl<GranteeSearchResult>(this as GranteeSearchResult, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GranteeSearchResult&&(identical(other.type, type) || other.type == type)&&(identical(other.id, id) || other.id == id)&&(identical(other.label, label) || other.label == label)&&(identical(other.sublabel, sublabel) || other.sublabel == sublabel));
}


@override
int get hashCode => Object.hash(runtimeType,type,id,label,sublabel);

@override
String toString() {
  return 'GranteeSearchResult(type: $type, id: $id, label: $label, sublabel: $sublabel)';
}


}

/// @nodoc
abstract mixin class $GranteeSearchResultCopyWith<$Res>  {
  factory $GranteeSearchResultCopyWith(GranteeSearchResult value, $Res Function(GranteeSearchResult) _then) = _$GranteeSearchResultCopyWithImpl;
@useResult
$Res call({
 ConsentGranteeType type, String id, String label, String? sublabel
});




}
/// @nodoc
class _$GranteeSearchResultCopyWithImpl<$Res>
    implements $GranteeSearchResultCopyWith<$Res> {
  _$GranteeSearchResultCopyWithImpl(this._self, this._then);

  final GranteeSearchResult _self;
  final $Res Function(GranteeSearchResult) _then;

/// Create a copy of GranteeSearchResult
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? type = null,Object? id = null,Object? label = null,Object? sublabel = freezed,}) {
  return _then(_self.copyWith(
type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as ConsentGranteeType,id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,sublabel: freezed == sublabel ? _self.sublabel : sublabel // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [GranteeSearchResult].
extension GranteeSearchResultPatterns on GranteeSearchResult {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _GranteeSearchResult value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _GranteeSearchResult() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _GranteeSearchResult value)  $default,){
final _that = this;
switch (_that) {
case _GranteeSearchResult():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _GranteeSearchResult value)?  $default,){
final _that = this;
switch (_that) {
case _GranteeSearchResult() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( ConsentGranteeType type,  String id,  String label,  String? sublabel)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _GranteeSearchResult() when $default != null:
return $default(_that.type,_that.id,_that.label,_that.sublabel);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( ConsentGranteeType type,  String id,  String label,  String? sublabel)  $default,) {final _that = this;
switch (_that) {
case _GranteeSearchResult():
return $default(_that.type,_that.id,_that.label,_that.sublabel);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( ConsentGranteeType type,  String id,  String label,  String? sublabel)?  $default,) {final _that = this;
switch (_that) {
case _GranteeSearchResult() when $default != null:
return $default(_that.type,_that.id,_that.label,_that.sublabel);case _:
  return null;

}
}

}

/// @nodoc


class _GranteeSearchResult implements GranteeSearchResult {
  const _GranteeSearchResult({required this.type, required this.id, required this.label, this.sublabel});
  

/// Whether this row targets a provider (person) or a facility.
@override final  ConsentGranteeType type;
/// The concrete grant target: `auth.users.id` for a provider,
/// `facilities.id` for a facility — exactly what
/// `api_grant_consent(p_grantee_user_id / p_grantee_facility_id)` needs.
@override final  String id;
/// Display name only (provider `display_name` / facility name) — never
/// contact info or PHI.
@override final  String label;
/// Raw role token (provider) or facility type (facility); nullable because
/// `facilities.type` is nullable until Phase-8 facility management fills
/// it. The client renders/localizes it.
@override final  String? sublabel;

/// Create a copy of GranteeSearchResult
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$GranteeSearchResultCopyWith<_GranteeSearchResult> get copyWith => __$GranteeSearchResultCopyWithImpl<_GranteeSearchResult>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _GranteeSearchResult&&(identical(other.type, type) || other.type == type)&&(identical(other.id, id) || other.id == id)&&(identical(other.label, label) || other.label == label)&&(identical(other.sublabel, sublabel) || other.sublabel == sublabel));
}


@override
int get hashCode => Object.hash(runtimeType,type,id,label,sublabel);

@override
String toString() {
  return 'GranteeSearchResult(type: $type, id: $id, label: $label, sublabel: $sublabel)';
}


}

/// @nodoc
abstract mixin class _$GranteeSearchResultCopyWith<$Res> implements $GranteeSearchResultCopyWith<$Res> {
  factory _$GranteeSearchResultCopyWith(_GranteeSearchResult value, $Res Function(_GranteeSearchResult) _then) = __$GranteeSearchResultCopyWithImpl;
@override @useResult
$Res call({
 ConsentGranteeType type, String id, String label, String? sublabel
});




}
/// @nodoc
class __$GranteeSearchResultCopyWithImpl<$Res>
    implements _$GranteeSearchResultCopyWith<$Res> {
  __$GranteeSearchResultCopyWithImpl(this._self, this._then);

  final _GranteeSearchResult _self;
  final $Res Function(_GranteeSearchResult) _then;

/// Create a copy of GranteeSearchResult
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? type = null,Object? id = null,Object? label = null,Object? sublabel = freezed,}) {
  return _then(_GranteeSearchResult(
type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as ConsentGranteeType,id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,sublabel: freezed == sublabel ? _self.sublabel : sublabel // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
