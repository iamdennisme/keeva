// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'access.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$DropContextView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DropContextView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'DropContextView()';
}


}

/// @nodoc
class $DropContextViewCopyWith<$Res>  {
$DropContextViewCopyWith(DropContextView _, $Res Function(DropContextView) __);
}


/// Adds pattern-matching-related methods to [DropContextView].
extension DropContextViewPatterns on DropContextView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( DropContextView_Access value)?  access,TResult Function( DropContextView_TotpSetup value)?  totpSetup,required TResult orElse(),}){
final _that = this;
switch (_that) {
case DropContextView_Access() when access != null:
return access(_that);case DropContextView_TotpSetup() when totpSetup != null:
return totpSetup(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( DropContextView_Access value)  access,required TResult Function( DropContextView_TotpSetup value)  totpSetup,}){
final _that = this;
switch (_that) {
case DropContextView_Access():
return access(_that);case DropContextView_TotpSetup():
return totpSetup(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( DropContextView_Access value)?  access,TResult? Function( DropContextView_TotpSetup value)?  totpSetup,}){
final _that = this;
switch (_that) {
case DropContextView_Access() when access != null:
return access(_that);case DropContextView_TotpSetup() when totpSetup != null:
return totpSetup(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  access,TResult Function( String session,  String? revision)?  totpSetup,required TResult orElse(),}) {final _that = this;
switch (_that) {
case DropContextView_Access() when access != null:
return access();case DropContextView_TotpSetup() when totpSetup != null:
return totpSetup(_that.session,_that.revision);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  access,required TResult Function( String session,  String? revision)  totpSetup,}) {final _that = this;
switch (_that) {
case DropContextView_Access():
return access();case DropContextView_TotpSetup():
return totpSetup(_that.session,_that.revision);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  access,TResult? Function( String session,  String? revision)?  totpSetup,}) {final _that = this;
switch (_that) {
case DropContextView_Access() when access != null:
return access();case DropContextView_TotpSetup() when totpSetup != null:
return totpSetup(_that.session,_that.revision);case _:
  return null;

}
}

}

/// @nodoc


class DropContextView_Access extends DropContextView {
  const DropContextView_Access(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DropContextView_Access);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'DropContextView.access()';
}


}




/// @nodoc


class DropContextView_TotpSetup extends DropContextView {
  const DropContextView_TotpSetup({required this.session, this.revision}): super._();
  

 final  String session;
 final  String? revision;

/// Create a copy of DropContextView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DropContextView_TotpSetupCopyWith<DropContextView_TotpSetup> get copyWith => _$DropContextView_TotpSetupCopyWithImpl<DropContextView_TotpSetup>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DropContextView_TotpSetup&&(identical(other.session, session) || other.session == session)&&(identical(other.revision, revision) || other.revision == revision));
}


@override
int get hashCode => Object.hash(runtimeType,session,revision);

@override
String toString() {
  return 'DropContextView.totpSetup(session: $session, revision: $revision)';
}


}

