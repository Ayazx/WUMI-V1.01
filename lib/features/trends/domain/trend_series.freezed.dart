// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'trend_series.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$TrendSummary {

/// The metric's code (`code_code`, e.g. LOINC 8867-4). The grid card key and
/// the `:metric` route param; also the `p_code` for the series RPC.
 String get codeCode;/// The already-resolved human label (`code_display`, e.g. "Heart rate").
 String get codeDisplay;/// The unit the readings are in (`value_unit`, e.g. "beats/min"). Part of the
/// grouping key (Pitfall 5 — same-unit only) and the series `p_unit`.
 String get valueUnit;/// How many readings back this metric (`reading_count`, always ≥2 here — the
/// projection filters `HAVING count(*) >= 2`).
 int get readingCount;/// The most-recent reading value (`latest_value`) — the card headline.
 double get latestValue;/// When the most-recent reading occurred (`latest_at`). Nullable defensively.
 DateTime? get latestAt;/// The seeded normal-band LOWER bound (`normal_low`) from
/// `public.reference_ranges`, or null when this metric has no seeded band
/// (e.g. body weight is trend-only — it still charts, just without a band).
 double? get normalLow;/// The seeded normal-band UPPER bound (`normal_high`), nullable (see above).
 double? get normalHigh;/// The metric's ordered readings (`recent_points`, ascending time) so the
/// grid card + the Home tiles draw a real dot-free sparkline from the SAME
/// round-trip — never a stub number (ENGINEERING.md §2). Empty only defensively.
 List<TrendPoint> get recentPoints;
/// Create a copy of TrendSummary
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TrendSummaryCopyWith<TrendSummary> get copyWith => _$TrendSummaryCopyWithImpl<TrendSummary>(this as TrendSummary, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TrendSummary&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.codeDisplay, codeDisplay) || other.codeDisplay == codeDisplay)&&(identical(other.valueUnit, valueUnit) || other.valueUnit == valueUnit)&&(identical(other.readingCount, readingCount) || other.readingCount == readingCount)&&(identical(other.latestValue, latestValue) || other.latestValue == latestValue)&&(identical(other.latestAt, latestAt) || other.latestAt == latestAt)&&(identical(other.normalLow, normalLow) || other.normalLow == normalLow)&&(identical(other.normalHigh, normalHigh) || other.normalHigh == normalHigh)&&const DeepCollectionEquality().equals(other.recentPoints, recentPoints));
}


@override
int get hashCode => Object.hash(runtimeType,codeCode,codeDisplay,valueUnit,readingCount,latestValue,latestAt,normalLow,normalHigh,const DeepCollectionEquality().hash(recentPoints));

@override
String toString() {
  return 'TrendSummary(codeCode: $codeCode, codeDisplay: $codeDisplay, valueUnit: $valueUnit, readingCount: $readingCount, latestValue: $latestValue, latestAt: $latestAt, normalLow: $normalLow, normalHigh: $normalHigh, recentPoints: $recentPoints)';
}


}

