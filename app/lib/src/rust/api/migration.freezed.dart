// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'migration.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$MigrationOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MigrationOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'MigrationOutcomeView()';
}


}

/// @nodoc
class $MigrationOutcomeViewCopyWith<$Res>  {
$MigrationOutcomeViewCopyWith(MigrationOutcomeView _, $Res Function(MigrationOutcomeView) __);
}


/// Adds pattern-matching-related methods to [MigrationOutcomeView].
extension MigrationOutcomeViewPatterns on MigrationOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( MigrationOutcomeView_Exported value)?  exported,TResult Function( MigrationOutcomeView_Cancelled value)?  cancelled,TResult Function( MigrationOutcomeView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case MigrationOutcomeView_Exported() when exported != null:
return exported(_that);case MigrationOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case MigrationOutcomeView_Failed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( MigrationOutcomeView_Exported value)  exported,required TResult Function( MigrationOutcomeView_Cancelled value)  cancelled,required TResult Function( MigrationOutcomeView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case MigrationOutcomeView_Exported():
return exported(_that);case MigrationOutcomeView_Cancelled():
return cancelled(_that);case MigrationOutcomeView_Failed():
return failed(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( MigrationOutcomeView_Exported value)?  exported,TResult? Function( MigrationOutcomeView_Cancelled value)?  cancelled,TResult? Function( MigrationOutcomeView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case MigrationOutcomeView_Exported() when exported != null:
return exported(_that);case MigrationOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case MigrationOutcomeView_Failed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( MigrationReportView report,  String newDirectory,  String? newFileName,  bool opened)?  exported,TResult Function()?  cancelled,TResult Function( MigrationErrorView error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case MigrationOutcomeView_Exported() when exported != null:
return exported(_that.report,_that.newDirectory,_that.newFileName,_that.opened);case MigrationOutcomeView_Cancelled() when cancelled != null:
return cancelled();case MigrationOutcomeView_Failed() when failed != null:
return failed(_that.error);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( MigrationReportView report,  String newDirectory,  String? newFileName,  bool opened)  exported,required TResult Function()  cancelled,required TResult Function( MigrationErrorView error)  failed,}) {final _that = this;
switch (_that) {
case MigrationOutcomeView_Exported():
return exported(_that.report,_that.newDirectory,_that.newFileName,_that.opened);case MigrationOutcomeView_Cancelled():
return cancelled();case MigrationOutcomeView_Failed():
return failed(_that.error);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( MigrationReportView report,  String newDirectory,  String? newFileName,  bool opened)?  exported,TResult? Function()?  cancelled,TResult? Function( MigrationErrorView error)?  failed,}) {final _that = this;
switch (_that) {
case MigrationOutcomeView_Exported() when exported != null:
return exported(_that.report,_that.newDirectory,_that.newFileName,_that.opened);case MigrationOutcomeView_Cancelled() when cancelled != null:
return cancelled();case MigrationOutcomeView_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class MigrationOutcomeView_Exported extends MigrationOutcomeView {
  const MigrationOutcomeView_Exported({required this.report, required this.newDirectory, this.newFileName, required this.opened}): super._();
  

 final  MigrationReportView report;
 final  String newDirectory;
 final  String? newFileName;
 final  bool opened;

/// Create a copy of MigrationOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MigrationOutcomeView_ExportedCopyWith<MigrationOutcomeView_Exported> get copyWith => _$MigrationOutcomeView_ExportedCopyWithImpl<MigrationOutcomeView_Exported>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MigrationOutcomeView_Exported&&(identical(other.report, report) || other.report == report)&&(identical(other.newDirectory, newDirectory) || other.newDirectory == newDirectory)&&(identical(other.newFileName, newFileName) || other.newFileName == newFileName)&&(identical(other.opened, opened) || other.opened == opened));
}


@override
int get hashCode => Object.hash(runtimeType,report,newDirectory,newFileName,opened);

@override
String toString() {
  return 'MigrationOutcomeView.exported(report: $report, newDirectory: $newDirectory, newFileName: $newFileName, opened: $opened)';
}


}

/// @nodoc
abstract mixin class $MigrationOutcomeView_ExportedCopyWith<$Res> implements $MigrationOutcomeViewCopyWith<$Res> {
  factory $MigrationOutcomeView_ExportedCopyWith(MigrationOutcomeView_Exported value, $Res Function(MigrationOutcomeView_Exported) _then) = _$MigrationOutcomeView_ExportedCopyWithImpl;
@useResult
$Res call({
 MigrationReportView report, String newDirectory, String? newFileName, bool opened
});




}
/// @nodoc
class _$MigrationOutcomeView_ExportedCopyWithImpl<$Res>
    implements $MigrationOutcomeView_ExportedCopyWith<$Res> {
  _$MigrationOutcomeView_ExportedCopyWithImpl(this._self, this._then);

  final MigrationOutcomeView_Exported _self;
  final $Res Function(MigrationOutcomeView_Exported) _then;

/// Create a copy of MigrationOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? report = null,Object? newDirectory = null,Object? newFileName = freezed,Object? opened = null,}) {
  return _then(MigrationOutcomeView_Exported(
report: null == report ? _self.report : report // ignore: cast_nullable_to_non_nullable
as MigrationReportView,newDirectory: null == newDirectory ? _self.newDirectory : newDirectory // ignore: cast_nullable_to_non_nullable
as String,newFileName: freezed == newFileName ? _self.newFileName : newFileName // ignore: cast_nullable_to_non_nullable
as String?,opened: null == opened ? _self.opened : opened // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class MigrationOutcomeView_Cancelled extends MigrationOutcomeView {
  const MigrationOutcomeView_Cancelled(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MigrationOutcomeView_Cancelled);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'MigrationOutcomeView.cancelled()';
}


}




/// @nodoc


class MigrationOutcomeView_Failed extends MigrationOutcomeView {
  const MigrationOutcomeView_Failed({required this.error}): super._();
  

 final  MigrationErrorView error;

/// Create a copy of MigrationOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MigrationOutcomeView_FailedCopyWith<MigrationOutcomeView_Failed> get copyWith => _$MigrationOutcomeView_FailedCopyWithImpl<MigrationOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MigrationOutcomeView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'MigrationOutcomeView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $MigrationOutcomeView_FailedCopyWith<$Res> implements $MigrationOutcomeViewCopyWith<$Res> {
  factory $MigrationOutcomeView_FailedCopyWith(MigrationOutcomeView_Failed value, $Res Function(MigrationOutcomeView_Failed) _then) = _$MigrationOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 MigrationErrorView error
});




}
/// @nodoc
class _$MigrationOutcomeView_FailedCopyWithImpl<$Res>
    implements $MigrationOutcomeView_FailedCopyWith<$Res> {
  _$MigrationOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final MigrationOutcomeView_Failed _self;
  final $Res Function(MigrationOutcomeView_Failed) _then;

/// Create a copy of MigrationOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(MigrationOutcomeView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as MigrationErrorView,
  ));
}


}

