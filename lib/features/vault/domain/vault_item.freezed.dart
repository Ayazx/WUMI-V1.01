// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'vault_item.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$VaultItem {

/// The `vault_items.id` primary key — a stable list key.
 String get id;/// The source resource discriminator (`resource_type`). CLOSED server
/// vocabulary — an unrecognized non-null value throws in [fromJson]
/// (contract drift fails loudly, never a mis-typed row).
 VaultResourceType get resourceType;/// The protected source row's primary key (`resource_id`) — the argument
/// `api_remove_from_vault(resource_type, resource_id)` needs.
 String get resourceId;/// When this record was added to the Vault (`added_at`). Sorts the list
/// (most-recently-added first) and captions each row.
 DateTime get addedAt;
/// Create a copy of VaultItem
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$VaultItemCopyWith<VaultItem> get copyWith => _$VaultItemCopyWithImpl<VaultItem>(this as VaultItem, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is VaultItem&&(identical(other.id, id) || other.id == id)&&(identical(other.resourceType, resourceType) || other.resourceType == resourceType)&&(identical(other.resourceId, resourceId) || other.resourceId == resourceId)&&(identical(other.addedAt, addedAt) || other.addedAt == addedAt));
}


@override
int get hashCode => Object.hash(runtimeType,id,resourceType,resourceId,addedAt);

@override
String toString() {
  return 'VaultItem(id: $id, resourceType: $resourceType, resourceId: $resourceId, addedAt: $addedAt)';
}


}

/// @nodoc
abstract mixin class $VaultItemCopyWith<$Res>  {
  factory $VaultItemCopyWith(VaultItem value, $Res Function(VaultItem) _then) = _$VaultItemCopyWithImpl;
@useResult
$Res call({
 String id, VaultResourceType resourceType, String resourceId, DateTime addedAt
});




}
/// @nodoc
class _$VaultItemCopyWithImpl<$Res>
    implements $VaultItemCopyWith<$Res> {
  _$VaultItemCopyWithImpl(this._self, this._then);

  final VaultItem _self;
  final $Res Function(VaultItem) _then;

/// Create a copy of VaultItem
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? resourceType = null,Object? resourceId = null,Object? addedAt = null,}) {
  return _then(_self.copyWith(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,resourceType: null == resourceType ? _self.resourceType : resourceType // ignore: cast_nullable_to_non_nullable
as VaultResourceType,resourceId: null == resourceId ? _self.resourceId : resourceId // ignore: cast_nullable_to_non_nullable
as String,addedAt: null == addedAt ? _self.addedAt : addedAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}

}


/// Adds pattern-matching-related methods to [VaultItem].
extension VaultItemPatterns on VaultItem {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _VaultItem value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _VaultItem() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _VaultItem value)  $default,){
final _that = this;
switch (_that) {
case _VaultItem():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _VaultItem value)?  $default,){
final _that = this;
switch (_that) {
case _VaultItem() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  VaultResourceType resourceType,  String resourceId,  DateTime addedAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _VaultItem() when $default != null:
return $default(_that.id,_that.resourceType,_that.resourceId,_that.addedAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  VaultResourceType resourceType,  String resourceId,  DateTime addedAt)  $default,) {final _that = this;
switch (_that) {
case _VaultItem():
return $default(_that.id,_that.resourceType,_that.resourceId,_that.addedAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  VaultResourceType resourceType,  String resourceId,  DateTime addedAt)?  $default,) {final _that = this;
switch (_that) {
case _VaultItem() when $default != null:
return $default(_that.id,_that.resourceType,_that.resourceId,_that.addedAt);case _:
  return null;

}
}

}

/// @nodoc


class _VaultItem extends VaultItem {
  const _VaultItem({required this.id, required this.resourceType, required this.resourceId, required this.addedAt}): super._();
  

/// The `vault_items.id` primary key — a stable list key.
@override final  String id;
/// The source resource discriminator (`resource_type`). CLOSED server
/// vocabulary — an unrecognized non-null value throws in [fromJson]
/// (contract drift fails loudly, never a mis-typed row).
@override final  VaultResourceType resourceType;
/// The protected source row's primary key (`resource_id`) — the argument
/// `api_remove_from_vault(resource_type, resource_id)` needs.
@override final  String resourceId;
/// When this record was added to the Vault (`added_at`). Sorts the list
/// (most-recently-added first) and captions each row.
@override final  DateTime addedAt;

/// Create a copy of VaultItem
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$VaultItemCopyWith<_VaultItem> get copyWith => __$VaultItemCopyWithImpl<_VaultItem>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _VaultItem&&(identical(other.id, id) || other.id == id)&&(identical(other.resourceType, resourceType) || other.resourceType == resourceType)&&(identical(other.resourceId, resourceId) || other.resourceId == resourceId)&&(identical(other.addedAt, addedAt) || other.addedAt == addedAt));
}