/// @nodoc
abstract mixin class $DropContextView_TotpSetupCopyWith<$Res> implements $DropContextViewCopyWith<$Res> {
  factory $DropContextView_TotpSetupCopyWith(DropContextView_TotpSetup value, $Res Function(DropContextView_TotpSetup) _then) = _$DropContextView_TotpSetupCopyWithImpl;
@useResult
$Res call({
 String session, String? revision
});




}
/// @nodoc
class _$DropContextView_TotpSetupCopyWithImpl<$Res>
    implements $DropContextView_TotpSetupCopyWith<$Res> {
  _$DropContextView_TotpSetupCopyWithImpl(this._self, this._then);

  final DropContextView_TotpSetup _self;
  final $Res Function(DropContextView_TotpSetup) _then;

/// Create a copy of DropContextView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? session = null,Object? revision = freezed,}) {
  return _then(DropContextView_TotpSetup(
session: null == session ? _self.session : session // ignore: cast_nullable_to_non_nullable
as String,revision: freezed == revision ? _self.revision : revision // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc
mixin _$FileDropOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is FileDropOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'FileDropOutcomeView()';
}


}

/// @nodoc
class $FileDropOutcomeViewCopyWith<$Res>  {
$FileDropOutcomeViewCopyWith(FileDropOutcomeView _, $Res Function(FileDropOutcomeView) __);
}


/// Adds pattern-matching-related methods to [FileDropOutcomeView].
extension FileDropOutcomeViewPatterns on FileDropOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( FileDropOutcomeView_Handled value)?  handled,TResult Function( FileDropOutcomeView_TotpSetup value)?  totpSetup,required TResult orElse(),}){
final _that = this;
switch (_that) {
case FileDropOutcomeView_Handled() when handled != null:
return handled(_that);case FileDropOutcomeView_TotpSetup() when totpSetup != null:
return totpSetup(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( FileDropOutcomeView_Handled value)  handled,required TResult Function( FileDropOutcomeView_TotpSetup value)  totpSetup,}){
final _that = this;
switch (_that) {
case FileDropOutcomeView_Handled():
return handled(_that);case FileDropOutcomeView_TotpSetup():
return totpSetup(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( FileDropOutcomeView_Handled value)?  handled,TResult? Function( FileDropOutcomeView_TotpSetup value)?  totpSetup,}){
final _that = this;
switch (_that) {
case FileDropOutcomeView_Handled() when handled != null:
return handled(_that);case FileDropOutcomeView_TotpSetup() when totpSetup != null:
return totpSetup(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  handled,TResult Function( TotpSetupStatusView status)?  totpSetup,required TResult orElse(),}) {final _that = this;
switch (_that) {
case FileDropOutcomeView_Handled() when handled != null:
return handled();case FileDropOutcomeView_TotpSetup() when totpSetup != null:
return totpSetup(_that.status);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  handled,required TResult Function( TotpSetupStatusView status)  totpSetup,}) {final _that = this;
switch (_that) {
case FileDropOutcomeView_Handled():
return handled();case FileDropOutcomeView_TotpSetup():
return totpSetup(_that.status);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  handled,TResult? Function( TotpSetupStatusView status)?  totpSetup,}) {final _that = this;
switch (_that) {
case FileDropOutcomeView_Handled() when handled != null:
return handled();case FileDropOutcomeView_TotpSetup() when totpSetup != null:
return totpSetup(_that.status);case _:
  return null;

}
}

}

/// @nodoc


class FileDropOutcomeView_Handled extends FileDropOutcomeView {
  const FileDropOutcomeView_Handled(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is FileDropOutcomeView_Handled);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'FileDropOutcomeView.handled()';
}


}




/// @nodoc


class FileDropOutcomeView_TotpSetup extends FileDropOutcomeView {
  const FileDropOutcomeView_TotpSetup({required this.status}): super._();
  

 final  TotpSetupStatusView status;

/// Create a copy of FileDropOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$FileDropOutcomeView_TotpSetupCopyWith<FileDropOutcomeView_TotpSetup> get copyWith => _$FileDropOutcomeView_TotpSetupCopyWithImpl<FileDropOutcomeView_TotpSetup>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is FileDropOutcomeView_TotpSetup&&(identical(other.status, status) || other.status == status));
}


@override
int get hashCode => Object.hash(runtimeType,status);

@override
String toString() {
  return 'FileDropOutcomeView.totpSetup(status: $status)';
}


}

/// @nodoc
abstract mixin class $FileDropOutcomeView_TotpSetupCopyWith<$Res> implements $FileDropOutcomeViewCopyWith<$Res> {
  factory $FileDropOutcomeView_TotpSetupCopyWith(FileDropOutcomeView_TotpSetup value, $Res Function(FileDropOutcomeView_TotpSetup) _then) = _$FileDropOutcomeView_TotpSetupCopyWithImpl;
@useResult
$Res call({
 TotpSetupStatusView status
});


$TotpSetupStatusViewCopyWith<$Res> get status;

}
/// @nodoc
class _$FileDropOutcomeView_TotpSetupCopyWithImpl<$Res>
    implements $FileDropOutcomeView_TotpSetupCopyWith<$Res> {
  _$FileDropOutcomeView_TotpSetupCopyWithImpl(this._self, this._then);

  final FileDropOutcomeView_TotpSetup _self;
  final $Res Function(FileDropOutcomeView_TotpSetup) _then;

/// Create a copy of FileDropOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? status = null,}) {
  return _then(FileDropOutcomeView_TotpSetup(
status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as TotpSetupStatusView,
  ));
}