/// @nodoc
abstract mixin class $TrendSummaryCopyWith<$Res>  {
  factory $TrendSummaryCopyWith(TrendSummary value, $Res Function(TrendSummary) _then) = _$TrendSummaryCopyWithImpl;
@useResult
$Res call({
 String codeCode, String codeDisplay, String valueUnit, int readingCount, double latestValue, DateTime? latestAt, double? normalLow, double? normalHigh, List<TrendPoint> recentPoints
});




}
/// @nodoc
class _$TrendSummaryCopyWithImpl<$Res>
    implements $TrendSummaryCopyWith<$Res> {
  _$TrendSummaryCopyWithImpl(this._self, this._then);

  final TrendSummary _self;
  final $Res Function(TrendSummary) _then;

/// Create a copy of TrendSummary
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? codeCode = null,Object? codeDisplay = null,Object? valueUnit = null,Object? readingCount = null,Object? latestValue = null,Object? latestAt = freezed,Object? normalLow = freezed,Object? normalHigh = freezed,Object? recentPoints = null,}) {
  return _then(_self.copyWith(
codeCode: null == codeCode ? _self.codeCode : codeCode // ignore: cast_nullable_to_non_nullable
as String,codeDisplay: null == codeDisplay ? _self.codeDisplay : codeDisplay // ignore: cast_nullable_to_non_nullable
as String,valueUnit: null == valueUnit ? _self.valueUnit : valueUnit // ignore: cast_nullable_to_non_nullable
as String,readingCount: null == readingCount ? _self.readingCount : readingCount // ignore: cast_nullable_to_non_nullable
as int,latestValue: null == latestValue ? _self.latestValue : latestValue // ignore: cast_nullable_to_non_nullable
as double,latestAt: freezed == latestAt ? _self.latestAt : latestAt // ignore: cast_nullable_to_non_nullable
as DateTime?,normalLow: freezed == normalLow ? _self.normalLow : normalLow // ignore: cast_nullable_to_non_nullable
as double?,normalHigh: freezed == normalHigh ? _self.normalHigh : normalHigh // ignore: cast_nullable_to_non_nullable
as double?,recentPoints: null == recentPoints ? _self.recentPoints : recentPoints // ignore: cast_nullable_to_non_nullable
as List<TrendPoint>,
  ));
}

}


/// Adds pattern-matching-related methods to [TrendSummary].
extension TrendSummaryPatterns on TrendSummary {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TrendSummary value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TrendSummary() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TrendSummary value)  $default,){
final _that = this;
switch (_that) {
case _TrendSummary():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TrendSummary value)?  $default,){
final _that = this;
switch (_that) {
case _TrendSummary() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String codeCode,  String codeDisplay,  String valueUnit,  int readingCount,  double latestValue,  DateTime? latestAt,  double? normalLow,  double? normalHigh,  List<TrendPoint> recentPoints)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TrendSummary() when $default != null:
return $default(_that.codeCode,_that.codeDisplay,_that.valueUnit,_that.readingCount,_that.latestValue,_that.latestAt,_that.normalLow,_that.normalHigh,_that.recentPoints);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String codeCode,  String codeDisplay,  String valueUnit,  int readingCount,  double latestValue,  DateTime? latestAt,  double? normalLow,  double? normalHigh,  List<TrendPoint> recentPoints)  $default,) {final _that = this;
switch (_that) {
case _TrendSummary():
return $default(_that.codeCode,_that.codeDisplay,_that.valueUnit,_that.readingCount,_that.latestValue,_that.latestAt,_that.normalLow,_that.normalHigh,_that.recentPoints);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String codeCode,  String codeDisplay,  String valueUnit,  int readingCount,  double latestValue,  DateTime? latestAt,  double? normalLow,  double? normalHigh,  List<TrendPoint> recentPoints)?  $default,) {final _that = this;
switch (_that) {
case _TrendSummary() when $default != null:
return $default(_that.codeCode,_that.codeDisplay,_that.valueUnit,_that.readingCount,_that.latestValue,_that.latestAt,_that.normalLow,_that.normalHigh,_that.recentPoints);case _:
  return null;

}
}

}

/// @nodoc