@override
int get hashCode => Object.hash(runtimeType,id,resourceType,resourceId,addedAt);

@override
String toString() {
  return 'VaultItem(id: $id, resourceType: $resourceType, resourceId: $resourceId, addedAt: $addedAt)';
}


}

/// @nodoc
abstract mixin class _$VaultItemCopyWith<$Res> implements $VaultItemCopyWith<$Res> {
  factory _$VaultItemCopyWith(_VaultItem value, $Res Function(_VaultItem) _then) = __$VaultItemCopyWithImpl;
@override @useResult
$Res call({
 String id, VaultResourceType resourceType, String resourceId, DateTime addedAt
});




}
/// @nodoc
class __$VaultItemCopyWithImpl<$Res>
    implements _$VaultItemCopyWith<$Res> {
  __$VaultItemCopyWithImpl(this._self, this._then);

  final _VaultItem _self;
  final $Res Function(_VaultItem) _then;

/// Create a copy of VaultItem
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? resourceType = null,Object? resourceId = null,Object? addedAt = null,}) {
  return _then(_VaultItem(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,resourceType: null == resourceType ? _self.resourceType : resourceType // ignore: cast_nullable_to_non_nullable
as VaultResourceType,resourceId: null == resourceId ? _self.resourceId : resourceId // ignore: cast_nullable_to_non_nullable
as String,addedAt: null == addedAt ? _self.addedAt : addedAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}


}

/// @nodoc
mixin _$VaultUnlockState {

 VaultUnlockPhase get phase;/// When the current server grant expires (`api_vault_unlock` → `expires_at`).
/// Null while locked. The list treats a grant whose expiry has passed as
/// re-locked.
 DateTime? get grantExpiresAt;
/// Create a copy of VaultUnlockState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$VaultUnlockStateCopyWith<VaultUnlockState> get copyWith => _$VaultUnlockStateCopyWithImpl<VaultUnlockState>(this as VaultUnlockState, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is VaultUnlockState&&(identical(other.phase, phase) || other.phase == phase)&&(identical(other.grantExpiresAt, grantExpiresAt) || other.grantExpiresAt == grantExpiresAt));
}


@override
int get hashCode => Object.hash(runtimeType,phase,grantExpiresAt);

@override
String toString() {
  return 'VaultUnlockState(phase: $phase, grantExpiresAt: $grantExpiresAt)';
}


}

