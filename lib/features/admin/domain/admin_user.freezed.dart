// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'admin_user.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PermissionOverride {

 String get permission;/// 'grant' | 'deny' (the DB only ever stores these two; absence == inherited).
 OverrideEffect get effect;/// Facility scope; null = a global override.
 String? get facilityId;
/// Create a copy of PermissionOverride
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PermissionOverrideCopyWith<PermissionOverride> get copyWith => _$PermissionOverrideCopyWithImpl<PermissionOverride>(this as PermissionOverride, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PermissionOverride&&(identical(other.permission, permission) || other.permission == permission)&&(identical(other.effect, effect) || other.effect == effect)&&(identical(other.facilityId, facilityId) || other.facilityId == facilityId));
}


@override
int get hashCode => Object.hash(runtimeType,permission,effect,facilityId);

@override
String toString() {
  return 'PermissionOverride(permission: $permission, effect: $effect, facilityId: $facilityId)';
}


}

/// @nodoc
abstract mixin class $PermissionOverrideCopyWith<$Res>  {
  factory $PermissionOverrideCopyWith(PermissionOverride value, $Res Function(PermissionOverride) _then) = _$PermissionOverrideCopyWithImpl;
@useResult
$Res call({
 String permission, OverrideEffect effect, String? facilityId
});




}
/// @nodoc
class _$PermissionOverrideCopyWithImpl<$Res>
    implements $PermissionOverrideCopyWith<$Res> {
  _$PermissionOverrideCopyWithImpl(this._self, this._then);

  final PermissionOverride _self;
  final $Res Function(PermissionOverride) _then;

/// Create a copy of PermissionOverride
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? permission = null,Object? effect = null,Object? facilityId = freezed,}) {
  return _then(_self.copyWith(
permission: null == permission ? _self.permission : permission // ignore: cast_nullable_to_non_nullable
as String,effect: null == effect ? _self.effect : effect // ignore: cast_nullable_to_non_nullable
as OverrideEffect,facilityId: freezed == facilityId ? _self.facilityId : facilityId // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [PermissionOverride].
extension PermissionOverridePatterns on PermissionOverride {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PermissionOverride value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PermissionOverride() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PermissionOverride value)  $default,){
final _that = this;
switch (_that) {
case _PermissionOverride():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PermissionOverride value)?  $default,){
final _that = this;
switch (_that) {
case _PermissionOverride() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String permission,  OverrideEffect effect,  String? facilityId)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PermissionOverride() when $default != null:
return $default(_that.permission,_that.effect,_that.facilityId);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String permission,  OverrideEffect effect,  String? facilityId)  $default,) {final _that = this;
switch (_that) {
case _PermissionOverride():
return $default(_that.permission,_that.effect,_that.facilityId);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String permission,  OverrideEffect effect,  String? facilityId)?  $default,) {final _that = this;
switch (_that) {
case _PermissionOverride() when $default != null:
return $default(_that.permission,_that.effect,_that.facilityId);case _:
  return null;

}
}

}

/// @nodoc


class _PermissionOverride implements PermissionOverride {
  const _PermissionOverride({required this.permission, required this.effect, this.facilityId});
  

@override final  String permission;
/// 'grant' | 'deny' (the DB only ever stores these two; absence == inherited).
@override final  OverrideEffect effect;
/// Facility scope; null = a global override.
@override final  String? facilityId;

/// Create a copy of PermissionOverride
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PermissionOverrideCopyWith<_PermissionOverride> get copyWith => __$PermissionOverrideCopyWithImpl<_PermissionOverride>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PermissionOverride&&(identical(other.permission, permission) || other.permission == permission)&&(identical(other.effect, effect) || other.effect == effect)&&(identical(other.facilityId, facilityId) || other.facilityId == facilityId));
}


@override
int get hashCode => Object.hash(runtimeType,permission,effect,facilityId);

@override
String toString() {
  return 'PermissionOverride(permission: $permission, effect: $effect, facilityId: $facilityId)';
}


}

