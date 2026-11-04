// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'access_receipt.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$AccessReceipt {

 DateTime get ts;/// The accessor's display name ONLY (never contact info/PHI). Null when the
/// actor could not be resolved (a system action or a missing profile).
 String? get actorName;/// The accessor's role at access time (e.g. `doctor`, `nurse`) — from the
/// audit row's server-captured `actor_role`. Null when unavailable (e.g. a
/// break-glass grant row carries no role column).
 String? get actorRole;/// The accessor's facility NAME only (never its contact/address). Null when
/// the actor has no facility membership (e.g. the patient's own writes).
 String? get facilityName; AccessEventType get eventType;/// The affected table (`encounters`, `consents`, `break_glass_grants`, …) —
/// used only to pick a neutral resource label; never shown as a raw id.
 String? get tableName;/// True iff this is an emergency / break-glass access — drives the D3-24
/// HIGH-visibility CRITICAL banner chip (icon + label, never colour-only).
 bool get isBreakGlass;
/// Create a copy of AccessReceipt
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AccessReceiptCopyWith<AccessReceipt> get copyWith => _$AccessReceiptCopyWithImpl<AccessReceipt>(this as AccessReceipt, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AccessReceipt&&(identical(other.ts, ts) || other.ts == ts)&&(identical(other.actorName, actorName) || other.actorName == actorName)&&(identical(other.actorRole, actorRole) || other.actorRole == actorRole)&&(identical(other.facilityName, facilityName) || other.facilityName == facilityName)&&(identical(other.eventType, eventType) || other.eventType == eventType)&&(identical(other.tableName, tableName) || other.tableName == tableName)&&(identical(other.isBreakGlass, isBreakGlass) || other.isBreakGlass == isBreakGlass));
}


@override
int get hashCode => Object.hash(runtimeType,ts,actorName,actorRole,facilityName,eventType,tableName,isBreakGlass);

@override
String toString() {
  return 'AccessReceipt(ts: $ts, actorName: $actorName, actorRole: $actorRole, facilityName: $facilityName, eventType: $eventType, tableName: $tableName, isBreakGlass: $isBreakGlass)';
}


}

