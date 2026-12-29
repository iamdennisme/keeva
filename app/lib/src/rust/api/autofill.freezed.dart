// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'autofill.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$AutoTypePhaseView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AutoTypePhaseView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'AutoTypePhaseView()';
}


}

/// @nodoc
class $AutoTypePhaseViewCopyWith<$Res>  {
$AutoTypePhaseViewCopyWith(AutoTypePhaseView _, $Res Function(AutoTypePhaseView) __);
}


/// Adds pattern-matching-related methods to [AutoTypePhaseView].
extension AutoTypePhaseViewPatterns on AutoTypePhaseView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( AutoTypePhaseView_PendingConfirm value)?  pendingConfirm,TResult Function( AutoTypePhaseView_Performing value)?  performing,TResult Function( AutoTypePhaseView_Completed value)?  completed,TResult Function( AutoTypePhaseView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case AutoTypePhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm(_that);case AutoTypePhaseView_Performing() when performing != null:
return performing(_that);case AutoTypePhaseView_Completed() when completed != null:
return completed(_that);case AutoTypePhaseView_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( AutoTypePhaseView_PendingConfirm value)  pendingConfirm,required TResult Function( AutoTypePhaseView_Performing value)  performing,required TResult Function( AutoTypePhaseView_Completed value)  completed,required TResult Function( AutoTypePhaseView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case AutoTypePhaseView_PendingConfirm():
return pendingConfirm(_that);case AutoTypePhaseView_Performing():
return performing(_that);case AutoTypePhaseView_Completed():
return completed(_that);case AutoTypePhaseView_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( AutoTypePhaseView_PendingConfirm value)?  pendingConfirm,TResult? Function( AutoTypePhaseView_Performing value)?  performing,TResult? Function( AutoTypePhaseView_Completed value)?  completed,TResult? Function( AutoTypePhaseView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case AutoTypePhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm(_that);case AutoTypePhaseView_Performing() when performing != null:
return performing(_that);case AutoTypePhaseView_Completed() when completed != null:
return completed(_that);case AutoTypePhaseView_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  pendingConfirm,TResult Function()?  performing,TResult Function()?  completed,TResult Function( AutoTypeErrorView error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case AutoTypePhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm();case AutoTypePhaseView_Performing() when performing != null:
return performing();case AutoTypePhaseView_Completed() when completed != null:
return completed();case AutoTypePhaseView_Failed() when failed != null:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  pendingConfirm,required TResult Function()  performing,required TResult Function()  completed,required TResult Function( AutoTypeErrorView error)  failed,}) {final _that = this;
switch (_that) {
case AutoTypePhaseView_PendingConfirm():
return pendingConfirm();case AutoTypePhaseView_Performing():
return performing();case AutoTypePhaseView_Completed():
return completed();case AutoTypePhaseView_Failed():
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  pendingConfirm,TResult? Function()?  performing,TResult? Function()?  completed,TResult? Function( AutoTypeErrorView error)?  failed,}) {final _that = this;
switch (_that) {
case AutoTypePhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm();case AutoTypePhaseView_Performing() when performing != null:
return performing();case AutoTypePhaseView_Completed() when completed != null:
return completed();case AutoTypePhaseView_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class AutoTypePhaseView_PendingConfirm extends AutoTypePhaseView {
  const AutoTypePhaseView_PendingConfirm(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AutoTypePhaseView_PendingConfirm);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'AutoTypePhaseView.pendingConfirm()';
}


}




/// @nodoc


class AutoTypePhaseView_Performing extends AutoTypePhaseView {
  const AutoTypePhaseView_Performing(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AutoTypePhaseView_Performing);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'AutoTypePhaseView.performing()';
}


}




/// @nodoc


class AutoTypePhaseView_Completed extends AutoTypePhaseView {
  const AutoTypePhaseView_Completed(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AutoTypePhaseView_Completed);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'AutoTypePhaseView.completed()';
}


}




/// @nodoc


class AutoTypePhaseView_Failed extends AutoTypePhaseView {
  const AutoTypePhaseView_Failed({required this.error}): super._();
  

 final  AutoTypeErrorView error;

/// Create a copy of AutoTypePhaseView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AutoTypePhaseView_FailedCopyWith<AutoTypePhaseView_Failed> get copyWith => _$AutoTypePhaseView_FailedCopyWithImpl<AutoTypePhaseView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AutoTypePhaseView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'AutoTypePhaseView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $AutoTypePhaseView_FailedCopyWith<$Res> implements $AutoTypePhaseViewCopyWith<$Res> {
  factory $AutoTypePhaseView_FailedCopyWith(AutoTypePhaseView_Failed value, $Res Function(AutoTypePhaseView_Failed) _then) = _$AutoTypePhaseView_FailedCopyWithImpl;
@useResult
$Res call({
 AutoTypeErrorView error
});




}
/// @nodoc
class _$AutoTypePhaseView_FailedCopyWithImpl<$Res>
    implements $AutoTypePhaseView_FailedCopyWith<$Res> {
  _$AutoTypePhaseView_FailedCopyWithImpl(this._self, this._then);

  final AutoTypePhaseView_Failed _self;
  final $Res Function(AutoTypePhaseView_Failed) _then;

/// Create a copy of AutoTypePhaseView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(AutoTypePhaseView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as AutoTypeErrorView,
  ));
}


}

/// @nodoc
mixin _$CredentialSaveOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSaveOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CredentialSaveOutcomeView()';
}


}

/// @nodoc
class $CredentialSaveOutcomeViewCopyWith<$Res>  {
$CredentialSaveOutcomeViewCopyWith(CredentialSaveOutcomeView _, $Res Function(CredentialSaveOutcomeView) __);
}


