// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'backup.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$BackupConfigureOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BackupConfigureOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'BackupConfigureOutcomeView()';
}


}

/// @nodoc
class $BackupConfigureOutcomeViewCopyWith<$Res>  {
$BackupConfigureOutcomeViewCopyWith(BackupConfigureOutcomeView _, $Res Function(BackupConfigureOutcomeView) __);
}


/// Adds pattern-matching-related methods to [BackupConfigureOutcomeView].
extension BackupConfigureOutcomeViewPatterns on BackupConfigureOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( BackupConfigureOutcomeView_Configured value)?  configured,TResult Function( BackupConfigureOutcomeView_Cancelled value)?  cancelled,TResult Function( BackupConfigureOutcomeView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case BackupConfigureOutcomeView_Configured() when configured != null:
return configured(_that);case BackupConfigureOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case BackupConfigureOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( BackupConfigureOutcomeView_Configured value)  configured,required TResult Function( BackupConfigureOutcomeView_Cancelled value)  cancelled,required TResult Function( BackupConfigureOutcomeView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case BackupConfigureOutcomeView_Configured():
return configured(_that);case BackupConfigureOutcomeView_Cancelled():
return cancelled(_that);case BackupConfigureOutcomeView_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( BackupConfigureOutcomeView_Configured value)?  configured,TResult? Function( BackupConfigureOutcomeView_Cancelled value)?  cancelled,TResult? Function( BackupConfigureOutcomeView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case BackupConfigureOutcomeView_Configured() when configured != null:
return configured(_that);case BackupConfigureOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case BackupConfigureOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  configured,TResult Function()?  cancelled,TResult Function( BackupErrorView error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case BackupConfigureOutcomeView_Configured() when configured != null:
return configured();case BackupConfigureOutcomeView_Cancelled() when cancelled != null:
return cancelled();case BackupConfigureOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  configured,required TResult Function()  cancelled,required TResult Function( BackupErrorView error)  failed,}) {final _that = this;
switch (_that) {
case BackupConfigureOutcomeView_Configured():
return configured();case BackupConfigureOutcomeView_Cancelled():
return cancelled();case BackupConfigureOutcomeView_Failed():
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  configured,TResult? Function()?  cancelled,TResult? Function( BackupErrorView error)?  failed,}) {final _that = this;
switch (_that) {
case BackupConfigureOutcomeView_Configured() when configured != null:
return configured();case BackupConfigureOutcomeView_Cancelled() when cancelled != null:
return cancelled();case BackupConfigureOutcomeView_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class BackupConfigureOutcomeView_Configured extends BackupConfigureOutcomeView {
  const BackupConfigureOutcomeView_Configured(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BackupConfigureOutcomeView_Configured);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'BackupConfigureOutcomeView.configured()';
}


}




/// @nodoc


class BackupConfigureOutcomeView_Cancelled extends BackupConfigureOutcomeView {
  const BackupConfigureOutcomeView_Cancelled(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BackupConfigureOutcomeView_Cancelled);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'BackupConfigureOutcomeView.cancelled()';
}


}




/// @nodoc


class BackupConfigureOutcomeView_Failed extends BackupConfigureOutcomeView {
  const BackupConfigureOutcomeView_Failed({required this.error}): super._();
  

 final  BackupErrorView error;

/// Create a copy of BackupConfigureOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BackupConfigureOutcomeView_FailedCopyWith<BackupConfigureOutcomeView_Failed> get copyWith => _$BackupConfigureOutcomeView_FailedCopyWithImpl<BackupConfigureOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BackupConfigureOutcomeView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'BackupConfigureOutcomeView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $BackupConfigureOutcomeView_FailedCopyWith<$Res> implements $BackupConfigureOutcomeViewCopyWith<$Res> {
  factory $BackupConfigureOutcomeView_FailedCopyWith(BackupConfigureOutcomeView_Failed value, $Res Function(BackupConfigureOutcomeView_Failed) _then) = _$BackupConfigureOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 BackupErrorView error
});




}
/// @nodoc
class _$BackupConfigureOutcomeView_FailedCopyWithImpl<$Res>
    implements $BackupConfigureOutcomeView_FailedCopyWith<$Res> {
  _$BackupConfigureOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final BackupConfigureOutcomeView_Failed _self;
  final $Res Function(BackupConfigureOutcomeView_Failed) _then;

/// Create a copy of BackupConfigureOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(BackupConfigureOutcomeView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as BackupErrorView,
  ));
}


}