/// Create a copy of FileDropOutcomeView
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$TotpSetupStatusViewCopyWith<$Res> get status {
  
  return $TotpSetupStatusViewCopyWith<$Res>(_self.status, (value) {
    return _then(_self.copyWith(status: value));
  });
}
}

/// @nodoc
mixin _$QuickUnlockOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is QuickUnlockOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'QuickUnlockOutcomeView()';
}


}

/// @nodoc
class $QuickUnlockOutcomeViewCopyWith<$Res>  {
$QuickUnlockOutcomeViewCopyWith(QuickUnlockOutcomeView _, $Res Function(QuickUnlockOutcomeView) __);
}


/// Adds pattern-matching-related methods to [QuickUnlockOutcomeView].
extension QuickUnlockOutcomeViewPatterns on QuickUnlockOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( QuickUnlockOutcomeView_Enabled value)?  enabled,TResult Function( QuickUnlockOutcomeView_Disabled value)?  disabled,TResult Function( QuickUnlockOutcomeView_Failed value)?  failed,TResult Function( QuickUnlockOutcomeView_Unchanged value)?  unchanged,required TResult orElse(),}){
final _that = this;
switch (_that) {
case QuickUnlockOutcomeView_Enabled() when enabled != null:
return enabled(_that);case QuickUnlockOutcomeView_Disabled() when disabled != null:
return disabled(_that);case QuickUnlockOutcomeView_Failed() when failed != null:
return failed(_that);case QuickUnlockOutcomeView_Unchanged() when unchanged != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( QuickUnlockOutcomeView_Enabled value)  enabled,required TResult Function( QuickUnlockOutcomeView_Disabled value)  disabled,required TResult Function( QuickUnlockOutcomeView_Failed value)  failed,required TResult Function( QuickUnlockOutcomeView_Unchanged value)  unchanged,}){
final _that = this;
switch (_that) {
case QuickUnlockOutcomeView_Enabled():
return enabled(_that);case QuickUnlockOutcomeView_Disabled():
return disabled(_that);case QuickUnlockOutcomeView_Failed():
return failed(_that);case QuickUnlockOutcomeView_Unchanged():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( QuickUnlockOutcomeView_Enabled value)?  enabled,TResult? Function( QuickUnlockOutcomeView_Disabled value)?  disabled,TResult? Function( QuickUnlockOutcomeView_Failed value)?  failed,TResult? Function( QuickUnlockOutcomeView_Unchanged value)?  unchanged,}){
final _that = this;
switch (_that) {
case QuickUnlockOutcomeView_Enabled() when enabled != null:
return enabled(_that);case QuickUnlockOutcomeView_Disabled() when disabled != null:
return disabled(_that);case QuickUnlockOutcomeView_Failed() when failed != null:
return failed(_that);case QuickUnlockOutcomeView_Unchanged() when unchanged != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  enabled,TResult Function()?  disabled,TResult Function( QuickUnlockErrorView error)?  failed,TResult Function()?  unchanged,required TResult orElse(),}) {final _that = this;
switch (_that) {
case QuickUnlockOutcomeView_Enabled() when enabled != null:
return enabled();case QuickUnlockOutcomeView_Disabled() when disabled != null:
return disabled();case QuickUnlockOutcomeView_Failed() when failed != null:
return failed(_that.error);case QuickUnlockOutcomeView_Unchanged() when unchanged != null:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  enabled,required TResult Function()  disabled,required TResult Function( QuickUnlockErrorView error)  failed,required TResult Function()  unchanged,}) {final _that = this;
switch (_that) {
case QuickUnlockOutcomeView_Enabled():
return enabled();case QuickUnlockOutcomeView_Disabled():
return disabled();case QuickUnlockOutcomeView_Failed():
return failed(_that.error);case QuickUnlockOutcomeView_Unchanged():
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  enabled,TResult? Function()?  disabled,TResult? Function( QuickUnlockErrorView error)?  failed,TResult? Function()?  unchanged,}) {final _that = this;
switch (_that) {
case QuickUnlockOutcomeView_Enabled() when enabled != null:
return enabled();case QuickUnlockOutcomeView_Disabled() when disabled != null:
return disabled();case QuickUnlockOutcomeView_Failed() when failed != null:
return failed(_that.error);case QuickUnlockOutcomeView_Unchanged() when unchanged != null:
return unchanged();case _:
  return null;

}
}

}