class _TrendSummary extends TrendSummary {
  const _TrendSummary({required this.codeCode, required this.codeDisplay, required this.valueUnit, required this.readingCount, required this.latestValue, this.latestAt, this.normalLow, this.normalHigh, final  List<TrendPoint> recentPoints = const <TrendPoint>[]}): _recentPoints = recentPoints,super._();
  

/// The metric's code (`code_code`, e.g. LOINC 8867-4). The grid card key and
/// the `:metric` route param; also the `p_code` for the series RPC.
@override final  String codeCode;
/// The already-resolved human label (`code_display`, e.g. "Heart rate").
@override final  String codeDisplay;
/// The unit the readings are in (`value_unit`, e.g. "beats/min"). Part of the
/// grouping key (Pitfall 5 — same-unit only) and the series `p_unit`.
@override final  String valueUnit;
/// How many readings back this metric (`reading_count`, always ≥2 here — the
/// projection filters `HAVING count(*) >= 2`).
@override final  int readingCount;
/// The most-recent reading value (`latest_value`) — the card headline.
@override final  double latestValue;
/// When the most-recent reading occurred (`latest_at`). Nullable defensively.
@override final  DateTime? latestAt;
/// The seeded normal-band LOWER bound (`normal_low`) from
/// `public.reference_ranges`, or null when this metric has no seeded band
/// (e.g. body weight is trend-only — it still charts, just without a band).
@override final  double? normalLow;
/// The seeded normal-band UPPER bound (`normal_high`), nullable (see above).
@override final  double? normalHigh;
/// The metric's ordered readings (`recent_points`, ascending time) so the
/// grid card + the Home tiles draw a real dot-free sparkline from the SAME
/// round-trip — never a stub number (ENGINEERING.md §2). Empty only defensively.
 final  List<TrendPoint> _recentPoints;
/// The metric's ordered readings (`recent_points`, ascending time) so the
/// grid card + the Home tiles draw a real dot-free sparkline from the SAME
/// round-trip — never a stub number (ENGINEERING.md §2). Empty only defensively.
@override@JsonKey() List<TrendPoint> get recentPoints {
  if (_recentPoints is EqualUnmodifiableListView) return _recentPoints;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_recentPoints);
}


/// Create a copy of TrendSummary
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TrendSummaryCopyWith<_TrendSummary> get copyWith => __$TrendSummaryCopyWithImpl<_TrendSummary>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _TrendSummary&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.codeDisplay, codeDisplay) || other.codeDisplay == codeDisplay)&&(identical(other.valueUnit, valueUnit) || other.valueUnit == valueUnit)&&(identical(other.readingCount, readingCount) || other.readingCount == readingCount)&&(identical(other.latestValue, latestValue) || other.latestValue == latestValue)&&(identical(other.latestAt, latestAt) || other.latestAt == latestAt)&&(identical(other.normalLow, normalLow) || other.normalLow == normalLow)&&(identical(other.normalHigh, normalHigh) || other.normalHigh == normalHigh)&&const DeepCollectionEquality().equals(other._recentPoints, _recentPoints));
}


@override
int get hashCode => Object.hash(runtimeType,codeCode,codeDisplay,valueUnit,readingCount,latestValue,latestAt,normalLow,normalHigh,const DeepCollectionEquality().hash(_recentPoints));

@override
String toString() {
  return 'TrendSummary(codeCode: $codeCode, codeDisplay: $codeDisplay, valueUnit: $valueUnit, readingCount: $readingCount, latestValue: $latestValue, latestAt: $latestAt, normalLow: $normalLow, normalHigh: $normalHigh, recentPoints: $recentPoints)';
}


}