/// @nodoc
mixin _$BackupRunOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BackupRunOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'BackupRunOutcomeView()';
}


}

/// @nodoc
class $BackupRunOutcomeViewCopyWith<$Res>  {
$BackupRunOutcomeViewCopyWith(BackupRunOutcomeView _, $Res Function(BackupRunOutcomeView) __);
}


/// Adds pattern-matching-related methods to [BackupRunOutcomeView].
extension BackupRunOutcomeViewPatterns on BackupRunOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( BackupRunOutcomeView_Completed value)?  completed,TResult Function( BackupRunOutcomeView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case BackupRunOutcomeView_Completed() when completed != null:
return completed(_that);case BackupRunOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( BackupRunOutcomeView_Completed value)  completed,required TResult Function( BackupRunOutcomeView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case BackupRunOutcomeView_Completed():
return completed(_that);case BackupRunOutcomeView_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( BackupRunOutcomeView_Completed value)?  completed,TResult? Function( BackupRunOutcomeView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case BackupRunOutcomeView_Completed() when completed != null:
return completed(_that);case BackupRunOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  completed,TResult Function( BackupFailureReasonView reason)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case BackupRunOutcomeView_Completed() when completed != null:
return completed();case BackupRunOutcomeView_Failed() when failed != null:
return failed(_that.reason);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  completed,required TResult Function( BackupFailureReasonView reason)  failed,}) {final _that = this;
switch (_that) {
case BackupRunOutcomeView_Completed():
return completed();case BackupRunOutcomeView_Failed():
return failed(_that.reason);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  completed,TResult? Function( BackupFailureReasonView reason)?  failed,}) {final _that = this;
switch (_that) {
case BackupRunOutcomeView_Completed() when completed != null:
return completed();case BackupRunOutcomeView_Failed() when failed != null:
return failed(_that.reason);case _:
  return null;

}
}

}

/// @nodoc


class BackupRunOutcomeView_Completed extends BackupRunOutcomeView {
  const BackupRunOutcomeView_Completed(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BackupRunOutcomeView_Completed);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'BackupRunOutcomeView.completed()';
}


}




/// @nodoc


class BackupRunOutcomeView_Failed extends BackupRunOutcomeView {
  const BackupRunOutcomeView_Failed({required this.reason}): super._();
  

 final  BackupFailureReasonView reason;

/// Create a copy of BackupRunOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BackupRunOutcomeView_FailedCopyWith<BackupRunOutcomeView_Failed> get copyWith => _$BackupRunOutcomeView_FailedCopyWithImpl<BackupRunOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BackupRunOutcomeView_Failed&&(identical(other.reason, reason) || other.reason == reason));
}


@override
int get hashCode => Object.hash(runtimeType,reason);

@override
String toString() {
  return 'BackupRunOutcomeView.failed(reason: $reason)';
}


}

/// @nodoc
abstract mixin class $BackupRunOutcomeView_FailedCopyWith<$Res> implements $BackupRunOutcomeViewCopyWith<$Res> {
  factory $BackupRunOutcomeView_FailedCopyWith(BackupRunOutcomeView_Failed value, $Res Function(BackupRunOutcomeView_Failed) _then) = _$BackupRunOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 BackupFailureReasonView reason
});




}
/// @nodoc
class _$BackupRunOutcomeView_FailedCopyWithImpl<$Res>
    implements $BackupRunOutcomeView_FailedCopyWith<$Res> {
  _$BackupRunOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final BackupRunOutcomeView_Failed _self;
  final $Res Function(BackupRunOutcomeView_Failed) _then;

/// Create a copy of BackupRunOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? reason = null,}) {
  return _then(BackupRunOutcomeView_Failed(
reason: null == reason ? _self.reason : reason // ignore: cast_nullable_to_non_nullable
as BackupFailureReasonView,
  ));
}


}

// dart format on