/// @nodoc
abstract mixin class _$PermissionOverrideCopyWith<$Res> implements $PermissionOverrideCopyWith<$Res> {
  factory _$PermissionOverrideCopyWith(_PermissionOverride value, $Res Function(_PermissionOverride) _then) = __$PermissionOverrideCopyWithImpl;
@override @useResult
$Res call({
 String permission, OverrideEffect effect, String? facilityId
});




}
/// @nodoc
class __$PermissionOverrideCopyWithImpl<$Res>
    implements _$PermissionOverrideCopyWith<$Res> {
  __$PermissionOverrideCopyWithImpl(this._self, this._then);

  final _PermissionOverride _self;
  final $Res Function(_PermissionOverride) _then;

/// Create a copy of PermissionOverride
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? permission = null,Object? effect = null,Object? facilityId = freezed,}) {
  return _then(_PermissionOverride(
permission: null == permission ? _self.permission : permission // ignore: cast_nullable_to_non_nullable
as String,effect: null == effect ? _self.effect : effect // ignore: cast_nullable_to_non_nullable
as OverrideEffect,facilityId: freezed == facilityId ? _self.facilityId : facilityId // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc
mixin _$PractitionerSpecialty {

 String get code; String get display; bool get isPrimary;
/// Create a copy of PractitionerSpecialty
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PractitionerSpecialtyCopyWith<PractitionerSpecialty> get copyWith => _$PractitionerSpecialtyCopyWithImpl<PractitionerSpecialty>(this as PractitionerSpecialty, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PractitionerSpecialty&&(identical(other.code, code) || other.code == code)&&(identical(other.display, display) || other.display == display)&&(identical(other.isPrimary, isPrimary) || other.isPrimary == isPrimary));
}


@override
int get hashCode => Object.hash(runtimeType,code,display,isPrimary);

@override
String toString() {
  return 'PractitionerSpecialty(code: $code, display: $display, isPrimary: $isPrimary)';
}


}

/// @nodoc
abstract mixin class $PractitionerSpecialtyCopyWith<$Res>  {
  factory $PractitionerSpecialtyCopyWith(PractitionerSpecialty value, $Res Function(PractitionerSpecialty) _then) = _$PractitionerSpecialtyCopyWithImpl;
@useResult
$Res call({
 String code, String display, bool isPrimary
});




}
/// @nodoc
class _$PractitionerSpecialtyCopyWithImpl<$Res>
    implements $PractitionerSpecialtyCopyWith<$Res> {
  _$PractitionerSpecialtyCopyWithImpl(this._self, this._then);

  final PractitionerSpecialty _self;
  final $Res Function(PractitionerSpecialty) _then;

/// Create a copy of PractitionerSpecialty
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? code = null,Object? display = null,Object? isPrimary = null,}) {
  return _then(_self.copyWith(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as String,display: null == display ? _self.display : display // ignore: cast_nullable_to_non_nullable
as String,isPrimary: null == isPrimary ? _self.isPrimary : isPrimary // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [PractitionerSpecialty].
extension PractitionerSpecialtyPatterns on PractitionerSpecialty {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PractitionerSpecialty value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PractitionerSpecialty() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PractitionerSpecialty value)  $default,){
final _that = this;
switch (_that) {
case _PractitionerSpecialty():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PractitionerSpecialty value)?  $default,){
final _that = this;
switch (_that) {
case _PractitionerSpecialty() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String code,  String display,  bool isPrimary)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PractitionerSpecialty() when $default != null:
return $default(_that.code,_that.display,_that.isPrimary);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String code,  String display,  bool isPrimary)  $default,) {final _that = this;
switch (_that) {
case _PractitionerSpecialty():
return $default(_that.code,_that.display,_that.isPrimary);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String code,  String display,  bool isPrimary)?  $default,) {final _that = this;
switch (_that) {
case _PractitionerSpecialty() when $default != null:
return $default(_that.code,_that.display,_that.isPrimary);case _:
  return null;

}
}

}

/// @nodoc


class _PractitionerSpecialty implements PractitionerSpecialty {
  const _PractitionerSpecialty({required this.code, required this.display, this.isPrimary = false});
  

@override final  String code;
@override final  String display;
@override@JsonKey() final  bool isPrimary;

/// Create a copy of PractitionerSpecialty
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PractitionerSpecialtyCopyWith<_PractitionerSpecialty> get copyWith => __$PractitionerSpecialtyCopyWithImpl<_PractitionerSpecialty>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PractitionerSpecialty&&(identical(other.code, code) || other.code == code)&&(identical(other.display, display) || other.display == display)&&(identical(other.isPrimary, isPrimary) || other.isPrimary == isPrimary));
}


@override
int get hashCode => Object.hash(runtimeType,code,display,isPrimary);

@override
String toString() {
  return 'PractitionerSpecialty(code: $code, display: $display, isPrimary: $isPrimary)';
}


}