/// @nodoc


class QuickUnlockOutcomeView_Enabled extends QuickUnlockOutcomeView {
  const QuickUnlockOutcomeView_Enabled(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is QuickUnlockOutcomeView_Enabled);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'QuickUnlockOutcomeView.enabled()';
}


}




/// @nodoc


class QuickUnlockOutcomeView_Disabled extends QuickUnlockOutcomeView {
  const QuickUnlockOutcomeView_Disabled(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is QuickUnlockOutcomeView_Disabled);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'QuickUnlockOutcomeView.disabled()';
}


}




/// @nodoc


class QuickUnlockOutcomeView_Failed extends QuickUnlockOutcomeView {
  const QuickUnlockOutcomeView_Failed({required this.error}): super._();
  

 final  QuickUnlockErrorView error;

/// Create a copy of QuickUnlockOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$QuickUnlockOutcomeView_FailedCopyWith<QuickUnlockOutcomeView_Failed> get copyWith => _$QuickUnlockOutcomeView_FailedCopyWithImpl<QuickUnlockOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is QuickUnlockOutcomeView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'QuickUnlockOutcomeView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $QuickUnlockOutcomeView_FailedCopyWith<$Res> implements $QuickUnlockOutcomeViewCopyWith<$Res> {
  factory $QuickUnlockOutcomeView_FailedCopyWith(QuickUnlockOutcomeView_Failed value, $Res Function(QuickUnlockOutcomeView_Failed) _then) = _$QuickUnlockOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 QuickUnlockErrorView error
});




}
/// @nodoc
class _$QuickUnlockOutcomeView_FailedCopyWithImpl<$Res>
    implements $QuickUnlockOutcomeView_FailedCopyWith<$Res> {
  _$QuickUnlockOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final QuickUnlockOutcomeView_Failed _self;
  final $Res Function(QuickUnlockOutcomeView_Failed) _then;

/// Create a copy of QuickUnlockOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(QuickUnlockOutcomeView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as QuickUnlockErrorView,
  ));
}


}

/// @nodoc


class QuickUnlockOutcomeView_Unchanged extends QuickUnlockOutcomeView {
  const QuickUnlockOutcomeView_Unchanged(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is QuickUnlockOutcomeView_Unchanged);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'QuickUnlockOutcomeView.unchanged()';
}


}




/// @nodoc
mixin _$RecoveryActionKindView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryActionKindView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RecoveryActionKindView()';
}


}

/// @nodoc
class $RecoveryActionKindViewCopyWith<$Res>  {
$RecoveryActionKindViewCopyWith(RecoveryActionKindView _, $Res Function(RecoveryActionKindView) __);
}