/// @nodoc
abstract mixin class _$TrendSummaryCopyWith<$Res> implements $TrendSummaryCopyWith<$Res> {
  factory _$TrendSummaryCopyWith(_TrendSummary value, $Res Function(_TrendSummary) _then) = __$TrendSummaryCopyWithImpl;
@override @useResult
$Res call({
 String codeCode, String codeDisplay, String valueUnit, int readingCount, double latestValue, DateTime? latestAt, double? normalLow, double? normalHigh, List<TrendPoint> recentPoints
});




}
/// @nodoc
class __$TrendSummaryCopyWithImpl<$Res>
    implements _$TrendSummaryCopyWith<$Res> {
  __$TrendSummaryCopyWithImpl(this._self, this._then);

  final _TrendSummary _self;
  final $Res Function(_TrendSummary) _then;

/// Create a copy of TrendSummary
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? codeCode = null,Object? codeDisplay = null,Object? valueUnit = null,Object? readingCount = null,Object? latestValue = null,Object? latestAt = freezed,Object? normalLow = freezed,Object? normalHigh = freezed,Object? recentPoints = null,}) {
  return _then(_TrendSummary(
codeCode: null == codeCode ? _self.codeCode : codeCode // ignore: cast_nullable_to_non_nullable
as String,codeDisplay: null == codeDisplay ? _self.codeDisplay : codeDisplay // ignore: cast_nullable_to_non_nullable
as String,valueUnit: null == valueUnit ? _self.valueUnit : valueUnit // ignore: cast_nullable_to_non_nullable
as String,readingCount: null == readingCount ? _self.readingCount : readingCount // ignore: cast_nullable_to_non_nullable
as int,latestValue: null == latestValue ? _self.latestValue : latestValue // ignore: cast_nullable_to_non_nullable
as double,latestAt: freezed == latestAt ? _self.latestAt : latestAt // ignore: cast_nullable_to_non_nullable
as DateTime?,normalLow: freezed == normalLow ? _self.normalLow : normalLow // ignore: cast_nullable_to_non_nullable
as double?,normalHigh: freezed == normalHigh ? _self.normalHigh : normalHigh // ignore: cast_nullable_to_non_nullable
as double?,recentPoints: null == recentPoints ? _self._recentPoints : recentPoints // ignore: cast_nullable_to_non_nullable
as List<TrendPoint>,
  ));
}


}

/// @nodoc
mixin _$TrendPoint {

/// When this reading occurred (`occurred_at`). Nullable defensively; a
/// null-timestamp point is dropped by the chart (it can't be placed on the
/// time axis) rather than crashing the series.
 DateTime? get occurredAt;/// The numeric reading (`value`).
 double get value;
/// Create a copy of TrendPoint
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TrendPointCopyWith<TrendPoint> get copyWith => _$TrendPointCopyWithImpl<TrendPoint>(this as TrendPoint, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TrendPoint&&(identical(other.occurredAt, occurredAt) || other.occurredAt == occurredAt)&&(identical(other.value, value) || other.value == value));
}


@override
int get hashCode => Object.hash(runtimeType,occurredAt,value);

@override
String toString() {
  return 'TrendPoint(occurredAt: $occurredAt, value: $value)';
}


}

/// @nodoc
abstract mixin class $TrendPointCopyWith<$Res>  {
  factory $TrendPointCopyWith(TrendPoint value, $Res Function(TrendPoint) _then) = _$TrendPointCopyWithImpl;
@useResult
$Res call({
 DateTime? occurredAt, double value
});




}
/// @nodoc
class _$TrendPointCopyWithImpl<$Res>
    implements $TrendPointCopyWith<$Res> {
  _$TrendPointCopyWithImpl(this._self, this._then);

  final TrendPoint _self;
  final $Res Function(TrendPoint) _then;

/// Create a copy of TrendPoint
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? occurredAt = freezed,Object? value = null,}) {
  return _then(_self.copyWith(
occurredAt: freezed == occurredAt ? _self.occurredAt : occurredAt // ignore: cast_nullable_to_non_nullable
as DateTime?,value: null == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as double,
  ));
}

}


