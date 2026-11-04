// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'consent_grant.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ConsentGrant {

 String get id; ConsentGranteeType get granteeType;/// The grantee's display name ONLY (provider display_name or facility
/// name) — never contact info/PHI. Null if the underlying profile/facility
/// row could not be resolved (defensive; the UI shows a neutral fallback).
 String? get granteeLabel; ConsentScope get scope; ConsentCategory? get category; ConsentStatus get status; DateTime? get expiresAt;/// True iff this row is a provider-INITIATED pending request (FHIR
/// status='proposed') awaiting the patient's Approve/Deny (D2-13) — as
/// opposed to a patient-initiated grant that happens to be pending.
 bool get isProviderRequest; DateTime? get createdAt;
/// Create a copy of ConsentGrant
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ConsentGrantCopyWith<ConsentGrant> get copyWith => _$ConsentGrantCopyWithImpl<ConsentGrant>(this as ConsentGrant, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ConsentGrant&&(identical(other.id, id) || other.id == id)&&(identical(other.granteeType, granteeType) || other.granteeType == granteeType)&&(identical(other.granteeLabel, granteeLabel) || other.granteeLabel == granteeLabel)&&(identical(other.scope, scope) || other.scope == scope)&&(identical(other.category, category) || other.category == category)&&(identical(other.status, status) || other.status == status)&&(identical(other.expiresAt, expiresAt) || other.expiresAt == expiresAt)&&(identical(other.isProviderRequest, isProviderRequest) || other.isProviderRequest == isProviderRequest)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt));
}


@override
int get hashCode => Object.hash(runtimeType,id,granteeType,granteeLabel,scope,category,status,expiresAt,isProviderRequest,createdAt);

@override
String toString() {
  return 'ConsentGrant(id: $id, granteeType: $granteeType, granteeLabel: $granteeLabel, scope: $scope, category: $category, status: $status, expiresAt: $expiresAt, isProviderRequest: $isProviderRequest, createdAt: $createdAt)';
}


}

/// @nodoc
abstract mixin class $ConsentGrantCopyWith<$Res>  {
  factory $ConsentGrantCopyWith(ConsentGrant value, $Res Function(ConsentGrant) _then) = _$ConsentGrantCopyWithImpl;
@useResult
$Res call({
 String id, ConsentGranteeType granteeType, String? granteeLabel, ConsentScope scope, ConsentCategory? category, ConsentStatus status, DateTime? expiresAt, bool isProviderRequest, DateTime? createdAt
});




}
/// @nodoc
class _$ConsentGrantCopyWithImpl<$Res>
    implements $ConsentGrantCopyWith<$Res> {
  _$ConsentGrantCopyWithImpl(this._self, this._then);

  final ConsentGrant _self;
  final $Res Function(ConsentGrant) _then;

/// Create a copy of ConsentGrant
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? granteeType = null,Object? granteeLabel = freezed,Object? scope = null,Object? category = freezed,Object? status = null,Object? expiresAt = freezed,Object? isProviderRequest = null,Object? createdAt = freezed,}) {
  return _then(_self.copyWith(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,granteeType: null == granteeType ? _self.granteeType : granteeType // ignore: cast_nullable_to_non_nullable
as ConsentGranteeType,granteeLabel: freezed == granteeLabel ? _self.granteeLabel : granteeLabel // ignore: cast_nullable_to_non_nullable
as String?,scope: null == scope ? _self.scope : scope // ignore: cast_nullable_to_non_nullable
as ConsentScope,category: freezed == category ? _self.category : category // ignore: cast_nullable_to_non_nullable
as ConsentCategory?,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as ConsentStatus,expiresAt: freezed == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime?,isProviderRequest: null == isProviderRequest ? _self.isProviderRequest : isProviderRequest // ignore: cast_nullable_to_non_nullable
as bool,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

}


/// Adds pattern-matching-related methods to [ConsentGrant].
extension ConsentGrantPatterns on ConsentGrant {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ConsentGrant value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ConsentGrant() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ConsentGrant value)  $default,){
final _that = this;
switch (_that) {
case _ConsentGrant():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ConsentGrant value)?  $default,){
final _that = this;
switch (_that) {
case _ConsentGrant() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  ConsentGranteeType granteeType,  String? granteeLabel,  ConsentScope scope,  ConsentCategory? category,  ConsentStatus status,  DateTime? expiresAt,  bool isProviderRequest,  DateTime? createdAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ConsentGrant() when $default != null:
return $default(_that.id,_that.granteeType,_that.granteeLabel,_that.scope,_that.category,_that.status,_that.expiresAt,_that.isProviderRequest,_that.createdAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  ConsentGranteeType granteeType,  String? granteeLabel,  ConsentScope scope,  ConsentCategory? category,  ConsentStatus status,  DateTime? expiresAt,  bool isProviderRequest,  DateTime? createdAt)  $default,) {final _that = this;
switch (_that) {
case _ConsentGrant():
return $default(_that.id,_that.granteeType,_that.granteeLabel,_that.scope,_that.category,_that.status,_that.expiresAt,_that.isProviderRequest,_that.createdAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  ConsentGranteeType granteeType,  String? granteeLabel,  ConsentScope scope,  ConsentCategory? category,  ConsentStatus status,  DateTime? expiresAt,  bool isProviderRequest,  DateTime? createdAt)?  $default,) {final _that = this;
switch (_that) {
case _ConsentGrant() when $default != null:
return $default(_that.id,_that.granteeType,_that.granteeLabel,_that.scope,_that.category,_that.status,_that.expiresAt,_that.isProviderRequest,_that.createdAt);case _:
  return null;

}
}

}

/// @nodoc


class _ConsentGrant extends ConsentGrant {
  const _ConsentGrant({required this.id, required this.granteeType, this.granteeLabel, required this.scope, this.category, required this.status, this.expiresAt, this.isProviderRequest = false, this.createdAt}): super._();
  

@override final  String id;
@override final  ConsentGranteeType granteeType;
/// The grantee's display name ONLY (provider display_name or facility
/// name) — never contact info/PHI. Null if the underlying profile/facility
/// row could not be resolved (defensive; the UI shows a neutral fallback).
@override final  String? granteeLabel;
@override final  ConsentScope scope;
@override final  ConsentCategory? category;
@override final  ConsentStatus status;
@override final  DateTime? expiresAt;
/// True iff this row is a provider-INITIATED pending request (FHIR
/// status='proposed') awaiting the patient's Approve/Deny (D2-13) — as
/// opposed to a patient-initiated grant that happens to be pending.
@override@JsonKey() final  bool isProviderRequest;
@override final  DateTime? createdAt;

/// Create a copy of ConsentGrant
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ConsentGrantCopyWith<_ConsentGrant> get copyWith => __$ConsentGrantCopyWithImpl<_ConsentGrant>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _ConsentGrant&&(identical(other.id, id) || other.id == id)&&(identical(other.granteeType, granteeType) || other.granteeType == granteeType)&&(identical(other.granteeLabel, granteeLabel) || other.granteeLabel == granteeLabel)&&(identical(other.scope, scope) || other.scope == scope)&&(identical(other.category, category) || other.category == category)&&(identical(other.status, status) || other.status == status)&&(identical(other.expiresAt, expiresAt) || other.expiresAt == expiresAt)&&(identical(other.isProviderRequest, isProviderRequest) || other.isProviderRequest == isProviderRequest)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt));
}