/// Adds pattern-matching-related methods to [RecoveryActionKindView].
extension RecoveryActionKindViewPatterns on RecoveryActionKindView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( RecoveryActionKindView_PickOriginalFile value)?  pickOriginalFile,TResult Function( RecoveryActionKindView_Relocate value)?  relocate,TResult Function( RecoveryActionKindView_ReauthorizeDropbox value)?  reauthorizeDropbox,TResult Function( RecoveryActionKindView_ReauthorizeOneDrive value)?  reauthorizeOneDrive,TResult Function( RecoveryActionKindView_ReauthorizeWebDav value)?  reauthorizeWebDav,TResult Function( RecoveryActionKindView_Retry value)?  retry,TResult Function( RecoveryActionKindView_OpenOfflineCache value)?  openOfflineCache,TResult Function( RecoveryActionKindView_ChooseAnother value)?  chooseAnother,required TResult orElse(),}){
final _that = this;
switch (_that) {
case RecoveryActionKindView_PickOriginalFile() when pickOriginalFile != null:
return pickOriginalFile(_that);case RecoveryActionKindView_Relocate() when relocate != null:
return relocate(_that);case RecoveryActionKindView_ReauthorizeDropbox() when reauthorizeDropbox != null:
return reauthorizeDropbox(_that);case RecoveryActionKindView_ReauthorizeOneDrive() when reauthorizeOneDrive != null:
return reauthorizeOneDrive(_that);case RecoveryActionKindView_ReauthorizeWebDav() when reauthorizeWebDav != null:
return reauthorizeWebDav(_that);case RecoveryActionKindView_Retry() when retry != null:
return retry(_that);case RecoveryActionKindView_OpenOfflineCache() when openOfflineCache != null:
return openOfflineCache(_that);case RecoveryActionKindView_ChooseAnother() when chooseAnother != null:
return chooseAnother(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( RecoveryActionKindView_PickOriginalFile value)  pickOriginalFile,required TResult Function( RecoveryActionKindView_Relocate value)  relocate,required TResult Function( RecoveryActionKindView_ReauthorizeDropbox value)  reauthorizeDropbox,required TResult Function( RecoveryActionKindView_ReauthorizeOneDrive value)  reauthorizeOneDrive,required TResult Function( RecoveryActionKindView_ReauthorizeWebDav value)  reauthorizeWebDav,required TResult Function( RecoveryActionKindView_Retry value)  retry,required TResult Function( RecoveryActionKindView_OpenOfflineCache value)  openOfflineCache,required TResult Function( RecoveryActionKindView_ChooseAnother value)  chooseAnother,}){
final _that = this;
switch (_that) {
case RecoveryActionKindView_PickOriginalFile():
return pickOriginalFile(_that);case RecoveryActionKindView_Relocate():
return relocate(_that);case RecoveryActionKindView_ReauthorizeDropbox():
return reauthorizeDropbox(_that);case RecoveryActionKindView_ReauthorizeOneDrive():
return reauthorizeOneDrive(_that);case RecoveryActionKindView_ReauthorizeWebDav():
return reauthorizeWebDav(_that);case RecoveryActionKindView_Retry():
return retry(_that);case RecoveryActionKindView_OpenOfflineCache():
return openOfflineCache(_that);case RecoveryActionKindView_ChooseAnother():
return chooseAnother(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( RecoveryActionKindView_PickOriginalFile value)?  pickOriginalFile,TResult? Function( RecoveryActionKindView_Relocate value)?  relocate,TResult? Function( RecoveryActionKindView_ReauthorizeDropbox value)?  reauthorizeDropbox,TResult? Function( RecoveryActionKindView_ReauthorizeOneDrive value)?  reauthorizeOneDrive,TResult? Function( RecoveryActionKindView_ReauthorizeWebDav value)?  reauthorizeWebDav,TResult? Function( RecoveryActionKindView_Retry value)?  retry,TResult? Function( RecoveryActionKindView_OpenOfflineCache value)?  openOfflineCache,TResult? Function( RecoveryActionKindView_ChooseAnother value)?  chooseAnother,}){
final _that = this;
switch (_that) {
case RecoveryActionKindView_PickOriginalFile() when pickOriginalFile != null:
return pickOriginalFile(_that);case RecoveryActionKindView_Relocate() when relocate != null:
return relocate(_that);case RecoveryActionKindView_ReauthorizeDropbox() when reauthorizeDropbox != null:
return reauthorizeDropbox(_that);case RecoveryActionKindView_ReauthorizeOneDrive() when reauthorizeOneDrive != null:
return reauthorizeOneDrive(_that);case RecoveryActionKindView_ReauthorizeWebDav() when reauthorizeWebDav != null:
return reauthorizeWebDav(_that);case RecoveryActionKindView_Retry() when retry != null:
return retry(_that);case RecoveryActionKindView_OpenOfflineCache() when openOfflineCache != null:
return openOfflineCache(_that);case RecoveryActionKindView_ChooseAnother() when chooseAnother != null:
return chooseAnother(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  pickOriginalFile,TResult Function()?  relocate,TResult Function()?  reauthorizeDropbox,TResult Function()?  reauthorizeOneDrive,TResult Function( String connectionId)?  reauthorizeWebDav,TResult Function()?  retry,TResult Function()?  openOfflineCache,TResult Function()?  chooseAnother,required TResult orElse(),}) {final _that = this;
switch (_that) {
case RecoveryActionKindView_PickOriginalFile() when pickOriginalFile != null:
return pickOriginalFile();case RecoveryActionKindView_Relocate() when relocate != null:
return relocate();case RecoveryActionKindView_ReauthorizeDropbox() when reauthorizeDropbox != null:
return reauthorizeDropbox();case RecoveryActionKindView_ReauthorizeOneDrive() when reauthorizeOneDrive != null:
return reauthorizeOneDrive();case RecoveryActionKindView_ReauthorizeWebDav() when reauthorizeWebDav != null:
return reauthorizeWebDav(_that.connectionId);case RecoveryActionKindView_Retry() when retry != null:
return retry();case RecoveryActionKindView_OpenOfflineCache() when openOfflineCache != null:
return openOfflineCache();case RecoveryActionKindView_ChooseAnother() when chooseAnother != null:
return chooseAnother();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  pickOriginalFile,required TResult Function()  relocate,required TResult Function()  reauthorizeDropbox,required TResult Function()  reauthorizeOneDrive,required TResult Function( String connectionId)  reauthorizeWebDav,required TResult Function()  retry,required TResult Function()  openOfflineCache,required TResult Function()  chooseAnother,}) {final _that = this;
switch (_that) {
case RecoveryActionKindView_PickOriginalFile():
return pickOriginalFile();case RecoveryActionKindView_Relocate():
return relocate();case RecoveryActionKindView_ReauthorizeDropbox():
return reauthorizeDropbox();case RecoveryActionKindView_ReauthorizeOneDrive():
return reauthorizeOneDrive();case RecoveryActionKindView_ReauthorizeWebDav():
return reauthorizeWebDav(_that.connectionId);case RecoveryActionKindView_Retry():
return retry();case RecoveryActionKindView_OpenOfflineCache():
return openOfflineCache();case RecoveryActionKindView_ChooseAnother():
return chooseAnother();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  pickOriginalFile,TResult? Function()?  relocate,TResult? Function()?  reauthorizeDropbox,TResult? Function()?  reauthorizeOneDrive,TResult? Function( String connectionId)?  reauthorizeWebDav,TResult? Function()?  retry,TResult? Function()?  openOfflineCache,TResult? Function()?  chooseAnother,}) {final _that = this;
switch (_that) {
case RecoveryActionKindView_PickOriginalFile() when pickOriginalFile != null:
return pickOriginalFile();case RecoveryActionKindView_Relocate() when relocate != null:
return relocate();case RecoveryActionKindView_ReauthorizeDropbox() when reauthorizeDropbox != null:
return reauthorizeDropbox();case RecoveryActionKindView_ReauthorizeOneDrive() when reauthorizeOneDrive != null:
return reauthorizeOneDrive();case RecoveryActionKindView_ReauthorizeWebDav() when reauthorizeWebDav != null:
return reauthorizeWebDav(_that.connectionId);case RecoveryActionKindView_Retry() when retry != null:
return retry();case RecoveryActionKindView_OpenOfflineCache() when openOfflineCache != null:
return openOfflineCache();case RecoveryActionKindView_ChooseAnother() when chooseAnother != null:
return chooseAnother();case _:
  return null;

}
}

}

/// @nodoc


class RecoveryActionKindView_PickOriginalFile extends RecoveryActionKindView {
  const RecoveryActionKindView_PickOriginalFile(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryActionKindView_PickOriginalFile);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RecoveryActionKindView.pickOriginalFile()';
}


}




/// @nodoc


class RecoveryActionKindView_Relocate extends RecoveryActionKindView {
  const RecoveryActionKindView_Relocate(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryActionKindView_Relocate);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RecoveryActionKindView.relocate()';
}


}




