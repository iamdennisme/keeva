// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'vault.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$LocalDirCheckView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LocalDirCheckView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'LocalDirCheckView()';
}


}

/// @nodoc
class $LocalDirCheckViewCopyWith<$Res>  {
$LocalDirCheckViewCopyWith(LocalDirCheckView _, $Res Function(LocalDirCheckView) __);
}


/// Adds pattern-matching-related methods to [LocalDirCheckView].
extension LocalDirCheckViewPatterns on LocalDirCheckView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( LocalDirCheckView_Valid value)?  valid,TResult Function( LocalDirCheckView_InstallDirectory value)?  installDirectory,TResult Function( LocalDirCheckView_NotWritable value)?  notWritable,TResult Function( LocalDirCheckView_InvalidPath value)?  invalidPath,required TResult orElse(),}){
final _that = this;
switch (_that) {
case LocalDirCheckView_Valid() when valid != null:
return valid(_that);case LocalDirCheckView_InstallDirectory() when installDirectory != null:
return installDirectory(_that);case LocalDirCheckView_NotWritable() when notWritable != null:
return notWritable(_that);case LocalDirCheckView_InvalidPath() when invalidPath != null:
return invalidPath(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( LocalDirCheckView_Valid value)  valid,required TResult Function( LocalDirCheckView_InstallDirectory value)  installDirectory,required TResult Function( LocalDirCheckView_NotWritable value)  notWritable,required TResult Function( LocalDirCheckView_InvalidPath value)  invalidPath,}){
final _that = this;
switch (_that) {
case LocalDirCheckView_Valid():
return valid(_that);case LocalDirCheckView_InstallDirectory():
return installDirectory(_that);case LocalDirCheckView_NotWritable():
return notWritable(_that);case LocalDirCheckView_InvalidPath():
return invalidPath(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( LocalDirCheckView_Valid value)?  valid,TResult? Function( LocalDirCheckView_InstallDirectory value)?  installDirectory,TResult? Function( LocalDirCheckView_NotWritable value)?  notWritable,TResult? Function( LocalDirCheckView_InvalidPath value)?  invalidPath,}){
final _that = this;
switch (_that) {
case LocalDirCheckView_Valid() when valid != null:
return valid(_that);case LocalDirCheckView_InstallDirectory() when installDirectory != null:
return installDirectory(_that);case LocalDirCheckView_NotWritable() when notWritable != null:
return notWritable(_that);case LocalDirCheckView_InvalidPath() when invalidPath != null:
return invalidPath(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String normalized)?  valid,TResult Function()?  installDirectory,TResult Function()?  notWritable,TResult Function()?  invalidPath,required TResult orElse(),}) {final _that = this;
switch (_that) {
case LocalDirCheckView_Valid() when valid != null:
return valid(_that.normalized);case LocalDirCheckView_InstallDirectory() when installDirectory != null:
return installDirectory();case LocalDirCheckView_NotWritable() when notWritable != null:
return notWritable();case LocalDirCheckView_InvalidPath() when invalidPath != null:
return invalidPath();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String normalized)  valid,required TResult Function()  installDirectory,required TResult Function()  notWritable,required TResult Function()  invalidPath,}) {final _that = this;
switch (_that) {
case LocalDirCheckView_Valid():
return valid(_that.normalized);case LocalDirCheckView_InstallDirectory():
return installDirectory();case LocalDirCheckView_NotWritable():
return notWritable();case LocalDirCheckView_InvalidPath():
return invalidPath();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String normalized)?  valid,TResult? Function()?  installDirectory,TResult? Function()?  notWritable,TResult? Function()?  invalidPath,}) {final _that = this;
switch (_that) {
case LocalDirCheckView_Valid() when valid != null:
return valid(_that.normalized);case LocalDirCheckView_InstallDirectory() when installDirectory != null:
return installDirectory();case LocalDirCheckView_NotWritable() when notWritable != null:
return notWritable();case LocalDirCheckView_InvalidPath() when invalidPath != null:
return invalidPath();case _:
  return null;

}
}

}

/// @nodoc


class LocalDirCheckView_Valid extends LocalDirCheckView {
  const LocalDirCheckView_Valid({required this.normalized}): super._();
  