/// Adds pattern-matching-related methods to [CredentialSaveOutcomeView].
extension CredentialSaveOutcomeViewPatterns on CredentialSaveOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( CredentialSaveOutcomeView_Saved value)?  saved,TResult Function( CredentialSaveOutcomeView_Failed value)?  failed,TResult Function( CredentialSaveOutcomeView_Unchanged value)?  unchanged,required TResult orElse(),}){
final _that = this;
switch (_that) {
case CredentialSaveOutcomeView_Saved() when saved != null:
return saved(_that);case CredentialSaveOutcomeView_Failed() when failed != null:
return failed(_that);case CredentialSaveOutcomeView_Unchanged() when unchanged != null:
return unchanged(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( CredentialSaveOutcomeView_Saved value)  saved,required TResult Function( CredentialSaveOutcomeView_Failed value)  failed,required TResult Function( CredentialSaveOutcomeView_Unchanged value)  unchanged,}){
final _that = this;
switch (_that) {
case CredentialSaveOutcomeView_Saved():
return saved(_that);case CredentialSaveOutcomeView_Failed():
return failed(_that);case CredentialSaveOutcomeView_Unchanged():
return unchanged(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( CredentialSaveOutcomeView_Saved value)?  saved,TResult? Function( CredentialSaveOutcomeView_Failed value)?  failed,TResult? Function( CredentialSaveOutcomeView_Unchanged value)?  unchanged,}){
final _that = this;
switch (_that) {
case CredentialSaveOutcomeView_Saved() when saved != null:
return saved(_that);case CredentialSaveOutcomeView_Failed() when failed != null:
return failed(_that);case CredentialSaveOutcomeView_Unchanged() when unchanged != null:
return unchanged(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( bool updated)?  saved,TResult Function( DraftSaveIssueView issue)?  failed,TResult Function()?  unchanged,required TResult orElse(),}) {final _that = this;
switch (_that) {
case CredentialSaveOutcomeView_Saved() when saved != null:
return saved(_that.updated);case CredentialSaveOutcomeView_Failed() when failed != null:
return failed(_that.issue);case CredentialSaveOutcomeView_Unchanged() when unchanged != null:
return unchanged();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( bool updated)  saved,required TResult Function( DraftSaveIssueView issue)  failed,required TResult Function()  unchanged,}) {final _that = this;
switch (_that) {
case CredentialSaveOutcomeView_Saved():
return saved(_that.updated);case CredentialSaveOutcomeView_Failed():
return failed(_that.issue);case CredentialSaveOutcomeView_Unchanged():
return unchanged();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( bool updated)?  saved,TResult? Function( DraftSaveIssueView issue)?  failed,TResult? Function()?  unchanged,}) {final _that = this;
switch (_that) {
case CredentialSaveOutcomeView_Saved() when saved != null:
return saved(_that.updated);case CredentialSaveOutcomeView_Failed() when failed != null:
return failed(_that.issue);case CredentialSaveOutcomeView_Unchanged() when unchanged != null:
return unchanged();case _:
  return null;

}
}

}

/// @nodoc


class CredentialSaveOutcomeView_Saved extends CredentialSaveOutcomeView {
  const CredentialSaveOutcomeView_Saved({required this.updated}): super._();
  

 final  bool updated;

/// Create a copy of CredentialSaveOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CredentialSaveOutcomeView_SavedCopyWith<CredentialSaveOutcomeView_Saved> get copyWith => _$CredentialSaveOutcomeView_SavedCopyWithImpl<CredentialSaveOutcomeView_Saved>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSaveOutcomeView_Saved&&(identical(other.updated, updated) || other.updated == updated));
}


@override
int get hashCode => Object.hash(runtimeType,updated);

@override
String toString() {
  return 'CredentialSaveOutcomeView.saved(updated: $updated)';
}


}

/// @nodoc
abstract mixin class $CredentialSaveOutcomeView_SavedCopyWith<$Res> implements $CredentialSaveOutcomeViewCopyWith<$Res> {
  factory $CredentialSaveOutcomeView_SavedCopyWith(CredentialSaveOutcomeView_Saved value, $Res Function(CredentialSaveOutcomeView_Saved) _then) = _$CredentialSaveOutcomeView_SavedCopyWithImpl;
@useResult
$Res call({
 bool updated
});




}
/// @nodoc
class _$CredentialSaveOutcomeView_SavedCopyWithImpl<$Res>
    implements $CredentialSaveOutcomeView_SavedCopyWith<$Res> {
  _$CredentialSaveOutcomeView_SavedCopyWithImpl(this._self, this._then);

  final CredentialSaveOutcomeView_Saved _self;
  final $Res Function(CredentialSaveOutcomeView_Saved) _then;

/// Create a copy of CredentialSaveOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? updated = null,}) {
  return _then(CredentialSaveOutcomeView_Saved(
updated: null == updated ? _self.updated : updated // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class CredentialSaveOutcomeView_Failed extends CredentialSaveOutcomeView {
  const CredentialSaveOutcomeView_Failed({required this.issue}): super._();
  

 final  DraftSaveIssueView issue;

/// Create a copy of CredentialSaveOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CredentialSaveOutcomeView_FailedCopyWith<CredentialSaveOutcomeView_Failed> get copyWith => _$CredentialSaveOutcomeView_FailedCopyWithImpl<CredentialSaveOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSaveOutcomeView_Failed&&(identical(other.issue, issue) || other.issue == issue));
}


@override
int get hashCode => Object.hash(runtimeType,issue);

@override
String toString() {
  return 'CredentialSaveOutcomeView.failed(issue: $issue)';
}


}

/// @nodoc
abstract mixin class $CredentialSaveOutcomeView_FailedCopyWith<$Res> implements $CredentialSaveOutcomeViewCopyWith<$Res> {
  factory $CredentialSaveOutcomeView_FailedCopyWith(CredentialSaveOutcomeView_Failed value, $Res Function(CredentialSaveOutcomeView_Failed) _then) = _$CredentialSaveOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 DraftSaveIssueView issue
});




}
/// @nodoc
class _$CredentialSaveOutcomeView_FailedCopyWithImpl<$Res>
    implements $CredentialSaveOutcomeView_FailedCopyWith<$Res> {
  _$CredentialSaveOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final CredentialSaveOutcomeView_Failed _self;
  final $Res Function(CredentialSaveOutcomeView_Failed) _then;

/// Create a copy of CredentialSaveOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? issue = null,}) {
  return _then(CredentialSaveOutcomeView_Failed(
issue: null == issue ? _self.issue : issue // ignore: cast_nullable_to_non_nullable
as DraftSaveIssueView,
  ));
}


}

/// @nodoc


class CredentialSaveOutcomeView_Unchanged extends CredentialSaveOutcomeView {
  const CredentialSaveOutcomeView_Unchanged(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSaveOutcomeView_Unchanged);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CredentialSaveOutcomeView.unchanged()';
}


}




/// @nodoc
mixin _$CredentialSavePhaseView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSavePhaseView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CredentialSavePhaseView()';
}


}

/// @nodoc
class $CredentialSavePhaseViewCopyWith<$Res>  {
$CredentialSavePhaseViewCopyWith(CredentialSavePhaseView _, $Res Function(CredentialSavePhaseView) __);
}