/// Adds pattern-matching-related methods to [TrendPoint].
extension TrendPointPatterns on TrendPoint {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TrendPoint value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TrendPoint() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TrendPoint value)  $default,){
final _that = this;
switch (_that) {
case _TrendPoint():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TrendPoint value)?  $default,){
final _that = this;
switch (_that) {
case _TrendPoint() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( DateTime? occurredAt,  double value)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TrendPoint() when $default != null:
return $default(_that.occurredAt,_that.value);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( DateTime? occurredAt,  double value)  $default,) {final _that = this;
switch (_that) {
case _TrendPoint():
return $default(_that.occurredAt,_that.value);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( DateTime? occurredAt,  double value)?  $default,) {final _that = this;
switch (_that) {
case _TrendPoint() when $default != null:
return $default(_that.occurredAt,_that.value);case _:
  return null;

}
}

}

/// @nodoc


class _TrendPoint extends TrendPoint {
  const _TrendPoint({this.occurredAt, required this.value}): super._();
  

/// When this reading occurred (`occurred_at`). Nullable defensively; a
/// null-timestamp point is dropped by the chart (it can't be placed on the
/// time axis) rather than crashing the series.
@override final  DateTime? occurredAt;
/// The numeric reading (`value`).
@override final  double value;

/// Create a copy of TrendPoint
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TrendPointCopyWith<_TrendPoint> get copyWith => __$TrendPointCopyWithImpl<_TrendPoint>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _TrendPoint&&(identical(other.occurredAt, occurredAt) || other.occurredAt == occurredAt)&&(identical(other.value, value) || other.value == value));
}


@override
int get hashCode => Object.hash(runtimeType,occurredAt,value);

@override
String toString() {
  return 'TrendPoint(occurredAt: $occurredAt, value: $value)';
}


}

/// @nodoc
abstract mixin class _$TrendPointCopyWith<$Res> implements $TrendPointCopyWith<$Res> {
  factory _$TrendPointCopyWith(_TrendPoint value, $Res Function(_TrendPoint) _then) = __$TrendPointCopyWithImpl;
@override @useResult
$Res call({
 DateTime? occurredAt, double value
});




}
/// @nodoc
class __$TrendPointCopyWithImpl<$Res>
    implements _$TrendPointCopyWith<$Res> {
  __$TrendPointCopyWithImpl(this._self, this._then);

  final _TrendPoint _self;
  final $Res Function(_TrendPoint) _then;

/// Create a copy of TrendPoint
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? occurredAt = freezed,Object? value = null,}) {
  return _then(_TrendPoint(
occurredAt: freezed == occurredAt ? _self.occurredAt : occurredAt // ignore: cast_nullable_to_non_nullable
as DateTime?,value: null == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc
mixin _$TrendSeries {

/// The metric code (`code_code`) this series is for.
 String get codeCode;/// The unit (`value_unit`) — for axis/stat labels.
 String get valueUnit;/// The ordered readings (ascending time — the chart plots left→right).
 List<TrendPoint> get points;/// The band bounds (`normal_low`/`normal_high`) — nullable (band-less
/// metrics still return a series). Drive the reference band + out-of-range.
 double? get normalLow; double? get normalHigh;/// The series aggregates (`low`/`avg`/`high`) for the stats row. Nullable
/// when the series is empty.
 double? get low; double? get avg; double? get high;
/// Create a copy of TrendSeries
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TrendSeriesCopyWith<TrendSeries> get copyWith => _$TrendSeriesCopyWithImpl<TrendSeries>(this as TrendSeries, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TrendSeries&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.valueUnit, valueUnit) || other.valueUnit == valueUnit)&&const DeepCollectionEquality().equals(other.points, points)&&(identical(other.normalLow, normalLow) || other.normalLow == normalLow)&&(identical(other.normalHigh, normalHigh) || other.normalHigh == normalHigh)&&(identical(other.low, low) || other.low == low)&&(identical(other.avg, avg) || other.avg == avg)&&(identical(other.high, high) || other.high == high));
}


@override
int get hashCode => Object.hash(runtimeType,codeCode,valueUnit,const DeepCollectionEquality().hash(points),normalLow,normalHigh,low,avg,high);

@override
String toString() {
  return 'TrendSeries(codeCode: $codeCode, valueUnit: $valueUnit, points: $points, normalLow: $normalLow, normalHigh: $normalHigh, low: $low, avg: $avg, high: $high)';
}


}