 final  String normalized;

/// Create a copy of LocalDirCheckView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LocalDirCheckView_ValidCopyWith<LocalDirCheckView_Valid> get copyWith => _$LocalDirCheckView_ValidCopyWithImpl<LocalDirCheckView_Valid>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LocalDirCheckView_Valid&&(identical(other.normalized, normalized) || other.normalized == normalized));
}


@override
int get hashCode => Object.hash(runtimeType,normalized);

@override
String toString() {
  return 'LocalDirCheckView.valid(normalized: $normalized)';
}


}

/// @nodoc
abstract mixin class $LocalDirCheckView_ValidCopyWith<$Res> implements $LocalDirCheckViewCopyWith<$Res> {
  factory $LocalDirCheckView_ValidCopyWith(LocalDirCheckView_Valid value, $Res Function(LocalDirCheckView_Valid) _then) = _$LocalDirCheckView_ValidCopyWithImpl;
@useResult
$Res call({
 String normalized
});




}
/// @nodoc
class _$LocalDirCheckView_ValidCopyWithImpl<$Res>
    implements $LocalDirCheckView_ValidCopyWith<$Res> {
  _$LocalDirCheckView_ValidCopyWithImpl(this._self, this._then);

  final LocalDirCheckView_Valid _self;
  final $Res Function(LocalDirCheckView_Valid) _then;

/// Create a copy of LocalDirCheckView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? normalized = null,}) {
  return _then(LocalDirCheckView_Valid(
normalized: null == normalized ? _self.normalized : normalized // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class LocalDirCheckView_InstallDirectory extends LocalDirCheckView {
  const LocalDirCheckView_InstallDirectory(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LocalDirCheckView_InstallDirectory);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'LocalDirCheckView.installDirectory()';
}


}




/// @nodoc


class LocalDirCheckView_NotWritable extends LocalDirCheckView {
  const LocalDirCheckView_NotWritable(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LocalDirCheckView_NotWritable);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'LocalDirCheckView.notWritable()';
}


}




/// @nodoc


class LocalDirCheckView_InvalidPath extends LocalDirCheckView {
  const LocalDirCheckView_InvalidPath(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LocalDirCheckView_InvalidPath);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'LocalDirCheckView.invalidPath()';
}


}




/// @nodoc
mixin _$RelocateOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RelocateOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RelocateOutcomeView()';
}


}

/// @nodoc
class $RelocateOutcomeViewCopyWith<$Res>  {
$RelocateOutcomeViewCopyWith(RelocateOutcomeView _, $Res Function(RelocateOutcomeView) __);
}