/// @nodoc
abstract mixin class $AccessReceiptCopyWith<$Res>  {
  factory $AccessReceiptCopyWith(AccessReceipt value, $Res Function(AccessReceipt) _then) = _$AccessReceiptCopyWithImpl;
@useResult
$Res call({
 DateTime ts, String? actorName, String? actorRole, String? facilityName, AccessEventType eventType, String? tableName, bool isBreakGlass
});




}
/// @nodoc
class _$AccessReceiptCopyWithImpl<$Res>
    implements $AccessReceiptCopyWith<$Res> {
  _$AccessReceiptCopyWithImpl(this._self, this._then);

  final AccessReceipt _self;
  final $Res Function(AccessReceipt) _then;

/// Create a copy of AccessReceipt
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? ts = null,Object? actorName = freezed,Object? actorRole = freezed,Object? facilityName = freezed,Object? eventType = null,Object? tableName = freezed,Object? isBreakGlass = null,}) {
  return _then(_self.copyWith(
ts: null == ts ? _self.ts : ts // ignore: cast_nullable_to_non_nullable
as DateTime,actorName: freezed == actorName ? _self.actorName : actorName // ignore: cast_nullable_to_non_nullable
as String?,actorRole: freezed == actorRole ? _self.actorRole : actorRole // ignore: cast_nullable_to_non_nullable
as String?,facilityName: freezed == facilityName ? _self.facilityName : facilityName // ignore: cast_nullable_to_non_nullable
as String?,eventType: null == eventType ? _self.eventType : eventType // ignore: cast_nullable_to_non_nullable
as AccessEventType,tableName: freezed == tableName ? _self.tableName : tableName // ignore: cast_nullable_to_non_nullable
as String?,isBreakGlass: null == isBreakGlass ? _self.isBreakGlass : isBreakGlass // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [AccessReceipt].
extension AccessReceiptPatterns on AccessReceipt {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AccessReceipt value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AccessReceipt() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AccessReceipt value)  $default,){
final _that = this;
switch (_that) {
case _AccessReceipt():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AccessReceipt value)?  $default,){
final _that = this;
switch (_that) {
case _AccessReceipt() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( DateTime ts,  String? actorName,  String? actorRole,  String? facilityName,  AccessEventType eventType,  String? tableName,  bool isBreakGlass)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AccessReceipt() when $default != null:
return $default(_that.ts,_that.actorName,_that.actorRole,_that.facilityName,_that.eventType,_that.tableName,_that.isBreakGlass);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( DateTime ts,  String? actorName,  String? actorRole,  String? facilityName,  AccessEventType eventType,  String? tableName,  bool isBreakGlass)  $default,) {final _that = this;
switch (_that) {
case _AccessReceipt():
return $default(_that.ts,_that.actorName,_that.actorRole,_that.facilityName,_that.eventType,_that.tableName,_that.isBreakGlass);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( DateTime ts,  String? actorName,  String? actorRole,  String? facilityName,  AccessEventType eventType,  String? tableName,  bool isBreakGlass)?  $default,) {final _that = this;
switch (_that) {
case _AccessReceipt() when $default != null:
return $default(_that.ts,_that.actorName,_that.actorRole,_that.facilityName,_that.eventType,_that.tableName,_that.isBreakGlass);case _:
  return null;

}
}

}

/// @nodoc


class _AccessReceipt extends AccessReceipt {
  const _AccessReceipt({required this.ts, this.actorName, this.actorRole, this.facilityName, required this.eventType, this.tableName, this.isBreakGlass = false}): super._();
  

@override final  DateTime ts;
/// The accessor's display name ONLY (never contact info/PHI). Null when the
/// actor could not be resolved (a system action or a missing profile).
@override final  String? actorName;
/// The accessor's role at access time (e.g. `doctor`, `nurse`) — from the
/// audit row's server-captured `actor_role`. Null when unavailable (e.g. a
/// break-glass grant row carries no role column).
@override final  String? actorRole;
/// The accessor's facility NAME only (never its contact/address). Null when
/// the actor has no facility membership (e.g. the patient's own writes).
@override final  String? facilityName;
@override final  AccessEventType eventType;
/// The affected table (`encounters`, `consents`, `break_glass_grants`, …) —
/// used only to pick a neutral resource label; never shown as a raw id.
@override final  String? tableName;
/// True iff this is an emergency / break-glass access — drives the D3-24
/// HIGH-visibility CRITICAL banner chip (icon + label, never colour-only).
@override@JsonKey() final  bool isBreakGlass;

/// Create a copy of AccessReceipt
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AccessReceiptCopyWith<_AccessReceipt> get copyWith => __$AccessReceiptCopyWithImpl<_AccessReceipt>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _AccessReceipt&&(identical(other.ts, ts) || other.ts == ts)&&(identical(other.actorName, actorName) || other.actorName == actorName)&&(identical(other.actorRole, actorRole) || other.actorRole == actorRole)&&(identical(other.facilityName, facilityName) || other.facilityName == facilityName)&&(identical(other.eventType, eventType) || other.eventType == eventType)&&(identical(other.tableName, tableName) || other.tableName == tableName)&&(identical(other.isBreakGlass, isBreakGlass) || other.isBreakGlass == isBreakGlass));
}


@override
int get hashCode => Object.hash(runtimeType,ts,actorName,actorRole,facilityName,eventType,tableName,isBreakGlass);

@override
String toString() {
  return 'AccessReceipt(ts: $ts, actorName: $actorName, actorRole: $actorRole, facilityName: $facilityName, eventType: $eventType, tableName: $tableName, isBreakGlass: $isBreakGlass)';
}


}

/// @nodoc
abstract mixin class _$AccessReceiptCopyWith<$Res> implements $AccessReceiptCopyWith<$Res> {
  factory _$AccessReceiptCopyWith(_AccessReceipt value, $Res Function(_AccessReceipt) _then) = __$AccessReceiptCopyWithImpl;
@override @useResult
$Res call({
 DateTime ts, String? actorName, String? actorRole, String? facilityName, AccessEventType eventType, String? tableName, bool isBreakGlass
});




}
/// @nodoc
class __$AccessReceiptCopyWithImpl<$Res>
    implements _$AccessReceiptCopyWith<$Res> {
  __$AccessReceiptCopyWithImpl(this._self, this._then);

  final _AccessReceipt _self;
  final $Res Function(_AccessReceipt) _then;

/// Create a copy of AccessReceipt
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? ts = null,Object? actorName = freezed,Object? actorRole = freezed,Object? facilityName = freezed,Object? eventType = null,Object? tableName = freezed,Object? isBreakGlass = null,}) {
  return _then(_AccessReceipt(
ts: null == ts ? _self.ts : ts // ignore: cast_nullable_to_non_nullable
as DateTime,actorName: freezed == actorName ? _self.actorName : actorName // ignore: cast_nullable_to_non_nullable
as String?,actorRole: freezed == actorRole ? _self.actorRole : actorRole // ignore: cast_nullable_to_non_nullable
as String?,facilityName: freezed == facilityName ? _self.facilityName : facilityName // ignore: cast_nullable_to_non_nullable
as String?,eventType: null == eventType ? _self.eventType : eventType // ignore: cast_nullable_to_non_nullable
as AccessEventType,tableName: freezed == tableName ? _self.tableName : tableName // ignore: cast_nullable_to_non_nullable
as String?,isBreakGlass: null == isBreakGlass ? _self.isBreakGlass : isBreakGlass // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