/// @nodoc
abstract mixin class $TrendSeriesCopyWith<$Res>  {
  factory $TrendSeriesCopyWith(TrendSeries value, $Res Function(TrendSeries) _then) = _$TrendSeriesCopyWithImpl;
@useResult
$Res call({
 String codeCode, String valueUnit, List<TrendPoint> points, double? normalLow, double? normalHigh, double? low, double? avg, double? high
});




}
/// @nodoc
class _$TrendSeriesCopyWithImpl<$Res>
    implements $TrendSeriesCopyWith<$Res> {
  _$TrendSeriesCopyWithImpl(this._self, this._then);

  final TrendSeries _self;
  final $Res Function(TrendSeries) _then;

/// Create a copy of TrendSeries
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? codeCode = null,Object? valueUnit = null,Object? points = null,Object? normalLow = freezed,Object? normalHigh = freezed,Object? low = freezed,Object? avg = freezed,Object? high = freezed,}) {
  return _then(_self.copyWith(
codeCode: null == codeCode ? _self.codeCode : codeCode // ignore: cast_nullable_to_non_nullable
as String,valueUnit: null == valueUnit ? _self.valueUnit : valueUnit // ignore: cast_nullable_to_non_nullable
as String,points: null == points ? _self.points : points // ignore: cast_nullable_to_non_nullable
as List<TrendPoint>,normalLow: freezed == normalLow ? _self.normalLow : normalLow // ignore: cast_nullable_to_non_nullable
as double?,normalHigh: freezed == normalHigh ? _self.normalHigh : normalHigh // ignore: cast_nullable_to_non_nullable
as double?,low: freezed == low ? _self.low : low // ignore: cast_nullable_to_non_nullable
as double?,avg: freezed == avg ? _self.avg : avg // ignore: cast_nullable_to_non_nullable
as double?,high: freezed == high ? _self.high : high // ignore: cast_nullable_to_non_nullable
as double?,
  ));
}

}


/// Adds pattern-matching-related methods to [TrendSeries].
extension TrendSeriesPatterns on TrendSeries {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TrendSeries value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TrendSeries() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TrendSeries value)  $default,){
final _that = this;
switch (_that) {
case _TrendSeries():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TrendSeries value)?  $default,){
final _that = this;
switch (_that) {
case _TrendSeries() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String codeCode,  String valueUnit,  List<TrendPoint> points,  double? normalLow,  double? normalHigh,  double? low,  double? avg,  double? high)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TrendSeries() when $default != null:
return $default(_that.codeCode,_that.valueUnit,_that.points,_that.normalLow,_that.normalHigh,_that.low,_that.avg,_that.high);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String codeCode,  String valueUnit,  List<TrendPoint> points,  double? normalLow,  double? normalHigh,  double? low,  double? avg,  double? high)  $default,) {final _that = this;
switch (_that) {
case _TrendSeries():
return $default(_that.codeCode,_that.valueUnit,_that.points,_that.normalLow,_that.normalHigh,_that.low,_that.avg,_that.high);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String codeCode,  String valueUnit,  List<TrendPoint> points,  double? normalLow,  double? normalHigh,  double? low,  double? avg,  double? high)?  $default,) {final _that = this;
switch (_that) {
case _TrendSeries() when $default != null:
return $default(_that.codeCode,_that.valueUnit,_that.points,_that.normalLow,_that.normalHigh,_that.low,_that.avg,_that.high);case _:
  return null;

}
}

}

/// @nodoc


class _TrendSeries extends TrendSeries {
  const _TrendSeries({required this.codeCode, required this.valueUnit, required final  List<TrendPoint> points, this.normalLow, this.normalHigh, this.low, this.avg, this.high}): _points = points,super._();
  

/// The metric code (`code_code`) this series is for.
@override final  String codeCode;
/// The unit (`value_unit`) — for axis/stat labels.
@override final  String valueUnit;
/// The ordered readings (ascending time — the chart plots left→right).
 final  List<TrendPoint> _points;
/// The ordered readings (ascending time — the chart plots left→right).
@override List<TrendPoint> get points {
  if (_points is EqualUnmodifiableListView) return _points;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_points);
}