/// Adds pattern-matching-related methods to [RelocateOutcomeView].
extension RelocateOutcomeViewPatterns on RelocateOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( RelocateOutcomeView_Relocated value)?  relocated,TResult Function( RelocateOutcomeView_Cancelled value)?  cancelled,TResult Function( RelocateOutcomeView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case RelocateOutcomeView_Relocated() when relocated != null:
return relocated(_that);case RelocateOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case RelocateOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( RelocateOutcomeView_Relocated value)  relocated,required TResult Function( RelocateOutcomeView_Cancelled value)  cancelled,required TResult Function( RelocateOutcomeView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case RelocateOutcomeView_Relocated():
return relocated(_that);case RelocateOutcomeView_Cancelled():
return cancelled(_that);case RelocateOutcomeView_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( RelocateOutcomeView_Relocated value)?  relocated,TResult? Function( RelocateOutcomeView_Cancelled value)?  cancelled,TResult? Function( RelocateOutcomeView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case RelocateOutcomeView_Relocated() when relocated != null:
return relocated(_that);case RelocateOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case RelocateOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String newDirectory,  String? newFileName)?  relocated,TResult Function()?  cancelled,TResult Function( RelocateErrorView error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case RelocateOutcomeView_Relocated() when relocated != null:
return relocated(_that.newDirectory,_that.newFileName);case RelocateOutcomeView_Cancelled() when cancelled != null:
return cancelled();case RelocateOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String newDirectory,  String? newFileName)  relocated,required TResult Function()  cancelled,required TResult Function( RelocateErrorView error)  failed,}) {final _that = this;
switch (_that) {
case RelocateOutcomeView_Relocated():
return relocated(_that.newDirectory,_that.newFileName);case RelocateOutcomeView_Cancelled():
return cancelled();case RelocateOutcomeView_Failed():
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String newDirectory,  String? newFileName)?  relocated,TResult? Function()?  cancelled,TResult? Function( RelocateErrorView error)?  failed,}) {final _that = this;
switch (_that) {
case RelocateOutcomeView_Relocated() when relocated != null:
return relocated(_that.newDirectory,_that.newFileName);case RelocateOutcomeView_Cancelled() when cancelled != null:
return cancelled();case RelocateOutcomeView_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class RelocateOutcomeView_Relocated extends RelocateOutcomeView {
  const RelocateOutcomeView_Relocated({required this.newDirectory, this.newFileName}): super._();
  

 final  String newDirectory;
 final  String? newFileName;

/// Create a copy of RelocateOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RelocateOutcomeView_RelocatedCopyWith<RelocateOutcomeView_Relocated> get copyWith => _$RelocateOutcomeView_RelocatedCopyWithImpl<RelocateOutcomeView_Relocated>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RelocateOutcomeView_Relocated&&(identical(other.newDirectory, newDirectory) || other.newDirectory == newDirectory)&&(identical(other.newFileName, newFileName) || other.newFileName == newFileName));
}


@override
int get hashCode => Object.hash(runtimeType,newDirectory,newFileName);

@override
String toString() {
  return 'RelocateOutcomeView.relocated(newDirectory: $newDirectory, newFileName: $newFileName)';
}


}

/// @nodoc
abstract mixin class $RelocateOutcomeView_RelocatedCopyWith<$Res> implements $RelocateOutcomeViewCopyWith<$Res> {
  factory $RelocateOutcomeView_RelocatedCopyWith(RelocateOutcomeView_Relocated value, $Res Function(RelocateOutcomeView_Relocated) _then) = _$RelocateOutcomeView_RelocatedCopyWithImpl;
@useResult
$Res call({
 String newDirectory, String? newFileName
});




}
/// @nodoc
class _$RelocateOutcomeView_RelocatedCopyWithImpl<$Res>
    implements $RelocateOutcomeView_RelocatedCopyWith<$Res> {
  _$RelocateOutcomeView_RelocatedCopyWithImpl(this._self, this._then);

  final RelocateOutcomeView_Relocated _self;
  final $Res Function(RelocateOutcomeView_Relocated) _then;

/// Create a copy of RelocateOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? newDirectory = null,Object? newFileName = freezed,}) {
  return _then(RelocateOutcomeView_Relocated(
newDirectory: null == newDirectory ? _self.newDirectory : newDirectory // ignore: cast_nullable_to_non_nullable
as String,newFileName: freezed == newFileName ? _self.newFileName : newFileName // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class RelocateOutcomeView_Cancelled extends RelocateOutcomeView {
  const RelocateOutcomeView_Cancelled(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RelocateOutcomeView_Cancelled);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RelocateOutcomeView.cancelled()';
}


}




/// @nodoc


class RelocateOutcomeView_Failed extends RelocateOutcomeView {
  const RelocateOutcomeView_Failed({required this.error}): super._();
  

 final  RelocateErrorView error;

/// Create a copy of RelocateOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RelocateOutcomeView_FailedCopyWith<RelocateOutcomeView_Failed> get copyWith => _$RelocateOutcomeView_FailedCopyWithImpl<RelocateOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RelocateOutcomeView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'RelocateOutcomeView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $RelocateOutcomeView_FailedCopyWith<$Res> implements $RelocateOutcomeViewCopyWith<$Res> {
  factory $RelocateOutcomeView_FailedCopyWith(RelocateOutcomeView_Failed value, $Res Function(RelocateOutcomeView_Failed) _then) = _$RelocateOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 RelocateErrorView error
});




}
/// @nodoc
class _$RelocateOutcomeView_FailedCopyWithImpl<$Res>
    implements $RelocateOutcomeView_FailedCopyWith<$Res> {
  _$RelocateOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final RelocateOutcomeView_Failed _self;
  final $Res Function(RelocateOutcomeView_Failed) _then;

/// Create a copy of RelocateOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(RelocateOutcomeView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as RelocateErrorView,
  ));
}


}

// dart format on