/// @nodoc
abstract mixin class _$PractitionerSpecialtyCopyWith<$Res> implements $PractitionerSpecialtyCopyWith<$Res> {
  factory _$PractitionerSpecialtyCopyWith(_PractitionerSpecialty value, $Res Function(_PractitionerSpecialty) _then) = __$PractitionerSpecialtyCopyWithImpl;
@override @useResult
$Res call({
 String code, String display, bool isPrimary
});




}
/// @nodoc
class __$PractitionerSpecialtyCopyWithImpl<$Res>
    implements _$PractitionerSpecialtyCopyWith<$Res> {
  __$PractitionerSpecialtyCopyWithImpl(this._self, this._then);

  final _PractitionerSpecialty _self;
  final $Res Function(_PractitionerSpecialty) _then;

/// Create a copy of PractitionerSpecialty
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? code = null,Object? display = null,Object? isPrimary = null,}) {
  return _then(_PractitionerSpecialty(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as String,display: null == display ? _self.display : display // ignore: cast_nullable_to_non_nullable
as String,isPrimary: null == isPrimary ? _self.isPrimary : isPrimary // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc
mixin _$AdminUser {

 String get id; String get email; String? get displayName;/// Coarse role (one of the 9-role model values).
 String get role;/// 'active' | 'pending'.
 String get status;/// The user's explicit per-permission overrides (grant/deny rows).
 List<PermissionOverride> get overrides;/// The role a pending user requested at signup (no-code path; may be
/// 'other'). Null once active. Drives the approval screen (D-25 refinement).
 String? get requestedRole;/// The "Other" explanation a pending user provided; null otherwise.
 String? get roleRequestReason;/// D7-10 — the specialty CODES a doctor DECLARED at sign-up, carried in the
/// same client-supplied `raw_user_meta_data` envelope as [requestedRole].
///
/// ⚠ A CLAIM, NEVER AUTHORITY. The applicant typed it; nothing downstream
/// reads it as fact. It exists so the approving admin can see what was asked
/// for and confirm or change it before committing. Unlike [requestedRole] it
/// SURVIVES approval, because api_approve_staff_member clears the request
/// columns and an admin re-opening the user should still see the
/// declaration.
 List<String> get requestedSpecialties;/// D7-10 — the specialties actually RECORDED in public.practitioner_specialties
/// today. This is the fact against which [requestedSpecialties] is a claim.
 List<PractitionerSpecialty> get specialties;
/// Create a copy of AdminUser
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AdminUserCopyWith<AdminUser> get copyWith => _$AdminUserCopyWithImpl<AdminUser>(this as AdminUser, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AdminUser&&(identical(other.id, id) || other.id == id)&&(identical(other.email, email) || other.email == email)&&(identical(other.displayName, displayName) || other.displayName == displayName)&&(identical(other.role, role) || other.role == role)&&(identical(other.status, status) || other.status == status)&&const DeepCollectionEquality().equals(other.overrides, overrides)&&(identical(other.requestedRole, requestedRole) || other.requestedRole == requestedRole)&&(identical(other.roleRequestReason, roleRequestReason) || other.roleRequestReason == roleRequestReason)&&const DeepCollectionEquality().equals(other.requestedSpecialties, requestedSpecialties)&&const DeepCollectionEquality().equals(other.specialties, specialties));
}


@override
int get hashCode => Object.hash(runtimeType,id,email,displayName,role,status,const DeepCollectionEquality().hash(overrides),requestedRole,roleRequestReason,const DeepCollectionEquality().hash(requestedSpecialties),const DeepCollectionEquality().hash(specialties));

@override
String toString() {
  return 'AdminUser(id: $id, email: $email, displayName: $displayName, role: $role, status: $status, overrides: $overrides, requestedRole: $requestedRole, roleRequestReason: $roleRequestReason, requestedSpecialties: $requestedSpecialties, specialties: $specialties)';
}


}

/// @nodoc
abstract mixin class $AdminUserCopyWith<$Res>  {
  factory $AdminUserCopyWith(AdminUser value, $Res Function(AdminUser) _then) = _$AdminUserCopyWithImpl;
@useResult
$Res call({
 String id, String email, String? displayName, String role, String status, List<PermissionOverride> overrides, String? requestedRole, String? roleRequestReason, List<String> requestedSpecialties, List<PractitionerSpecialty> specialties
});




}
/// @nodoc
class _$AdminUserCopyWithImpl<$Res>
    implements $AdminUserCopyWith<$Res> {
  _$AdminUserCopyWithImpl(this._self, this._then);

  final AdminUser _self;
  final $Res Function(AdminUser) _then;

/// Create a copy of AdminUser
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? email = null,Object? displayName = freezed,Object? role = null,Object? status = null,Object? overrides = null,Object? requestedRole = freezed,Object? roleRequestReason = freezed,Object? requestedSpecialties = null,Object? specialties = null,}) {
  return _then(_self.copyWith(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,email: null == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String,displayName: freezed == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String?,role: null == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as String,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String,overrides: null == overrides ? _self.overrides : overrides // ignore: cast_nullable_to_non_nullable
as List<PermissionOverride>,requestedRole: freezed == requestedRole ? _self.requestedRole : requestedRole // ignore: cast_nullable_to_non_nullable
as String?,roleRequestReason: freezed == roleRequestReason ? _self.roleRequestReason : roleRequestReason // ignore: cast_nullable_to_non_nullable
as String?,requestedSpecialties: null == requestedSpecialties ? _self.requestedSpecialties : requestedSpecialties // ignore: cast_nullable_to_non_nullable
as List<String>,specialties: null == specialties ? _self.specialties : specialties // ignore: cast_nullable_to_non_nullable
as List<PractitionerSpecialty>,
  ));
}

}