/// Adds pattern-matching-related methods to [CredentialSavePhaseView].
extension CredentialSavePhaseViewPatterns on CredentialSavePhaseView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( CredentialSavePhaseView_PendingConfirm value)?  pendingConfirm,TResult Function( CredentialSavePhaseView_Saving value)?  saving,TResult Function( CredentialSavePhaseView_ReadbackUncertain value)?  readbackUncertain,TResult Function( CredentialSavePhaseView_Completed value)?  completed,TResult Function( CredentialSavePhaseView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case CredentialSavePhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm(_that);case CredentialSavePhaseView_Saving() when saving != null:
return saving(_that);case CredentialSavePhaseView_ReadbackUncertain() when readbackUncertain != null:
return readbackUncertain(_that);case CredentialSavePhaseView_Completed() when completed != null:
return completed(_that);case CredentialSavePhaseView_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( CredentialSavePhaseView_PendingConfirm value)  pendingConfirm,required TResult Function( CredentialSavePhaseView_Saving value)  saving,required TResult Function( CredentialSavePhaseView_ReadbackUncertain value)  readbackUncertain,required TResult Function( CredentialSavePhaseView_Completed value)  completed,required TResult Function( CredentialSavePhaseView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case CredentialSavePhaseView_PendingConfirm():
return pendingConfirm(_that);case CredentialSavePhaseView_Saving():
return saving(_that);case CredentialSavePhaseView_ReadbackUncertain():
return readbackUncertain(_that);case CredentialSavePhaseView_Completed():
return completed(_that);case CredentialSavePhaseView_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( CredentialSavePhaseView_PendingConfirm value)?  pendingConfirm,TResult? Function( CredentialSavePhaseView_Saving value)?  saving,TResult? Function( CredentialSavePhaseView_ReadbackUncertain value)?  readbackUncertain,TResult? Function( CredentialSavePhaseView_Completed value)?  completed,TResult? Function( CredentialSavePhaseView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case CredentialSavePhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm(_that);case CredentialSavePhaseView_Saving() when saving != null:
return saving(_that);case CredentialSavePhaseView_ReadbackUncertain() when readbackUncertain != null:
return readbackUncertain(_that);case CredentialSavePhaseView_Completed() when completed != null:
return completed(_that);case CredentialSavePhaseView_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  pendingConfirm,TResult Function()?  saving,TResult Function()?  readbackUncertain,TResult Function( String entryId,  String groupId,  bool updated)?  completed,TResult Function( CredentialSaveErrorView error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case CredentialSavePhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm();case CredentialSavePhaseView_Saving() when saving != null:
return saving();case CredentialSavePhaseView_ReadbackUncertain() when readbackUncertain != null:
return readbackUncertain();case CredentialSavePhaseView_Completed() when completed != null:
return completed(_that.entryId,_that.groupId,_that.updated);case CredentialSavePhaseView_Failed() when failed != null:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  pendingConfirm,required TResult Function()  saving,required TResult Function()  readbackUncertain,required TResult Function( String entryId,  String groupId,  bool updated)  completed,required TResult Function( CredentialSaveErrorView error)  failed,}) {final _that = this;
switch (_that) {
case CredentialSavePhaseView_PendingConfirm():
return pendingConfirm();case CredentialSavePhaseView_Saving():
return saving();case CredentialSavePhaseView_ReadbackUncertain():
return readbackUncertain();case CredentialSavePhaseView_Completed():
return completed(_that.entryId,_that.groupId,_that.updated);case CredentialSavePhaseView_Failed():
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  pendingConfirm,TResult? Function()?  saving,TResult? Function()?  readbackUncertain,TResult? Function( String entryId,  String groupId,  bool updated)?  completed,TResult? Function( CredentialSaveErrorView error)?  failed,}) {final _that = this;
switch (_that) {
case CredentialSavePhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm();case CredentialSavePhaseView_Saving() when saving != null:
return saving();case CredentialSavePhaseView_ReadbackUncertain() when readbackUncertain != null:
return readbackUncertain();case CredentialSavePhaseView_Completed() when completed != null:
return completed(_that.entryId,_that.groupId,_that.updated);case CredentialSavePhaseView_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class CredentialSavePhaseView_PendingConfirm extends CredentialSavePhaseView {
  const CredentialSavePhaseView_PendingConfirm(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSavePhaseView_PendingConfirm);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CredentialSavePhaseView.pendingConfirm()';
}


}




/// @nodoc


class CredentialSavePhaseView_Saving extends CredentialSavePhaseView {
  const CredentialSavePhaseView_Saving(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSavePhaseView_Saving);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CredentialSavePhaseView.saving()';
}


}




/// @nodoc


class CredentialSavePhaseView_ReadbackUncertain extends CredentialSavePhaseView {
  const CredentialSavePhaseView_ReadbackUncertain(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSavePhaseView_ReadbackUncertain);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CredentialSavePhaseView.readbackUncertain()';
}


}




/// @nodoc


class CredentialSavePhaseView_Completed extends CredentialSavePhaseView {
  const CredentialSavePhaseView_Completed({required this.entryId, required this.groupId, required this.updated}): super._();
  

 final  String entryId;
 final  String groupId;
 final  bool updated;

/// Create a copy of CredentialSavePhaseView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CredentialSavePhaseView_CompletedCopyWith<CredentialSavePhaseView_Completed> get copyWith => _$CredentialSavePhaseView_CompletedCopyWithImpl<CredentialSavePhaseView_Completed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSavePhaseView_Completed&&(identical(other.entryId, entryId) || other.entryId == entryId)&&(identical(other.groupId, groupId) || other.groupId == groupId)&&(identical(other.updated, updated) || other.updated == updated));
}


@override
int get hashCode => Object.hash(runtimeType,entryId,groupId,updated);

@override
String toString() {
  return 'CredentialSavePhaseView.completed(entryId: $entryId, groupId: $groupId, updated: $updated)';
}


}

/// @nodoc
abstract mixin class $CredentialSavePhaseView_CompletedCopyWith<$Res> implements $CredentialSavePhaseViewCopyWith<$Res> {
  factory $CredentialSavePhaseView_CompletedCopyWith(CredentialSavePhaseView_Completed value, $Res Function(CredentialSavePhaseView_Completed) _then) = _$CredentialSavePhaseView_CompletedCopyWithImpl;
@useResult
$Res call({
 String entryId, String groupId, bool updated
});




}
/// @nodoc
class _$CredentialSavePhaseView_CompletedCopyWithImpl<$Res>
    implements $CredentialSavePhaseView_CompletedCopyWith<$Res> {
  _$CredentialSavePhaseView_CompletedCopyWithImpl(this._self, this._then);

  final CredentialSavePhaseView_Completed _self;
  final $Res Function(CredentialSavePhaseView_Completed) _then;

/// Create a copy of CredentialSavePhaseView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? entryId = null,Object? groupId = null,Object? updated = null,}) {
  return _then(CredentialSavePhaseView_Completed(
entryId: null == entryId ? _self.entryId : entryId // ignore: cast_nullable_to_non_nullable
as String,groupId: null == groupId ? _self.groupId : groupId // ignore: cast_nullable_to_non_nullable
as String,updated: null == updated ? _self.updated : updated // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class CredentialSavePhaseView_Failed extends CredentialSavePhaseView {
  const CredentialSavePhaseView_Failed({required this.error}): super._();
  

 final  CredentialSaveErrorView error;

/// Create a copy of CredentialSavePhaseView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CredentialSavePhaseView_FailedCopyWith<CredentialSavePhaseView_Failed> get copyWith => _$CredentialSavePhaseView_FailedCopyWithImpl<CredentialSavePhaseView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSavePhaseView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'CredentialSavePhaseView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $CredentialSavePhaseView_FailedCopyWith<$Res> implements $CredentialSavePhaseViewCopyWith<$Res> {
  factory $CredentialSavePhaseView_FailedCopyWith(CredentialSavePhaseView_Failed value, $Res Function(CredentialSavePhaseView_Failed) _then) = _$CredentialSavePhaseView_FailedCopyWithImpl;
@useResult
$Res call({
 CredentialSaveErrorView error
});




}
/// @nodoc
class _$CredentialSavePhaseView_FailedCopyWithImpl<$Res>
    implements $CredentialSavePhaseView_FailedCopyWith<$Res> {
  _$CredentialSavePhaseView_FailedCopyWithImpl(this._self, this._then);

  final CredentialSavePhaseView_Failed _self;
  final $Res Function(CredentialSavePhaseView_Failed) _then;

/// Create a copy of CredentialSavePhaseView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(CredentialSavePhaseView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as CredentialSaveErrorView,
  ));
}


}

/// @nodoc
mixin _$CredentialSaveTargetInput {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSaveTargetInput);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CredentialSaveTargetInput()';
}


}

