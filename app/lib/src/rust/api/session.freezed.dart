// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'session.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$CreateVaultOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateVaultOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CreateVaultOutcomeView()';
}


}

/// @nodoc
class $CreateVaultOutcomeViewCopyWith<$Res>  {
$CreateVaultOutcomeViewCopyWith(CreateVaultOutcomeView _, $Res Function(CreateVaultOutcomeView) __);
}


/// Adds pattern-matching-related methods to [CreateVaultOutcomeView].
extension CreateVaultOutcomeViewPatterns on CreateVaultOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( CreateVaultOutcomeView_Created value)?  created,TResult Function( CreateVaultOutcomeView_Failed value)?  failed,TResult Function( CreateVaultOutcomeView_Cancelled value)?  cancelled,required TResult orElse(),}){
final _that = this;
switch (_that) {
case CreateVaultOutcomeView_Created() when created != null:
return created(_that);case CreateVaultOutcomeView_Failed() when failed != null:
return failed(_that);case CreateVaultOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( CreateVaultOutcomeView_Created value)  created,required TResult Function( CreateVaultOutcomeView_Failed value)  failed,required TResult Function( CreateVaultOutcomeView_Cancelled value)  cancelled,}){
final _that = this;
switch (_that) {
case CreateVaultOutcomeView_Created():
return created(_that);case CreateVaultOutcomeView_Failed():
return failed(_that);case CreateVaultOutcomeView_Cancelled():
return cancelled(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( CreateVaultOutcomeView_Created value)?  created,TResult? Function( CreateVaultOutcomeView_Failed value)?  failed,TResult? Function( CreateVaultOutcomeView_Cancelled value)?  cancelled,}){
final _that = this;
switch (_that) {
case CreateVaultOutcomeView_Created() when created != null:
return created(_that);case CreateVaultOutcomeView_Failed() when failed != null:
return failed(_that);case CreateVaultOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  created,TResult Function( OpenErrorView error,  CreatedKeyFileStateView? keyFile)?  failed,TResult Function()?  cancelled,required TResult orElse(),}) {final _that = this;
switch (_that) {
case CreateVaultOutcomeView_Created() when created != null:
return created();case CreateVaultOutcomeView_Failed() when failed != null:
return failed(_that.error,_that.keyFile);case CreateVaultOutcomeView_Cancelled() when cancelled != null:
return cancelled();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  created,required TResult Function( OpenErrorView error,  CreatedKeyFileStateView? keyFile)  failed,required TResult Function()  cancelled,}) {final _that = this;
switch (_that) {
case CreateVaultOutcomeView_Created():
return created();case CreateVaultOutcomeView_Failed():
return failed(_that.error,_that.keyFile);case CreateVaultOutcomeView_Cancelled():
return cancelled();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  created,TResult? Function( OpenErrorView error,  CreatedKeyFileStateView? keyFile)?  failed,TResult? Function()?  cancelled,}) {final _that = this;
switch (_that) {
case CreateVaultOutcomeView_Created() when created != null:
return created();case CreateVaultOutcomeView_Failed() when failed != null:
return failed(_that.error,_that.keyFile);case CreateVaultOutcomeView_Cancelled() when cancelled != null:
return cancelled();case _:
  return null;

}
}

}

/// @nodoc


class CreateVaultOutcomeView_Created extends CreateVaultOutcomeView {
  const CreateVaultOutcomeView_Created(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateVaultOutcomeView_Created);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CreateVaultOutcomeView.created()';
}


}




/// @nodoc


class CreateVaultOutcomeView_Failed extends CreateVaultOutcomeView {
  const CreateVaultOutcomeView_Failed({required this.error, this.keyFile}): super._();
  

 final  OpenErrorView error;
 final  CreatedKeyFileStateView? keyFile;

/// Create a copy of CreateVaultOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreateVaultOutcomeView_FailedCopyWith<CreateVaultOutcomeView_Failed> get copyWith => _$CreateVaultOutcomeView_FailedCopyWithImpl<CreateVaultOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateVaultOutcomeView_Failed&&(identical(other.error, error) || other.error == error)&&(identical(other.keyFile, keyFile) || other.keyFile == keyFile));
}


@override
int get hashCode => Object.hash(runtimeType,error,keyFile);

@override
String toString() {
  return 'CreateVaultOutcomeView.failed(error: $error, keyFile: $keyFile)';
}


}

/// @nodoc
abstract mixin class $CreateVaultOutcomeView_FailedCopyWith<$Res> implements $CreateVaultOutcomeViewCopyWith<$Res> {
  factory $CreateVaultOutcomeView_FailedCopyWith(CreateVaultOutcomeView_Failed value, $Res Function(CreateVaultOutcomeView_Failed) _then) = _$CreateVaultOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 OpenErrorView error, CreatedKeyFileStateView? keyFile
});


$CreatedKeyFileStateViewCopyWith<$Res>? get keyFile;

}
/// @nodoc
class _$CreateVaultOutcomeView_FailedCopyWithImpl<$Res>
    implements $CreateVaultOutcomeView_FailedCopyWith<$Res> {
  _$CreateVaultOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final CreateVaultOutcomeView_Failed _self;
  final $Res Function(CreateVaultOutcomeView_Failed) _then;

/// Create a copy of CreateVaultOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,Object? keyFile = freezed,}) {
  return _then(CreateVaultOutcomeView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as OpenErrorView,keyFile: freezed == keyFile ? _self.keyFile : keyFile // ignore: cast_nullable_to_non_nullable
as CreatedKeyFileStateView?,
  ));
}

/// Create a copy of CreateVaultOutcomeView
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$CreatedKeyFileStateViewCopyWith<$Res>? get keyFile {
    if (_self.keyFile == null) {
    return null;
  }

  return $CreatedKeyFileStateViewCopyWith<$Res>(_self.keyFile!, (value) {
    return _then(_self.copyWith(keyFile: value));
  });
}
}

/// @nodoc


class CreateVaultOutcomeView_Cancelled extends CreateVaultOutcomeView {
  const CreateVaultOutcomeView_Cancelled(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateVaultOutcomeView_Cancelled);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CreateVaultOutcomeView.cancelled()';
}


}




// dart format on