/// Adds pattern-matching-related methods to [AdminUser].
extension AdminUserPatterns on AdminUser {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AdminUser value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AdminUser() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AdminUser value)  $default,){
final _that = this;
switch (_that) {
case _AdminUser():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AdminUser value)?  $default,){
final _that = this;
switch (_that) {
case _AdminUser() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String email,  String? displayName,  String role,  String status,  List<PermissionOverride> overrides,  String? requestedRole,  String? roleRequestReason,  List<String> requestedSpecialties,  List<PractitionerSpecialty> specialties)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AdminUser() when $default != null:
return $default(_that.id,_that.email,_that.displayName,_that.role,_that.status,_that.overrides,_that.requestedRole,_that.roleRequestReason,_that.requestedSpecialties,_that.specialties);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String email,  String? displayName,  String role,  String status,  List<PermissionOverride> overrides,  String? requestedRole,  String? roleRequestReason,  List<String> requestedSpecialties,  List<PractitionerSpecialty> specialties)  $default,) {final _that = this;
switch (_that) {
case _AdminUser():
return $default(_that.id,_that.email,_that.displayName,_that.role,_that.status,_that.overrides,_that.requestedRole,_that.roleRequestReason,_that.requestedSpecialties,_that.specialties);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String email,  String? displayName,  String role,  String status,  List<PermissionOverride> overrides,  String? requestedRole,  String? roleRequestReason,  List<String> requestedSpecialties,  List<PractitionerSpecialty> specialties)?  $default,) {final _that = this;
switch (_that) {
case _AdminUser() when $default != null:
return $default(_that.id,_that.email,_that.displayName,_that.role,_that.status,_that.overrides,_that.requestedRole,_that.roleRequestReason,_that.requestedSpecialties,_that.specialties);case _:
  return null;

}
}

}

/// @nodoc


class _AdminUser extends AdminUser {
  const _AdminUser({required this.id, required this.email, this.displayName, required this.role, required this.status, required final  List<PermissionOverride> overrides, this.requestedRole, this.roleRequestReason, final  List<String> requestedSpecialties = const <String>[], final  List<PractitionerSpecialty> specialties = const <PractitionerSpecialty>[]}): _overrides = overrides,_requestedSpecialties = requestedSpecialties,_specialties = specialties,super._();
  

@override final  String id;
@override final  String email;
@override final  String? displayName;
/// Coarse role (one of the 9-role model values).
@override final  String role;
/// 'active' | 'pending'.
@override final  String status;
/// The user's explicit per-permission overrides (grant/deny rows).
 final  List<PermissionOverride> _overrides;
/// The user's explicit per-permission overrides (grant/deny rows).
@override List<PermissionOverride> get overrides {
  if (_overrides is EqualUnmodifiableListView) return _overrides;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_overrides);
}

/// The role a pending user requested at signup (no-code path; may be
/// 'other'). Null once active. Drives the approval screen (D-25 refinement).
@override final  String? requestedRole;
/// The "Other" explanation a pending user provided; null otherwise.
@override final  String? roleRequestReason;
/// D7-10 — the specialty CODES a doctor DECLARED at sign-up, carried in the
/// same client-supplied `raw_user_meta_data` envelope as [requestedRole].
///
/// ⚠ A CLAIM, NEVER AUTHORITY. The applicant typed it; nothing downstream
/// reads it as fact. It exists so the approving admin can see what was asked
/// for and confirm or change it before committing. Unlike [requestedRole] it
/// SURVIVES approval, because api_approve_staff_member clears the request
/// columns and an admin re-opening the user should still see the
/// declaration.
 final  List<String> _requestedSpecialties;