/// @nodoc


class RecoveryActionKindView_ReauthorizeDropbox extends RecoveryActionKindView {
  const RecoveryActionKindView_ReauthorizeDropbox(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryActionKindView_ReauthorizeDropbox);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RecoveryActionKindView.reauthorizeDropbox()';
}


}




/// @nodoc


class RecoveryActionKindView_ReauthorizeOneDrive extends RecoveryActionKindView {
  const RecoveryActionKindView_ReauthorizeOneDrive(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryActionKindView_ReauthorizeOneDrive);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RecoveryActionKindView.reauthorizeOneDrive()';
}


}




/// @nodoc


class RecoveryActionKindView_ReauthorizeWebDav extends RecoveryActionKindView {
  const RecoveryActionKindView_ReauthorizeWebDav({required this.connectionId}): super._();
  

 final  String connectionId;

/// Create a copy of RecoveryActionKindView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RecoveryActionKindView_ReauthorizeWebDavCopyWith<RecoveryActionKindView_ReauthorizeWebDav> get copyWith => _$RecoveryActionKindView_ReauthorizeWebDavCopyWithImpl<RecoveryActionKindView_ReauthorizeWebDav>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryActionKindView_ReauthorizeWebDav&&(identical(other.connectionId, connectionId) || other.connectionId == connectionId));
}