@override
int get hashCode => Object.hash(runtimeType,id,granteeType,granteeLabel,scope,category,status,expiresAt,isProviderRequest,createdAt);

@override
String toString() {
  return 'ConsentGrant(id: $id, granteeType: $granteeType, granteeLabel: $granteeLabel, scope: $scope, category: $category, status: $status, expiresAt: $expiresAt, isProviderRequest: $isProviderRequest, createdAt: $createdAt)';
}


}

/// @nodoc
abstract mixin class _$ConsentGrantCopyWith<$Res> implements $ConsentGrantCopyWith<$Res> {
  factory _$ConsentGrantCopyWith(_ConsentGrant value, $Res Function(_ConsentGrant) _then) = __$ConsentGrantCopyWithImpl;
@override @useResult
$Res call({
 String id, ConsentGranteeType granteeType, String? granteeLabel, ConsentScope scope, ConsentCategory? category, ConsentStatus status, DateTime? expiresAt, bool isProviderRequest, DateTime? createdAt
});




}
/// @nodoc
class __$ConsentGrantCopyWithImpl<$Res>
    implements _$ConsentGrantCopyWith<$Res> {
  __$ConsentGrantCopyWithImpl(this._self, this._then);

  final _ConsentGrant _self;
  final $Res Function(_ConsentGrant) _then;

/// Create a copy of ConsentGrant
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? granteeType = null,Object? granteeLabel = freezed,Object? scope = null,Object? category = freezed,Object? status = null,Object? expiresAt = freezed,Object? isProviderRequest = null,Object? createdAt = freezed,}) {
  return _then(_ConsentGrant(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,granteeType: null == granteeType ? _self.granteeType : granteeType // ignore: cast_nullable_to_non_nullable
as ConsentGranteeType,granteeLabel: freezed == granteeLabel ? _self.granteeLabel : granteeLabel // ignore: cast_nullable_to_non_nullable
as String?,scope: null == scope ? _self.scope : scope // ignore: cast_nullable_to_non_nullable
as ConsentScope,category: freezed == category ? _self.category : category // ignore: cast_nullable_to_non_nullable
as ConsentCategory?,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as ConsentStatus,expiresAt: freezed == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime?,isProviderRequest: null == isProviderRequest ? _self.isProviderRequest : isProviderRequest // ignore: cast_nullable_to_non_nullable
as bool,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}


}

// dart format on