/// @nodoc
class $CredentialSaveTargetInputCopyWith<$Res>  {
$CredentialSaveTargetInputCopyWith(CredentialSaveTargetInput _, $Res Function(CredentialSaveTargetInput) __);
}


/// Adds pattern-matching-related methods to [CredentialSaveTargetInput].
extension CredentialSaveTargetInputPatterns on CredentialSaveTargetInput {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( CredentialSaveTargetInput_Existing value)?  existing,TResult Function( CredentialSaveTargetInput_NewLogin value)?  newLogin,required TResult orElse(),}){
final _that = this;
switch (_that) {
case CredentialSaveTargetInput_Existing() when existing != null:
return existing(_that);case CredentialSaveTargetInput_NewLogin() when newLogin != null:
return newLogin(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( CredentialSaveTargetInput_Existing value)  existing,required TResult Function( CredentialSaveTargetInput_NewLogin value)  newLogin,}){
final _that = this;
switch (_that) {
case CredentialSaveTargetInput_Existing():
return existing(_that);case CredentialSaveTargetInput_NewLogin():
return newLogin(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( CredentialSaveTargetInput_Existing value)?  existing,TResult? Function( CredentialSaveTargetInput_NewLogin value)?  newLogin,}){
final _that = this;
switch (_that) {
case CredentialSaveTargetInput_Existing() when existing != null:
return existing(_that);case CredentialSaveTargetInput_NewLogin() when newLogin != null:
return newLogin(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String entryId)?  existing,TResult Function( String title,  String username,  String url)?  newLogin,required TResult orElse(),}) {final _that = this;
switch (_that) {
case CredentialSaveTargetInput_Existing() when existing != null:
return existing(_that.entryId);case CredentialSaveTargetInput_NewLogin() when newLogin != null:
return newLogin(_that.title,_that.username,_that.url);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String entryId)  existing,required TResult Function( String title,  String username,  String url)  newLogin,}) {final _that = this;
switch (_that) {
case CredentialSaveTargetInput_Existing():
return existing(_that.entryId);case CredentialSaveTargetInput_NewLogin():
return newLogin(_that.title,_that.username,_that.url);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String entryId)?  existing,TResult? Function( String title,  String username,  String url)?  newLogin,}) {final _that = this;
switch (_that) {
case CredentialSaveTargetInput_Existing() when existing != null:
return existing(_that.entryId);case CredentialSaveTargetInput_NewLogin() when newLogin != null:
return newLogin(_that.title,_that.username,_that.url);case _:
  return null;

}
}

}

/// @nodoc


class CredentialSaveTargetInput_Existing extends CredentialSaveTargetInput {
  const CredentialSaveTargetInput_Existing({required this.entryId}): super._();
  

 final  String entryId;

/// Create a copy of CredentialSaveTargetInput
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CredentialSaveTargetInput_ExistingCopyWith<CredentialSaveTargetInput_Existing> get copyWith => _$CredentialSaveTargetInput_ExistingCopyWithImpl<CredentialSaveTargetInput_Existing>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSaveTargetInput_Existing&&(identical(other.entryId, entryId) || other.entryId == entryId));
}


@override
int get hashCode => Object.hash(runtimeType,entryId);

@override
String toString() {
  return 'CredentialSaveTargetInput.existing(entryId: $entryId)';
}


}

/// @nodoc
abstract mixin class $CredentialSaveTargetInput_ExistingCopyWith<$Res> implements $CredentialSaveTargetInputCopyWith<$Res> {
  factory $CredentialSaveTargetInput_ExistingCopyWith(CredentialSaveTargetInput_Existing value, $Res Function(CredentialSaveTargetInput_Existing) _then) = _$CredentialSaveTargetInput_ExistingCopyWithImpl;
@useResult
$Res call({
 String entryId
});




}
/// @nodoc
class _$CredentialSaveTargetInput_ExistingCopyWithImpl<$Res>
    implements $CredentialSaveTargetInput_ExistingCopyWith<$Res> {
  _$CredentialSaveTargetInput_ExistingCopyWithImpl(this._self, this._then);

  final CredentialSaveTargetInput_Existing _self;
  final $Res Function(CredentialSaveTargetInput_Existing) _then;

/// Create a copy of CredentialSaveTargetInput
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? entryId = null,}) {
  return _then(CredentialSaveTargetInput_Existing(
entryId: null == entryId ? _self.entryId : entryId // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class CredentialSaveTargetInput_NewLogin extends CredentialSaveTargetInput {
  const CredentialSaveTargetInput_NewLogin({required this.title, required this.username, required this.url}): super._();
  

 final  String title;
 final  String username;
 final  String url;

/// Create a copy of CredentialSaveTargetInput
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CredentialSaveTargetInput_NewLoginCopyWith<CredentialSaveTargetInput_NewLogin> get copyWith => _$CredentialSaveTargetInput_NewLoginCopyWithImpl<CredentialSaveTargetInput_NewLogin>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CredentialSaveTargetInput_NewLogin&&(identical(other.title, title) || other.title == title)&&(identical(other.username, username) || other.username == username)&&(identical(other.url, url) || other.url == url));
}


@override
int get hashCode => Object.hash(runtimeType,title,username,url);

@override
String toString() {
  return 'CredentialSaveTargetInput.newLogin(title: $title, username: $username, url: $url)';
}


}