@override
int get hashCode => Object.hash(runtimeType,connectionId);

@override
String toString() {
  return 'RecoveryActionKindView.reauthorizeWebDav(connectionId: $connectionId)';
}


}

/// @nodoc
abstract mixin class $RecoveryActionKindView_ReauthorizeWebDavCopyWith<$Res> implements $RecoveryActionKindViewCopyWith<$Res> {
  factory $RecoveryActionKindView_ReauthorizeWebDavCopyWith(RecoveryActionKindView_ReauthorizeWebDav value, $Res Function(RecoveryActionKindView_ReauthorizeWebDav) _then) = _$RecoveryActionKindView_ReauthorizeWebDavCopyWithImpl;
@useResult
$Res call({
 String connectionId
});




}
/// @nodoc
class _$RecoveryActionKindView_ReauthorizeWebDavCopyWithImpl<$Res>
    implements $RecoveryActionKindView_ReauthorizeWebDavCopyWith<$Res> {
  _$RecoveryActionKindView_ReauthorizeWebDavCopyWithImpl(this._self, this._then);

  final RecoveryActionKindView_ReauthorizeWebDav _self;
  final $Res Function(RecoveryActionKindView_ReauthorizeWebDav) _then;

/// Create a copy of RecoveryActionKindView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? connectionId = null,}) {
  return _then(RecoveryActionKindView_ReauthorizeWebDav(
connectionId: null == connectionId ? _self.connectionId : connectionId // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class RecoveryActionKindView_Retry extends RecoveryActionKindView {
  const RecoveryActionKindView_Retry(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryActionKindView_Retry);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RecoveryActionKindView.retry()';
}


}




/// @nodoc


class RecoveryActionKindView_OpenOfflineCache extends RecoveryActionKindView {
  const RecoveryActionKindView_OpenOfflineCache(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryActionKindView_OpenOfflineCache);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RecoveryActionKindView.openOfflineCache()';
}


}




/// @nodoc


class RecoveryActionKindView_ChooseAnother extends RecoveryActionKindView {
  const RecoveryActionKindView_ChooseAnother(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RecoveryActionKindView_ChooseAnother);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RecoveryActionKindView.chooseAnother()';
}


}




// dart format on