/// @nodoc
abstract mixin class $VaultUnlockStateCopyWith<$Res>  {
  factory $VaultUnlockStateCopyWith(VaultUnlockState value, $Res Function(VaultUnlockState) _then) = _$VaultUnlockStateCopyWithImpl;
@useResult
$Res call({
 VaultUnlockPhase phase, DateTime? grantExpiresAt
});




}
/// @nodoc
class _$VaultUnlockStateCopyWithImpl<$Res>
    implements $VaultUnlockStateCopyWith<$Res> {
  _$VaultUnlockStateCopyWithImpl(this._self, this._then);

  final VaultUnlockState _self;
  final $Res Function(VaultUnlockState) _then;

/// Create a copy of VaultUnlockState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? phase = null,Object? grantExpiresAt = freezed,}) {
  return _then(_self.copyWith(
phase: null == phase ? _self.phase : phase // ignore: cast_nullable_to_non_nullable
as VaultUnlockPhase,grantExpiresAt: freezed == grantExpiresAt ? _self.grantExpiresAt : grantExpiresAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}

}


/// Adds pattern-matching-related methods to [VaultUnlockState].
extension VaultUnlockStatePatterns on VaultUnlockState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _VaultUnlockState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _VaultUnlockState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _VaultUnlockState value)  $default,){
final _that = this;
switch (_that) {
case _VaultUnlockState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _VaultUnlockState value)?  $default,){
final _that = this;
switch (_that) {
case _VaultUnlockState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( VaultUnlockPhase phase,  DateTime? grantExpiresAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _VaultUnlockState() when $default != null:
return $default(_that.phase,_that.grantExpiresAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( VaultUnlockPhase phase,  DateTime? grantExpiresAt)  $default,) {final _that = this;
switch (_that) {
case _VaultUnlockState():
return $default(_that.phase,_that.grantExpiresAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( VaultUnlockPhase phase,  DateTime? grantExpiresAt)?  $default,) {final _that = this;
switch (_that) {
case _VaultUnlockState() when $default != null:
return $default(_that.phase,_that.grantExpiresAt);case _:
  return null;

}
}

}

/// @nodoc


class _VaultUnlockState extends VaultUnlockState {
  const _VaultUnlockState({this.phase = VaultUnlockPhase.locked, this.grantExpiresAt}): super._();
  

@override@JsonKey() final  VaultUnlockPhase phase;
/// When the current server grant expires (`api_vault_unlock` → `expires_at`).
/// Null while locked. The list treats a grant whose expiry has passed as
/// re-locked.
@override final  DateTime? grantExpiresAt;

/// Create a copy of VaultUnlockState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$VaultUnlockStateCopyWith<_VaultUnlockState> get copyWith => __$VaultUnlockStateCopyWithImpl<_VaultUnlockState>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _VaultUnlockState&&(identical(other.phase, phase) || other.phase == phase)&&(identical(other.grantExpiresAt, grantExpiresAt) || other.grantExpiresAt == grantExpiresAt));
}


@override
int get hashCode => Object.hash(runtimeType,phase,grantExpiresAt);

@override
String toString() {
  return 'VaultUnlockState(phase: $phase, grantExpiresAt: $grantExpiresAt)';
}


}

/// @nodoc
abstract mixin class _$VaultUnlockStateCopyWith<$Res> implements $VaultUnlockStateCopyWith<$Res> {
  factory _$VaultUnlockStateCopyWith(_VaultUnlockState value, $Res Function(_VaultUnlockState) _then) = __$VaultUnlockStateCopyWithImpl;
@override @useResult
$Res call({
 VaultUnlockPhase phase, DateTime? grantExpiresAt
});




}
/// @nodoc
class __$VaultUnlockStateCopyWithImpl<$Res>
    implements _$VaultUnlockStateCopyWith<$Res> {
  __$VaultUnlockStateCopyWithImpl(this._self, this._then);

  final _VaultUnlockState _self;
  final $Res Function(_VaultUnlockState) _then;

/// Create a copy of VaultUnlockState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? phase = null,Object? grantExpiresAt = freezed,}) {
  return _then(_VaultUnlockState(
phase: null == phase ? _self.phase : phase // ignore: cast_nullable_to_non_nullable
as VaultUnlockPhase,grantExpiresAt: freezed == grantExpiresAt ? _self.grantExpiresAt : grantExpiresAt // ignore: cast_nullable_to_non_nullable
as DateTime?,
  ));
}


}

// dart format on