/// @nodoc
abstract mixin class $CredentialSaveTargetInput_NewLoginCopyWith<$Res> implements $CredentialSaveTargetInputCopyWith<$Res> {
  factory $CredentialSaveTargetInput_NewLoginCopyWith(CredentialSaveTargetInput_NewLogin value, $Res Function(CredentialSaveTargetInput_NewLogin) _then) = _$CredentialSaveTargetInput_NewLoginCopyWithImpl;
@useResult
$Res call({
 String title, String username, String url
});




}
/// @nodoc
class _$CredentialSaveTargetInput_NewLoginCopyWithImpl<$Res>
    implements $CredentialSaveTargetInput_NewLoginCopyWith<$Res> {
  _$CredentialSaveTargetInput_NewLoginCopyWithImpl(this._self, this._then);

  final CredentialSaveTargetInput_NewLogin _self;
  final $Res Function(CredentialSaveTargetInput_NewLogin) _then;

/// Create a copy of CredentialSaveTargetInput
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? title = null,Object? username = null,Object? url = null,}) {
  return _then(CredentialSaveTargetInput_NewLogin(
title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,username: null == username ? _self.username : username // ignore: cast_nullable_to_non_nullable
as String,url: null == url ? _self.url : url // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$SystemAutofillQueryResultView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SystemAutofillQueryResultView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'SystemAutofillQueryResultView()';
}


}

/// @nodoc
class $SystemAutofillQueryResultViewCopyWith<$Res>  {
$SystemAutofillQueryResultViewCopyWith(SystemAutofillQueryResultView _, $Res Function(SystemAutofillQueryResultView) __);
}


/// Adds pattern-matching-related methods to [SystemAutofillQueryResultView].
extension SystemAutofillQueryResultViewPatterns on SystemAutofillQueryResultView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( SystemAutofillQueryResultView_Locked value)?  locked,TResult Function( SystemAutofillQueryResultView_Candidates value)?  candidates,required TResult orElse(),}){
final _that = this;
switch (_that) {
case SystemAutofillQueryResultView_Locked() when locked != null:
return locked(_that);case SystemAutofillQueryResultView_Candidates() when candidates != null:
return candidates(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( SystemAutofillQueryResultView_Locked value)  locked,required TResult Function( SystemAutofillQueryResultView_Candidates value)  candidates,}){
final _that = this;
switch (_that) {
case SystemAutofillQueryResultView_Locked():
return locked(_that);case SystemAutofillQueryResultView_Candidates():
return candidates(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( SystemAutofillQueryResultView_Locked value)?  locked,TResult? Function( SystemAutofillQueryResultView_Candidates value)?  candidates,}){
final _that = this;
switch (_that) {
case SystemAutofillQueryResultView_Locked() when locked != null:
return locked(_that);case SystemAutofillQueryResultView_Candidates() when candidates != null:
return candidates(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( bool hasTargetVault)?  locked,TResult Function( String targetLabel,  bool showAppSearch,  List<SystemAutofillCandidateView> items)?  candidates,required TResult orElse(),}) {final _that = this;
switch (_that) {
case SystemAutofillQueryResultView_Locked() when locked != null:
return locked(_that.hasTargetVault);case SystemAutofillQueryResultView_Candidates() when candidates != null:
return candidates(_that.targetLabel,_that.showAppSearch,_that.items);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( bool hasTargetVault)  locked,required TResult Function( String targetLabel,  bool showAppSearch,  List<SystemAutofillCandidateView> items)  candidates,}) {final _that = this;
switch (_that) {
case SystemAutofillQueryResultView_Locked():
return locked(_that.hasTargetVault);case SystemAutofillQueryResultView_Candidates():
return candidates(_that.targetLabel,_that.showAppSearch,_that.items);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( bool hasTargetVault)?  locked,TResult? Function( String targetLabel,  bool showAppSearch,  List<SystemAutofillCandidateView> items)?  candidates,}) {final _that = this;
switch (_that) {
case SystemAutofillQueryResultView_Locked() when locked != null:
return locked(_that.hasTargetVault);case SystemAutofillQueryResultView_Candidates() when candidates != null:
return candidates(_that.targetLabel,_that.showAppSearch,_that.items);case _:
  return null;

}
}

}

/// @nodoc


class SystemAutofillQueryResultView_Locked extends SystemAutofillQueryResultView {
  const SystemAutofillQueryResultView_Locked({required this.hasTargetVault}): super._();
  

 final  bool hasTargetVault;

/// Create a copy of SystemAutofillQueryResultView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SystemAutofillQueryResultView_LockedCopyWith<SystemAutofillQueryResultView_Locked> get copyWith => _$SystemAutofillQueryResultView_LockedCopyWithImpl<SystemAutofillQueryResultView_Locked>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SystemAutofillQueryResultView_Locked&&(identical(other.hasTargetVault, hasTargetVault) || other.hasTargetVault == hasTargetVault));
}


@override
int get hashCode => Object.hash(runtimeType,hasTargetVault);

@override
String toString() {
  return 'SystemAutofillQueryResultView.locked(hasTargetVault: $hasTargetVault)';
}


}

/// @nodoc
abstract mixin class $SystemAutofillQueryResultView_LockedCopyWith<$Res> implements $SystemAutofillQueryResultViewCopyWith<$Res> {
  factory $SystemAutofillQueryResultView_LockedCopyWith(SystemAutofillQueryResultView_Locked value, $Res Function(SystemAutofillQueryResultView_Locked) _then) = _$SystemAutofillQueryResultView_LockedCopyWithImpl;
@useResult
$Res call({
 bool hasTargetVault
});




}
/// @nodoc
class _$SystemAutofillQueryResultView_LockedCopyWithImpl<$Res>
    implements $SystemAutofillQueryResultView_LockedCopyWith<$Res> {
  _$SystemAutofillQueryResultView_LockedCopyWithImpl(this._self, this._then);

  final SystemAutofillQueryResultView_Locked _self;
  final $Res Function(SystemAutofillQueryResultView_Locked) _then;

/// Create a copy of SystemAutofillQueryResultView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? hasTargetVault = null,}) {
  return _then(SystemAutofillQueryResultView_Locked(
hasTargetVault: null == hasTargetVault ? _self.hasTargetVault : hasTargetVault // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class SystemAutofillQueryResultView_Candidates extends SystemAutofillQueryResultView {
  const SystemAutofillQueryResultView_Candidates({required this.targetLabel, required this.showAppSearch, required  List<SystemAutofillCandidateView> items}): _items = items,super._();
  

 final  String targetLabel;
 final  bool showAppSearch;
 final  List<SystemAutofillCandidateView> _items;
 List<SystemAutofillCandidateView> get items {
  if (_items is EqualUnmodifiableListView) return _items;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_items);
}


/// Create a copy of SystemAutofillQueryResultView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$SystemAutofillQueryResultView_CandidatesCopyWith<SystemAutofillQueryResultView_Candidates> get copyWith => _$SystemAutofillQueryResultView_CandidatesCopyWithImpl<SystemAutofillQueryResultView_Candidates>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is SystemAutofillQueryResultView_Candidates&&(identical(other.targetLabel, targetLabel) || other.targetLabel == targetLabel)&&(identical(other.showAppSearch, showAppSearch) || other.showAppSearch == showAppSearch)&&const DeepCollectionEquality().equals(other._items, _items));
}


@override
int get hashCode => Object.hash(runtimeType,targetLabel,showAppSearch,const DeepCollectionEquality().hash(_items));

@override
String toString() {
  return 'SystemAutofillQueryResultView.candidates(targetLabel: $targetLabel, showAppSearch: $showAppSearch, items: $items)';
}


}

/// @nodoc
abstract mixin class $SystemAutofillQueryResultView_CandidatesCopyWith<$Res> implements $SystemAutofillQueryResultViewCopyWith<$Res> {
  factory $SystemAutofillQueryResultView_CandidatesCopyWith(SystemAutofillQueryResultView_Candidates value, $Res Function(SystemAutofillQueryResultView_Candidates) _then) = _$SystemAutofillQueryResultView_CandidatesCopyWithImpl;
@useResult
$Res call({
 String targetLabel, bool showAppSearch, List<SystemAutofillCandidateView> items
});




}
/// @nodoc
class _$SystemAutofillQueryResultView_CandidatesCopyWithImpl<$Res>
    implements $SystemAutofillQueryResultView_CandidatesCopyWith<$Res> {
  _$SystemAutofillQueryResultView_CandidatesCopyWithImpl(this._self, this._then);

  final SystemAutofillQueryResultView_Candidates _self;
  final $Res Function(SystemAutofillQueryResultView_Candidates) _then;

/// Create a copy of SystemAutofillQueryResultView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? targetLabel = null,Object? showAppSearch = null,Object? items = null,}) {
  return _then(SystemAutofillQueryResultView_Candidates(
targetLabel: null == targetLabel ? _self.targetLabel : targetLabel // ignore: cast_nullable_to_non_nullable
as String,showAppSearch: null == showAppSearch ? _self.showAppSearch : showAppSearch // ignore: cast_nullable_to_non_nullable
as bool,items: null == items ? _self._items : items // ignore: cast_nullable_to_non_nullable
as List<SystemAutofillCandidateView>,
  ));
}


}