/// @nodoc
mixin _$MigrationPickOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MigrationPickOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'MigrationPickOutcomeView()';
}


}

/// @nodoc
class $MigrationPickOutcomeViewCopyWith<$Res>  {
$MigrationPickOutcomeViewCopyWith(MigrationPickOutcomeView _, $Res Function(MigrationPickOutcomeView) __);
}


/// Adds pattern-matching-related methods to [MigrationPickOutcomeView].
extension MigrationPickOutcomeViewPatterns on MigrationPickOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( MigrationPickOutcomeView_Staged value)?  staged,TResult Function( MigrationPickOutcomeView_Cancelled value)?  cancelled,TResult Function( MigrationPickOutcomeView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case MigrationPickOutcomeView_Staged() when staged != null:
return staged(_that);case MigrationPickOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case MigrationPickOutcomeView_Failed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( MigrationPickOutcomeView_Staged value)  staged,required TResult Function( MigrationPickOutcomeView_Cancelled value)  cancelled,required TResult Function( MigrationPickOutcomeView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case MigrationPickOutcomeView_Staged():
return staged(_that);case MigrationPickOutcomeView_Cancelled():
return cancelled(_that);case MigrationPickOutcomeView_Failed():
return failed(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( MigrationPickOutcomeView_Staged value)?  staged,TResult? Function( MigrationPickOutcomeView_Cancelled value)?  cancelled,TResult? Function( MigrationPickOutcomeView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case MigrationPickOutcomeView_Staged() when staged != null:
return staged(_that);case MigrationPickOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case MigrationPickOutcomeView_Failed() when failed != null:
return failed(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( MigrationOfferView offer)?  staged,TResult Function()?  cancelled,TResult Function( MigrationErrorView error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case MigrationPickOutcomeView_Staged() when staged != null:
return staged(_that.offer);case MigrationPickOutcomeView_Cancelled() when cancelled != null:
return cancelled();case MigrationPickOutcomeView_Failed() when failed != null:
return failed(_that.error);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( MigrationOfferView offer)  staged,required TResult Function()  cancelled,required TResult Function( MigrationErrorView error)  failed,}) {final _that = this;
switch (_that) {
case MigrationPickOutcomeView_Staged():
return staged(_that.offer);case MigrationPickOutcomeView_Cancelled():
return cancelled();case MigrationPickOutcomeView_Failed():
return failed(_that.error);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( MigrationOfferView offer)?  staged,TResult? Function()?  cancelled,TResult? Function( MigrationErrorView error)?  failed,}) {final _that = this;
switch (_that) {
case MigrationPickOutcomeView_Staged() when staged != null:
return staged(_that.offer);case MigrationPickOutcomeView_Cancelled() when cancelled != null:
return cancelled();case MigrationPickOutcomeView_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class MigrationPickOutcomeView_Staged extends MigrationPickOutcomeView {
  const MigrationPickOutcomeView_Staged({required this.offer}): super._();
  

 final  MigrationOfferView offer;

/// Create a copy of MigrationPickOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MigrationPickOutcomeView_StagedCopyWith<MigrationPickOutcomeView_Staged> get copyWith => _$MigrationPickOutcomeView_StagedCopyWithImpl<MigrationPickOutcomeView_Staged>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MigrationPickOutcomeView_Staged&&(identical(other.offer, offer) || other.offer == offer));
}


@override
int get hashCode => Object.hash(runtimeType,offer);

@override
String toString() {
  return 'MigrationPickOutcomeView.staged(offer: $offer)';
}


}

/// @nodoc
abstract mixin class $MigrationPickOutcomeView_StagedCopyWith<$Res> implements $MigrationPickOutcomeViewCopyWith<$Res> {
  factory $MigrationPickOutcomeView_StagedCopyWith(MigrationPickOutcomeView_Staged value, $Res Function(MigrationPickOutcomeView_Staged) _then) = _$MigrationPickOutcomeView_StagedCopyWithImpl;
@useResult
$Res call({
 MigrationOfferView offer
});




}
/// @nodoc
class _$MigrationPickOutcomeView_StagedCopyWithImpl<$Res>
    implements $MigrationPickOutcomeView_StagedCopyWith<$Res> {
  _$MigrationPickOutcomeView_StagedCopyWithImpl(this._self, this._then);

  final MigrationPickOutcomeView_Staged _self;
  final $Res Function(MigrationPickOutcomeView_Staged) _then;

/// Create a copy of MigrationPickOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? offer = null,}) {
  return _then(MigrationPickOutcomeView_Staged(
offer: null == offer ? _self.offer : offer // ignore: cast_nullable_to_non_nullable
as MigrationOfferView,
  ));
}


}

/// @nodoc


class MigrationPickOutcomeView_Cancelled extends MigrationPickOutcomeView {
  const MigrationPickOutcomeView_Cancelled(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MigrationPickOutcomeView_Cancelled);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'MigrationPickOutcomeView.cancelled()';
}


}




/// @nodoc


class MigrationPickOutcomeView_Failed extends MigrationPickOutcomeView {
  const MigrationPickOutcomeView_Failed({required this.error}): super._();
  

 final  MigrationErrorView error;

/// Create a copy of MigrationPickOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MigrationPickOutcomeView_FailedCopyWith<MigrationPickOutcomeView_Failed> get copyWith => _$MigrationPickOutcomeView_FailedCopyWithImpl<MigrationPickOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MigrationPickOutcomeView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'MigrationPickOutcomeView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $MigrationPickOutcomeView_FailedCopyWith<$Res> implements $MigrationPickOutcomeViewCopyWith<$Res> {
  factory $MigrationPickOutcomeView_FailedCopyWith(MigrationPickOutcomeView_Failed value, $Res Function(MigrationPickOutcomeView_Failed) _then) = _$MigrationPickOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 MigrationErrorView error
});




}
/// @nodoc
class _$MigrationPickOutcomeView_FailedCopyWithImpl<$Res>
    implements $MigrationPickOutcomeView_FailedCopyWith<$Res> {
  _$MigrationPickOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final MigrationPickOutcomeView_Failed _self;
  final $Res Function(MigrationPickOutcomeView_Failed) _then;

/// Create a copy of MigrationPickOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(MigrationPickOutcomeView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as MigrationErrorView,
  ));
}


}

// dart format on