/// D7-10 — the specialty CODES a doctor DECLARED at sign-up, carried in the
/// same client-supplied `raw_user_meta_data` envelope as [requestedRole].
///
/// ⚠ A CLAIM, NEVER AUTHORITY. The applicant typed it; nothing downstream
/// reads it as fact. It exists so the approving admin can see what was asked
/// for and confirm or change it before committing. Unlike [requestedRole] it
/// SURVIVES approval, because api_approve_staff_member clears the request
/// columns and an admin re-opening the user should still see the
/// declaration.
@override@JsonKey() List<String> get requestedSpecialties {
  if (_requestedSpecialties is EqualUnmodifiableListView) return _requestedSpecialties;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_requestedSpecialties);
}

/// D7-10 — the specialties actually RECORDED in public.practitioner_specialties
/// today. This is the fact against which [requestedSpecialties] is a claim.
 final  List<PractitionerSpecialty> _specialties;
/// D7-10 — the specialties actually RECORDED in public.practitioner_specialties
/// today. This is the fact against which [requestedSpecialties] is a claim.
@override@JsonKey() List<PractitionerSpecialty> get specialties {
  if (_specialties is EqualUnmodifiableListView) return _specialties;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_specialties);
}


/// Create a copy of AdminUser
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AdminUserCopyWith<_AdminUser> get copyWith => __$AdminUserCopyWithImpl<_AdminUser>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _AdminUser&&(identical(other.id, id) || other.id == id)&&(identical(other.email, email) || other.email == email)&&(identical(other.displayName, displayName) || other.displayName == displayName)&&(identical(other.role, role) || other.role == role)&&(identical(other.status, status) || other.status == status)&&const DeepCollectionEquality().equals(other._overrides, _overrides)&&(identical(other.requestedRole, requestedRole) || other.requestedRole == requestedRole)&&(identical(other.roleRequestReason, roleRequestReason) || other.roleRequestReason == roleRequestReason)&&const DeepCollectionEquality().equals(other._requestedSpecialties, _requestedSpecialties)&&const DeepCollectionEquality().equals(other._specialties, _specialties));
}


@override
int get hashCode => Object.hash(runtimeType,id,email,displayName,role,status,const DeepCollectionEquality().hash(_overrides),requestedRole,roleRequestReason,const DeepCollectionEquality().hash(_requestedSpecialties),const DeepCollectionEquality().hash(_specialties));

@override
String toString() {
  return 'AdminUser(id: $id, email: $email, displayName: $displayName, role: $role, status: $status, overrides: $overrides, requestedRole: $requestedRole, roleRequestReason: $roleRequestReason, requestedSpecialties: $requestedSpecialties, specialties: $specialties)';
}


}

/// @nodoc
abstract mixin class _$AdminUserCopyWith<$Res> implements $AdminUserCopyWith<$Res> {
  factory _$AdminUserCopyWith(_AdminUser value, $Res Function(_AdminUser) _then) = __$AdminUserCopyWithImpl;
@override @useResult
$Res call({
 String id, String email, String? displayName, String role, String status, List<PermissionOverride> overrides, String? requestedRole, String? roleRequestReason, List<String> requestedSpecialties, List<PractitionerSpecialty> specialties
});




}
/// @nodoc
class __$AdminUserCopyWithImpl<$Res>
    implements _$AdminUserCopyWith<$Res> {
  __$AdminUserCopyWithImpl(this._self, this._then);

  final _AdminUser _self;
  final $Res Function(_AdminUser) _then;

/// Create a copy of AdminUser
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? email = null,Object? displayName = freezed,Object? role = null,Object? status = null,Object? overrides = null,Object? requestedRole = freezed,Object? roleRequestReason = freezed,Object? requestedSpecialties = null,Object? specialties = null,}) {
  return _then(_AdminUser(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,email: null == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String,displayName: freezed == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String?,role: null == role ? _self.role : role // ignore: cast_nullable_to_non_nullable
as String,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as String,overrides: null == overrides ? _self._overrides : overrides // ignore: cast_nullable_to_non_nullable
as List<PermissionOverride>,requestedRole: freezed == requestedRole ? _self.requestedRole : requestedRole // ignore: cast_nullable_to_non_nullable
as String?,roleRequestReason: freezed == roleRequestReason ? _self.roleRequestReason : roleRequestReason // ignore: cast_nullable_to_non_nullable
as String?,requestedSpecialties: null == requestedSpecialties ? _self._requestedSpecialties : requestedSpecialties // ignore: cast_nullable_to_non_nullable
as List<String>,specialties: null == specialties ? _self._specialties : specialties // ignore: cast_nullable_to_non_nullable
as List<PractitionerSpecialty>,
  ));
}


}

// dart format on