/// @nodoc
mixin _$WebTotpBindOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'WebTotpBindOutcomeView()';
}


}

/// @nodoc
class $WebTotpBindOutcomeViewCopyWith<$Res>  {
$WebTotpBindOutcomeViewCopyWith(WebTotpBindOutcomeView _, $Res Function(WebTotpBindOutcomeView) __);
}


/// Adds pattern-matching-related methods to [WebTotpBindOutcomeView].
extension WebTotpBindOutcomeViewPatterns on WebTotpBindOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( WebTotpBindOutcomeView_Saved value)?  saved,TResult Function( WebTotpBindOutcomeView_Failed value)?  failed,TResult Function( WebTotpBindOutcomeView_Unchanged value)?  unchanged,required TResult orElse(),}){
final _that = this;
switch (_that) {
case WebTotpBindOutcomeView_Saved() when saved != null:
return saved(_that);case WebTotpBindOutcomeView_Failed() when failed != null:
return failed(_that);case WebTotpBindOutcomeView_Unchanged() when unchanged != null:
return unchanged(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( WebTotpBindOutcomeView_Saved value)  saved,required TResult Function( WebTotpBindOutcomeView_Failed value)  failed,required TResult Function( WebTotpBindOutcomeView_Unchanged value)  unchanged,}){
final _that = this;
switch (_that) {
case WebTotpBindOutcomeView_Saved():
return saved(_that);case WebTotpBindOutcomeView_Failed():
return failed(_that);case WebTotpBindOutcomeView_Unchanged():
return unchanged(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( WebTotpBindOutcomeView_Saved value)?  saved,TResult? Function( WebTotpBindOutcomeView_Failed value)?  failed,TResult? Function( WebTotpBindOutcomeView_Unchanged value)?  unchanged,}){
final _that = this;
switch (_that) {
case WebTotpBindOutcomeView_Saved() when saved != null:
return saved(_that);case WebTotpBindOutcomeView_Failed() when failed != null:
return failed(_that);case WebTotpBindOutcomeView_Unchanged() when unchanged != null:
return unchanged(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  saved,TResult Function( DraftSaveIssueView issue)?  failed,TResult Function()?  unchanged,required TResult orElse(),}) {final _that = this;
switch (_that) {
case WebTotpBindOutcomeView_Saved() when saved != null:
return saved();case WebTotpBindOutcomeView_Failed() when failed != null:
return failed(_that.issue);case WebTotpBindOutcomeView_Unchanged() when unchanged != null:
return unchanged();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  saved,required TResult Function( DraftSaveIssueView issue)  failed,required TResult Function()  unchanged,}) {final _that = this;
switch (_that) {
case WebTotpBindOutcomeView_Saved():
return saved();case WebTotpBindOutcomeView_Failed():
return failed(_that.issue);case WebTotpBindOutcomeView_Unchanged():
return unchanged();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  saved,TResult? Function( DraftSaveIssueView issue)?  failed,TResult? Function()?  unchanged,}) {final _that = this;
switch (_that) {
case WebTotpBindOutcomeView_Saved() when saved != null:
return saved();case WebTotpBindOutcomeView_Failed() when failed != null:
return failed(_that.issue);case WebTotpBindOutcomeView_Unchanged() when unchanged != null:
return unchanged();case _:
  return null;

}
}

}

/// @nodoc


class WebTotpBindOutcomeView_Saved extends WebTotpBindOutcomeView {
  const WebTotpBindOutcomeView_Saved(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindOutcomeView_Saved);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'WebTotpBindOutcomeView.saved()';
}


}




/// @nodoc


class WebTotpBindOutcomeView_Failed extends WebTotpBindOutcomeView {
  const WebTotpBindOutcomeView_Failed({required this.issue}): super._();
  

 final  DraftSaveIssueView issue;

/// Create a copy of WebTotpBindOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WebTotpBindOutcomeView_FailedCopyWith<WebTotpBindOutcomeView_Failed> get copyWith => _$WebTotpBindOutcomeView_FailedCopyWithImpl<WebTotpBindOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindOutcomeView_Failed&&(identical(other.issue, issue) || other.issue == issue));
}


@override
int get hashCode => Object.hash(runtimeType,issue);

@override
String toString() {
  return 'WebTotpBindOutcomeView.failed(issue: $issue)';
}


}

/// @nodoc
abstract mixin class $WebTotpBindOutcomeView_FailedCopyWith<$Res> implements $WebTotpBindOutcomeViewCopyWith<$Res> {
  factory $WebTotpBindOutcomeView_FailedCopyWith(WebTotpBindOutcomeView_Failed value, $Res Function(WebTotpBindOutcomeView_Failed) _then) = _$WebTotpBindOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 DraftSaveIssueView issue
});




}
/// @nodoc
class _$WebTotpBindOutcomeView_FailedCopyWithImpl<$Res>
    implements $WebTotpBindOutcomeView_FailedCopyWith<$Res> {
  _$WebTotpBindOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final WebTotpBindOutcomeView_Failed _self;
  final $Res Function(WebTotpBindOutcomeView_Failed) _then;

/// Create a copy of WebTotpBindOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? issue = null,}) {
  return _then(WebTotpBindOutcomeView_Failed(
issue: null == issue ? _self.issue : issue // ignore: cast_nullable_to_non_nullable
as DraftSaveIssueView,
  ));
}


}

/// @nodoc


class WebTotpBindOutcomeView_Unchanged extends WebTotpBindOutcomeView {
  const WebTotpBindOutcomeView_Unchanged(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindOutcomeView_Unchanged);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'WebTotpBindOutcomeView.unchanged()';
}


}




/// @nodoc
mixin _$WebTotpBindPhaseView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindPhaseView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'WebTotpBindPhaseView()';
}


}

/// @nodoc
class $WebTotpBindPhaseViewCopyWith<$Res>  {
$WebTotpBindPhaseViewCopyWith(WebTotpBindPhaseView _, $Res Function(WebTotpBindPhaseView) __);
}


