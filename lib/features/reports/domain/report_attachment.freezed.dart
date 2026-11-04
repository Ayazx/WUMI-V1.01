// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'report_attachment.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ReportAttachment {

/// The attachment row's primary key (`id`) — passed to
/// `api_get_report_signed_url` to mint the signed URL, and used as the list
/// key.
 String get id;/// The human title (`title`) — e.g. "HbA1c lab report". Never a raw path.
 String get title;/// The IANA media type (`mime`) — e.g. `application/pdf`, `image/png`.
/// Drives the type icon + whether the in-app fallback renders a PDF or an
/// image. Null when the source row carried no mime.
 String? get mime;/// The file size in bytes (`size_bytes`) — shown in the row meta line
/// ("1.2 MB"). Null when unknown.
 int? get sizeBytes;/// The owning facility/organization id, if the RPC surfaces one
/// (`facility_name`/`facility_id`) — shown as the source in the row. Null
/// for a facility-less attachment. The RPC returns an id today; a
/// name-resolution join is a later concern, so the UI shows a neutral label.
 String? get facilityName;/// When the report was created (`created_at`). Nullable defensively (a row
/// with a null timestamp sorts last rather than crashing the projection).
 DateTime? get createdAt;/// The linked diagnostic report id (`diagnostic_report_id`), if any — the
/// seam to open the report's structured detail later. Null when the
/// attachment is standalone.
 String? get diagnosticReportId;
/// Create a copy of ReportAttachment
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ReportAttachmentCopyWith<ReportAttachment> get copyWith => _$ReportAttachmentCopyWithImpl<ReportAttachment>(this as ReportAttachment, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ReportAttachment&&(identical(other.id, id) || other.id == id)&&(identical(other.title, title) || other.title == title)&&(identical(other.mime, mime) || other.mime == mime)&&(identical(other.sizeBytes, sizeBytes) || other.sizeBytes == sizeBytes)&&(identical(other.facilityName, facilityName) || other.facilityName == facilityName)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt)&&(identical(other.diagnosticReportId, diagnosticReportId) || other.diagnosticReportId == diagnosticReportId));
}


@override
int get hashCode => Object.hash(runtimeType,id,title,mime,sizeBytes,facilityName,createdAt,diagnosticReportId);

@override
String toString() {
  return 'ReportAttachment(id: $id, title: $title, mime: $mime, sizeBytes: $sizeBytes, facilityName: $facilityName, createdAt: $createdAt, diagnosticReportId: $diagnosticReportId)';
}


}

/// @nodoc
abstract mixin class $ReportAttachmentCopyWith<$Res>  {
  factory $ReportAttachmentCopyWith(ReportAttachment value, $Res Function(ReportAttachment) _then) = _$ReportAttachmentCopyWithImpl;
@useResult
$Res call({
 String id, String title, String? mime, int? sizeBytes, String? facilityName, DateTime? createdAt, String? diagnosticReportId
});




}
/// @nodoc
class _$ReportAttachmentCopyWithImpl<$Res>
    implements $ReportAttachmentCopyWith<$Res> {
  _$ReportAttachmentCopyWithImpl(this._self, this._then);

  final ReportAttachment _self;
  final $Res Function(ReportAttachment) _then;

/// Create a copy of ReportAttachment
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? title = null,Object? mime = freezed,Object? sizeBytes = freezed,Object? facilityName = freezed,Object? createdAt = freezed,Object? diagnosticReportId = freezed,}) {
  return _then(_self.copyWith(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,mime: freezed == mime ? _self.mime : mime // ignore: cast_nullable_to_non_nullable
as String?,sizeBytes: freezed == sizeBytes ? _self.sizeBytes : sizeBytes // ignore: cast_nullable_to_non_nullable
as int?,facilityName: freezed == facilityName ? _self.facilityName : facilityName // ignore: cast_nullable_to_non_nullable
as String?,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,diagnosticReportId: freezed == diagnosticReportId ? _self.diagnosticReportId : diagnosticReportId // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [ReportAttachment].
extension ReportAttachmentPatterns on ReportAttachment {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ReportAttachment value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ReportAttachment() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ReportAttachment value)  $default,){
final _that = this;
switch (_that) {
case _ReportAttachment():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ReportAttachment value)?  $default,){
final _that = this;
switch (_that) {
case _ReportAttachment() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String title,  String? mime,  int? sizeBytes,  String? facilityName,  DateTime? createdAt,  String? diagnosticReportId)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ReportAttachment() when $default != null:
return $default(_that.id,_that.title,_that.mime,_that.sizeBytes,_that.facilityName,_that.createdAt,_that.diagnosticReportId);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String title,  String? mime,  int? sizeBytes,  String? facilityName,  DateTime? createdAt,  String? diagnosticReportId)  $default,) {final _that = this;
switch (_that) {
case _ReportAttachment():
return $default(_that.id,_that.title,_that.mime,_that.sizeBytes,_that.facilityName,_that.createdAt,_that.diagnosticReportId);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String title,  String? mime,  int? sizeBytes,  String? facilityName,  DateTime? createdAt,  String? diagnosticReportId)?  $default,) {final _that = this;
switch (_that) {
case _ReportAttachment() when $default != null:
return $default(_that.id,_that.title,_that.mime,_that.sizeBytes,_that.facilityName,_that.createdAt,_that.diagnosticReportId);case _:
  return null;

}
}

}