/// The band bounds (`normal_low`/`normal_high`) — nullable (band-less
/// metrics still return a series). Drive the reference band + out-of-range.
@override final  double? normalLow;
@override final  double? normalHigh;
/// The series aggregates (`low`/`avg`/`high`) for the stats row. Nullable
/// when the series is empty.
@override final  double? low;
@override final  double? avg;
@override final  double? high;

/// Create a copy of TrendSeries
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TrendSeriesCopyWith<_TrendSeries> get copyWith => __$TrendSeriesCopyWithImpl<_TrendSeries>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _TrendSeries&&(identical(other.codeCode, codeCode) || other.codeCode == codeCode)&&(identical(other.valueUnit, valueUnit) || other.valueUnit == valueUnit)&&const DeepCollectionEquality().equals(other._points, _points)&&(identical(other.normalLow, normalLow) || other.normalLow == normalLow)&&(identical(other.normalHigh, normalHigh) || other.normalHigh == normalHigh)&&(identical(other.low, low) || other.low == low)&&(identical(other.avg, avg) || other.avg == avg)&&(identical(other.high, high) || other.high == high));
}


@override
int get hashCode => Object.hash(runtimeType,codeCode,valueUnit,const DeepCollectionEquality().hash(_points),normalLow,normalHigh,low,avg,high);

@override
String toString() {
  return 'TrendSeries(codeCode: $codeCode, valueUnit: $valueUnit, points: $points, normalLow: $normalLow, normalHigh: $normalHigh, low: $low, avg: $avg, high: $high)';
}


}

/// @nodoc
abstract mixin class _$TrendSeriesCopyWith<$Res> implements $TrendSeriesCopyWith<$Res> {
  factory _$TrendSeriesCopyWith(_TrendSeries value, $Res Function(_TrendSeries) _then) = __$TrendSeriesCopyWithImpl;
@override @useResult
$Res call({
 String codeCode, String valueUnit, List<TrendPoint> points, double? normalLow, double? normalHigh, double? low, double? avg, double? high
});




}
/// @nodoc
class __$TrendSeriesCopyWithImpl<$Res>
    implements _$TrendSeriesCopyWith<$Res> {
  __$TrendSeriesCopyWithImpl(this._self, this._then);

  final _TrendSeries _self;
  final $Res Function(_TrendSeries) _then;

/// Create a copy of TrendSeries
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? codeCode = null,Object? valueUnit = null,Object? points = null,Object? normalLow = freezed,Object? normalHigh = freezed,Object? low = freezed,Object? avg = freezed,Object? high = freezed,}) {
  return _then(_TrendSeries(
codeCode: null == codeCode ? _self.codeCode : codeCode // ignore: cast_nullable_to_non_nullable
as String,valueUnit: null == valueUnit ? _self.valueUnit : valueUnit // ignore: cast_nullable_to_non_nullable
as String,points: null == points ? _self._points : points // ignore: cast_nullable_to_non_nullable
as List<TrendPoint>,normalLow: freezed == normalLow ? _self.normalLow : normalLow // ignore: cast_nullable_to_non_nullable
as double?,normalHigh: freezed == normalHigh ? _self.normalHigh : normalHigh // ignore: cast_nullable_to_non_nullable
as double?,low: freezed == low ? _self.low : low // ignore: cast_nullable_to_non_nullable
as double?,avg: freezed == avg ? _self.avg : avg // ignore: cast_nullable_to_non_nullable
as double?,high: freezed == high ? _self.high : high // ignore: cast_nullable_to_non_nullable
as double?,
  ));
}


}

// dart format on