/// Adds pattern-matching-related methods to [WebTotpBindPhaseView].
extension WebTotpBindPhaseViewPatterns on WebTotpBindPhaseView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( WebTotpBindPhaseView_PendingConfirm value)?  pendingConfirm,TResult Function( WebTotpBindPhaseView_Saving value)?  saving,TResult Function( WebTotpBindPhaseView_ReadbackUncertain value)?  readbackUncertain,TResult Function( WebTotpBindPhaseView_Completed value)?  completed,TResult Function( WebTotpBindPhaseView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case WebTotpBindPhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm(_that);case WebTotpBindPhaseView_Saving() when saving != null:
return saving(_that);case WebTotpBindPhaseView_ReadbackUncertain() when readbackUncertain != null:
return readbackUncertain(_that);case WebTotpBindPhaseView_Completed() when completed != null:
return completed(_that);case WebTotpBindPhaseView_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( WebTotpBindPhaseView_PendingConfirm value)  pendingConfirm,required TResult Function( WebTotpBindPhaseView_Saving value)  saving,required TResult Function( WebTotpBindPhaseView_ReadbackUncertain value)  readbackUncertain,required TResult Function( WebTotpBindPhaseView_Completed value)  completed,required TResult Function( WebTotpBindPhaseView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case WebTotpBindPhaseView_PendingConfirm():
return pendingConfirm(_that);case WebTotpBindPhaseView_Saving():
return saving(_that);case WebTotpBindPhaseView_ReadbackUncertain():
return readbackUncertain(_that);case WebTotpBindPhaseView_Completed():
return completed(_that);case WebTotpBindPhaseView_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( WebTotpBindPhaseView_PendingConfirm value)?  pendingConfirm,TResult? Function( WebTotpBindPhaseView_Saving value)?  saving,TResult? Function( WebTotpBindPhaseView_ReadbackUncertain value)?  readbackUncertain,TResult? Function( WebTotpBindPhaseView_Completed value)?  completed,TResult? Function( WebTotpBindPhaseView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case WebTotpBindPhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm(_that);case WebTotpBindPhaseView_Saving() when saving != null:
return saving(_that);case WebTotpBindPhaseView_ReadbackUncertain() when readbackUncertain != null:
return readbackUncertain(_that);case WebTotpBindPhaseView_Completed() when completed != null:
return completed(_that);case WebTotpBindPhaseView_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  pendingConfirm,TResult Function()?  saving,TResult Function()?  readbackUncertain,TResult Function( String entryId,  String groupId,  bool? filled)?  completed,TResult Function( WebTotpBindErrorView error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case WebTotpBindPhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm();case WebTotpBindPhaseView_Saving() when saving != null:
return saving();case WebTotpBindPhaseView_ReadbackUncertain() when readbackUncertain != null:
return readbackUncertain();case WebTotpBindPhaseView_Completed() when completed != null:
return completed(_that.entryId,_that.groupId,_that.filled);case WebTotpBindPhaseView_Failed() when failed != null:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  pendingConfirm,required TResult Function()  saving,required TResult Function()  readbackUncertain,required TResult Function( String entryId,  String groupId,  bool? filled)  completed,required TResult Function( WebTotpBindErrorView error)  failed,}) {final _that = this;
switch (_that) {
case WebTotpBindPhaseView_PendingConfirm():
return pendingConfirm();case WebTotpBindPhaseView_Saving():
return saving();case WebTotpBindPhaseView_ReadbackUncertain():
return readbackUncertain();case WebTotpBindPhaseView_Completed():
return completed(_that.entryId,_that.groupId,_that.filled);case WebTotpBindPhaseView_Failed():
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  pendingConfirm,TResult? Function()?  saving,TResult? Function()?  readbackUncertain,TResult? Function( String entryId,  String groupId,  bool? filled)?  completed,TResult? Function( WebTotpBindErrorView error)?  failed,}) {final _that = this;
switch (_that) {
case WebTotpBindPhaseView_PendingConfirm() when pendingConfirm != null:
return pendingConfirm();case WebTotpBindPhaseView_Saving() when saving != null:
return saving();case WebTotpBindPhaseView_ReadbackUncertain() when readbackUncertain != null:
return readbackUncertain();case WebTotpBindPhaseView_Completed() when completed != null:
return completed(_that.entryId,_that.groupId,_that.filled);case WebTotpBindPhaseView_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class WebTotpBindPhaseView_PendingConfirm extends WebTotpBindPhaseView {
  const WebTotpBindPhaseView_PendingConfirm(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindPhaseView_PendingConfirm);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'WebTotpBindPhaseView.pendingConfirm()';
}


}




/// @nodoc


class WebTotpBindPhaseView_Saving extends WebTotpBindPhaseView {
  const WebTotpBindPhaseView_Saving(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindPhaseView_Saving);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'WebTotpBindPhaseView.saving()';
}


}




/// @nodoc


class WebTotpBindPhaseView_ReadbackUncertain extends WebTotpBindPhaseView {
  const WebTotpBindPhaseView_ReadbackUncertain(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindPhaseView_ReadbackUncertain);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'WebTotpBindPhaseView.readbackUncertain()';
}


}




/// @nodoc


class WebTotpBindPhaseView_Completed extends WebTotpBindPhaseView {
  const WebTotpBindPhaseView_Completed({required this.entryId, required this.groupId, this.filled}): super._();
  

 final  String entryId;
 final  String groupId;
 final  bool? filled;

/// Create a copy of WebTotpBindPhaseView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WebTotpBindPhaseView_CompletedCopyWith<WebTotpBindPhaseView_Completed> get copyWith => _$WebTotpBindPhaseView_CompletedCopyWithImpl<WebTotpBindPhaseView_Completed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindPhaseView_Completed&&(identical(other.entryId, entryId) || other.entryId == entryId)&&(identical(other.groupId, groupId) || other.groupId == groupId)&&(identical(other.filled, filled) || other.filled == filled));
}


@override
int get hashCode => Object.hash(runtimeType,entryId,groupId,filled);

@override
String toString() {
  return 'WebTotpBindPhaseView.completed(entryId: $entryId, groupId: $groupId, filled: $filled)';
}


}

/// @nodoc
abstract mixin class $WebTotpBindPhaseView_CompletedCopyWith<$Res> implements $WebTotpBindPhaseViewCopyWith<$Res> {
  factory $WebTotpBindPhaseView_CompletedCopyWith(WebTotpBindPhaseView_Completed value, $Res Function(WebTotpBindPhaseView_Completed) _then) = _$WebTotpBindPhaseView_CompletedCopyWithImpl;
@useResult
$Res call({
 String entryId, String groupId, bool? filled
});




}
/// @nodoc
class _$WebTotpBindPhaseView_CompletedCopyWithImpl<$Res>
    implements $WebTotpBindPhaseView_CompletedCopyWith<$Res> {
  _$WebTotpBindPhaseView_CompletedCopyWithImpl(this._self, this._then);

  final WebTotpBindPhaseView_Completed _self;
  final $Res Function(WebTotpBindPhaseView_Completed) _then;

/// Create a copy of WebTotpBindPhaseView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? entryId = null,Object? groupId = null,Object? filled = freezed,}) {
  return _then(WebTotpBindPhaseView_Completed(
entryId: null == entryId ? _self.entryId : entryId // ignore: cast_nullable_to_non_nullable
as String,groupId: null == groupId ? _self.groupId : groupId // ignore: cast_nullable_to_non_nullable
as String,filled: freezed == filled ? _self.filled : filled // ignore: cast_nullable_to_non_nullable
as bool?,
  ));
}


}

/// @nodoc


class WebTotpBindPhaseView_Failed extends WebTotpBindPhaseView {
  const WebTotpBindPhaseView_Failed({required this.error}): super._();
  

 final  WebTotpBindErrorView error;

/// Create a copy of WebTotpBindPhaseView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WebTotpBindPhaseView_FailedCopyWith<WebTotpBindPhaseView_Failed> get copyWith => _$WebTotpBindPhaseView_FailedCopyWithImpl<WebTotpBindPhaseView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindPhaseView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'WebTotpBindPhaseView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $WebTotpBindPhaseView_FailedCopyWith<$Res> implements $WebTotpBindPhaseViewCopyWith<$Res> {
  factory $WebTotpBindPhaseView_FailedCopyWith(WebTotpBindPhaseView_Failed value, $Res Function(WebTotpBindPhaseView_Failed) _then) = _$WebTotpBindPhaseView_FailedCopyWithImpl;
@useResult
$Res call({
 WebTotpBindErrorView error
});




}
/// @nodoc
class _$WebTotpBindPhaseView_FailedCopyWithImpl<$Res>
    implements $WebTotpBindPhaseView_FailedCopyWith<$Res> {
  _$WebTotpBindPhaseView_FailedCopyWithImpl(this._self, this._then);

  final WebTotpBindPhaseView_Failed _self;
  final $Res Function(WebTotpBindPhaseView_Failed) _then;

/// Create a copy of WebTotpBindPhaseView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(WebTotpBindPhaseView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as WebTotpBindErrorView,
  ));
}


}