/// @nodoc


class _ReportAttachment extends ReportAttachment {
  const _ReportAttachment({required this.id, required this.title, this.mime, this.sizeBytes, this.facilityName, this.createdAt, this.diagnosticReportId}): super._();
  

/// The attachment row's primary key (`id`) — passed to
/// `api_get_report_signed_url` to mint the signed URL, and used as the list
/// key.
@override final  String id;
/// The human title (`title`) — e.g. "HbA1c lab report". Never a raw path.
@override final  String title;
/// The IANA media type (`mime`) — e.g. `application/pdf`, `image/png`.
/// Drives the type icon + whether the in-app fallback renders a PDF or an
/// image. Null when the source row carried no mime.
@override final  String? mime;
/// The file size in bytes (`size_bytes`) — shown in the row meta line
/// ("1.2 MB"). Null when unknown.
@override final  int? sizeBytes;
/// The owning facility/organization id, if the RPC surfaces one
/// (`facility_name`/`facility_id`) — shown as the source in the row. Null
/// for a facility-less attachment. The RPC returns an id today; a
/// name-resolution join is a later concern, so the UI shows a neutral label.
@override final  String? facilityName;
/// When the report was created (`created_at`). Nullable defensively (a row
/// with a null timestamp sorts last rather than crashing the projection).
@override final  DateTime? createdAt;
/// The linked diagnostic report id (`diagnostic_report_id`), if any — the
/// seam to open the report's structured detail later. Null when the
/// attachment is standalone.
@override final  String? diagnosticReportId;

/// Create a copy of ReportAttachment
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ReportAttachmentCopyWith<_ReportAttachment> get copyWith => __$ReportAttachmentCopyWithImpl<_ReportAttachment>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _ReportAttachment&&(identical(other.id, id) || other.id == id)&&(identical(other.title, title) || other.title == title)&&(identical(other.mime, mime) || other.mime == mime)&&(identical(other.sizeBytes, sizeBytes) || other.sizeBytes == sizeBytes)&&(identical(other.facilityName, facilityName) || other.facilityName == facilityName)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt)&&(identical(other.diagnosticReportId, diagnosticReportId) || other.diagnosticReportId == diagnosticReportId));
}


@override
int get hashCode => Object.hash(runtimeType,id,title,mime,sizeBytes,facilityName,createdAt,diagnosticReportId);

@override
String toString() {
  return 'ReportAttachment(id: $id, title: $title, mime: $mime, sizeBytes: $sizeBytes, facilityName: $facilityName, createdAt: $createdAt, diagnosticReportId: $diagnosticReportId)';
}


}

/// @nodoc
abstract mixin class _$ReportAttachmentCopyWith<$Res> implements $ReportAttachmentCopyWith<$Res> {
  factory _$ReportAttachmentCopyWith(_ReportAttachment value, $Res Function(_ReportAttachment) _then) = __$ReportAttachmentCopyWithImpl;
@override @useResult
$Res call({
 String id, String title, String? mime, int? sizeBytes, String? facilityName, DateTime? createdAt, String? diagnosticReportId
});




}
/// @nodoc
class __$ReportAttachmentCopyWithImpl<$Res>
    implements _$ReportAttachmentCopyWith<$Res> {
  __$ReportAttachmentCopyWithImpl(this._self, this._then);

  final _ReportAttachment _self;
  final $Res Function(_ReportAttachment) _then;

/// Create a copy of ReportAttachment
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? title = null,Object? mime = freezed,Object? sizeBytes = freezed,Object? facilityName = freezed,Object? createdAt = freezed,Object? diagnosticReportId = freezed,}) {
  return _then(_ReportAttachment(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,mime: freezed == mime ? _self.mime : mime // ignore: cast_nullable_to_non_nullable
as String?,sizeBytes: freezed == sizeBytes ? _self.sizeBytes : sizeBytes // ignore: cast_nullable_to_non_nullable
as int?,facilityName: freezed == facilityName ? _self.facilityName : facilityName // ignore: cast_nullable_to_non_nullable
as String?,createdAt: freezed == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime?,diagnosticReportId: freezed == diagnosticReportId ? _self.diagnosticReportId : diagnosticReportId // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