/// @nodoc
mixin _$WebTotpBindTargetInput {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindTargetInput);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'WebTotpBindTargetInput()';
}


}

/// @nodoc
class $WebTotpBindTargetInputCopyWith<$Res>  {
$WebTotpBindTargetInputCopyWith(WebTotpBindTargetInput _, $Res Function(WebTotpBindTargetInput) __);
}


/// Adds pattern-matching-related methods to [WebTotpBindTargetInput].
extension WebTotpBindTargetInputPatterns on WebTotpBindTargetInput {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( WebTotpBindTargetInput_Existing value)?  existing,TResult Function( WebTotpBindTargetInput_NewLogin value)?  newLogin,required TResult orElse(),}){
final _that = this;
switch (_that) {
case WebTotpBindTargetInput_Existing() when existing != null:
return existing(_that);case WebTotpBindTargetInput_NewLogin() when newLogin != null:
return newLogin(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( WebTotpBindTargetInput_Existing value)  existing,required TResult Function( WebTotpBindTargetInput_NewLogin value)  newLogin,}){
final _that = this;
switch (_that) {
case WebTotpBindTargetInput_Existing():
return existing(_that);case WebTotpBindTargetInput_NewLogin():
return newLogin(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( WebTotpBindTargetInput_Existing value)?  existing,TResult? Function( WebTotpBindTargetInput_NewLogin value)?  newLogin,}){
final _that = this;
switch (_that) {
case WebTotpBindTargetInput_Existing() when existing != null:
return existing(_that);case WebTotpBindTargetInput_NewLogin() when newLogin != null:
return newLogin(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String entryId)?  existing,TResult Function( String title,  String username,  String url)?  newLogin,required TResult orElse(),}) {final _that = this;
switch (_that) {
case WebTotpBindTargetInput_Existing() when existing != null:
return existing(_that.entryId);case WebTotpBindTargetInput_NewLogin() when newLogin != null:
return newLogin(_that.title,_that.username,_that.url);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String entryId)  existing,required TResult Function( String title,  String username,  String url)  newLogin,}) {final _that = this;
switch (_that) {
case WebTotpBindTargetInput_Existing():
return existing(_that.entryId);case WebTotpBindTargetInput_NewLogin():
return newLogin(_that.title,_that.username,_that.url);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String entryId)?  existing,TResult? Function( String title,  String username,  String url)?  newLogin,}) {final _that = this;
switch (_that) {
case WebTotpBindTargetInput_Existing() when existing != null:
return existing(_that.entryId);case WebTotpBindTargetInput_NewLogin() when newLogin != null:
return newLogin(_that.title,_that.username,_that.url);case _:
  return null;

}
}

}

/// @nodoc


class WebTotpBindTargetInput_Existing extends WebTotpBindTargetInput {
  const WebTotpBindTargetInput_Existing({required this.entryId}): super._();
  

 final  String entryId;

/// Create a copy of WebTotpBindTargetInput
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WebTotpBindTargetInput_ExistingCopyWith<WebTotpBindTargetInput_Existing> get copyWith => _$WebTotpBindTargetInput_ExistingCopyWithImpl<WebTotpBindTargetInput_Existing>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindTargetInput_Existing&&(identical(other.entryId, entryId) || other.entryId == entryId));
}


@override
int get hashCode => Object.hash(runtimeType,entryId);

@override
String toString() {
  return 'WebTotpBindTargetInput.existing(entryId: $entryId)';
}


}

/// @nodoc
abstract mixin class $WebTotpBindTargetInput_ExistingCopyWith<$Res> implements $WebTotpBindTargetInputCopyWith<$Res> {
  factory $WebTotpBindTargetInput_ExistingCopyWith(WebTotpBindTargetInput_Existing value, $Res Function(WebTotpBindTargetInput_Existing) _then) = _$WebTotpBindTargetInput_ExistingCopyWithImpl;
@useResult
$Res call({
 String entryId
});




}
/// @nodoc
class _$WebTotpBindTargetInput_ExistingCopyWithImpl<$Res>
    implements $WebTotpBindTargetInput_ExistingCopyWith<$Res> {
  _$WebTotpBindTargetInput_ExistingCopyWithImpl(this._self, this._then);

  final WebTotpBindTargetInput_Existing _self;
  final $Res Function(WebTotpBindTargetInput_Existing) _then;

/// Create a copy of WebTotpBindTargetInput
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? entryId = null,}) {
  return _then(WebTotpBindTargetInput_Existing(
entryId: null == entryId ? _self.entryId : entryId // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class WebTotpBindTargetInput_NewLogin extends WebTotpBindTargetInput {
  const WebTotpBindTargetInput_NewLogin({required this.title, required this.username, required this.url}): super._();
  

 final  String title;
 final  String username;
 final  String url;

/// Create a copy of WebTotpBindTargetInput
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$WebTotpBindTargetInput_NewLoginCopyWith<WebTotpBindTargetInput_NewLogin> get copyWith => _$WebTotpBindTargetInput_NewLoginCopyWithImpl<WebTotpBindTargetInput_NewLogin>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is WebTotpBindTargetInput_NewLogin&&(identical(other.title, title) || other.title == title)&&(identical(other.username, username) || other.username == username)&&(identical(other.url, url) || other.url == url));
}


@override
int get hashCode => Object.hash(runtimeType,title,username,url);

@override
String toString() {
  return 'WebTotpBindTargetInput.newLogin(title: $title, username: $username, url: $url)';
}


}

/// @nodoc
abstract mixin class $WebTotpBindTargetInput_NewLoginCopyWith<$Res> implements $WebTotpBindTargetInputCopyWith<$Res> {
  factory $WebTotpBindTargetInput_NewLoginCopyWith(WebTotpBindTargetInput_NewLogin value, $Res Function(WebTotpBindTargetInput_NewLogin) _then) = _$WebTotpBindTargetInput_NewLoginCopyWithImpl;
@useResult
$Res call({
 String title, String username, String url
});




}
/// @nodoc
class _$WebTotpBindTargetInput_NewLoginCopyWithImpl<$Res>
    implements $WebTotpBindTargetInput_NewLoginCopyWith<$Res> {
  _$WebTotpBindTargetInput_NewLoginCopyWithImpl(this._self, this._then);

  final WebTotpBindTargetInput_NewLogin _self;
  final $Res Function(WebTotpBindTargetInput_NewLogin) _then;

/// Create a copy of WebTotpBindTargetInput
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? title = null,Object? username = null,Object? url = null,}) {
  return _then(WebTotpBindTargetInput_NewLogin(
title: null == title ? _self.title : title // ignore: cast_nullable_to_non_nullable
as String,username: null == username ? _self.username : username // ignore: cast_nullable_to_non_nullable
as String,url: null == url ? _self.url : url // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
