// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'session_views.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ClipboardFieldView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardFieldView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ClipboardFieldView()';
}


}

/// @nodoc
class $ClipboardFieldViewCopyWith<$Res>  {
$ClipboardFieldViewCopyWith(ClipboardFieldView _, $Res Function(ClipboardFieldView) __);
}


/// Adds pattern-matching-related methods to [ClipboardFieldView].
extension ClipboardFieldViewPatterns on ClipboardFieldView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( ClipboardFieldView_Username value)?  username,TResult Function( ClipboardFieldView_Password value)?  password,TResult Function( ClipboardFieldView_Url value)?  url,TResult Function( ClipboardFieldView_Notes value)?  notes,TResult Function( ClipboardFieldView_Totp value)?  totp,TResult Function( ClipboardFieldView_GeneratedPassword value)?  generatedPassword,TResult Function( ClipboardFieldView_Custom value)?  custom,required TResult orElse(),}){
final _that = this;
switch (_that) {
case ClipboardFieldView_Username() when username != null:
return username(_that);case ClipboardFieldView_Password() when password != null:
return password(_that);case ClipboardFieldView_Url() when url != null:
return url(_that);case ClipboardFieldView_Notes() when notes != null:
return notes(_that);case ClipboardFieldView_Totp() when totp != null:
return totp(_that);case ClipboardFieldView_GeneratedPassword() when generatedPassword != null:
return generatedPassword(_that);case ClipboardFieldView_Custom() when custom != null:
return custom(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( ClipboardFieldView_Username value)  username,required TResult Function( ClipboardFieldView_Password value)  password,required TResult Function( ClipboardFieldView_Url value)  url,required TResult Function( ClipboardFieldView_Notes value)  notes,required TResult Function( ClipboardFieldView_Totp value)  totp,required TResult Function( ClipboardFieldView_GeneratedPassword value)  generatedPassword,required TResult Function( ClipboardFieldView_Custom value)  custom,}){
final _that = this;
switch (_that) {
case ClipboardFieldView_Username():
return username(_that);case ClipboardFieldView_Password():
return password(_that);case ClipboardFieldView_Url():
return url(_that);case ClipboardFieldView_Notes():
return notes(_that);case ClipboardFieldView_Totp():
return totp(_that);case ClipboardFieldView_GeneratedPassword():
return generatedPassword(_that);case ClipboardFieldView_Custom():
return custom(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( ClipboardFieldView_Username value)?  username,TResult? Function( ClipboardFieldView_Password value)?  password,TResult? Function( ClipboardFieldView_Url value)?  url,TResult? Function( ClipboardFieldView_Notes value)?  notes,TResult? Function( ClipboardFieldView_Totp value)?  totp,TResult? Function( ClipboardFieldView_GeneratedPassword value)?  generatedPassword,TResult? Function( ClipboardFieldView_Custom value)?  custom,}){
final _that = this;
switch (_that) {
case ClipboardFieldView_Username() when username != null:
return username(_that);case ClipboardFieldView_Password() when password != null:
return password(_that);case ClipboardFieldView_Url() when url != null:
return url(_that);case ClipboardFieldView_Notes() when notes != null:
return notes(_that);case ClipboardFieldView_Totp() when totp != null:
return totp(_that);case ClipboardFieldView_GeneratedPassword() when generatedPassword != null:
return generatedPassword(_that);case ClipboardFieldView_Custom() when custom != null:
return custom(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  username,TResult Function()?  password,TResult Function()?  url,TResult Function()?  notes,TResult Function()?  totp,TResult Function()?  generatedPassword,TResult Function( String field0)?  custom,required TResult orElse(),}) {final _that = this;
switch (_that) {
case ClipboardFieldView_Username() when username != null:
return username();case ClipboardFieldView_Password() when password != null:
return password();case ClipboardFieldView_Url() when url != null:
return url();case ClipboardFieldView_Notes() when notes != null:
return notes();case ClipboardFieldView_Totp() when totp != null:
return totp();case ClipboardFieldView_GeneratedPassword() when generatedPassword != null:
return generatedPassword();case ClipboardFieldView_Custom() when custom != null:
return custom(_that.field0);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  username,required TResult Function()  password,required TResult Function()  url,required TResult Function()  notes,required TResult Function()  totp,required TResult Function()  generatedPassword,required TResult Function( String field0)  custom,}) {final _that = this;
switch (_that) {
case ClipboardFieldView_Username():
return username();case ClipboardFieldView_Password():
return password();case ClipboardFieldView_Url():
return url();case ClipboardFieldView_Notes():
return notes();case ClipboardFieldView_Totp():
return totp();case ClipboardFieldView_GeneratedPassword():
return generatedPassword();case ClipboardFieldView_Custom():
return custom(_that.field0);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  username,TResult? Function()?  password,TResult? Function()?  url,TResult? Function()?  notes,TResult? Function()?  totp,TResult? Function()?  generatedPassword,TResult? Function( String field0)?  custom,}) {final _that = this;
switch (_that) {
case ClipboardFieldView_Username() when username != null:
return username();case ClipboardFieldView_Password() when password != null:
return password();case ClipboardFieldView_Url() when url != null:
return url();case ClipboardFieldView_Notes() when notes != null:
return notes();case ClipboardFieldView_Totp() when totp != null:
return totp();case ClipboardFieldView_GeneratedPassword() when generatedPassword != null:
return generatedPassword();case ClipboardFieldView_Custom() when custom != null:
return custom(_that.field0);case _:
  return null;

}
}

}

/// @nodoc


class ClipboardFieldView_Username extends ClipboardFieldView {
  const ClipboardFieldView_Username(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardFieldView_Username);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ClipboardFieldView.username()';
}


}




/// @nodoc


class ClipboardFieldView_Password extends ClipboardFieldView {
  const ClipboardFieldView_Password(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardFieldView_Password);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ClipboardFieldView.password()';
}


}




/// @nodoc


class ClipboardFieldView_Url extends ClipboardFieldView {
  const ClipboardFieldView_Url(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardFieldView_Url);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ClipboardFieldView.url()';
}


}




/// @nodoc


class ClipboardFieldView_Notes extends ClipboardFieldView {
  const ClipboardFieldView_Notes(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardFieldView_Notes);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ClipboardFieldView.notes()';
}


}




/// @nodoc


class ClipboardFieldView_Totp extends ClipboardFieldView {
  const ClipboardFieldView_Totp(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardFieldView_Totp);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ClipboardFieldView.totp()';
}


}




/// @nodoc


class ClipboardFieldView_GeneratedPassword extends ClipboardFieldView {
  const ClipboardFieldView_GeneratedPassword(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardFieldView_GeneratedPassword);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ClipboardFieldView.generatedPassword()';
}


}




/// @nodoc


class ClipboardFieldView_Custom extends ClipboardFieldView {
  const ClipboardFieldView_Custom(this.field0): super._();
  

 final  String field0;

/// Create a copy of ClipboardFieldView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ClipboardFieldView_CustomCopyWith<ClipboardFieldView_Custom> get copyWith => _$ClipboardFieldView_CustomCopyWithImpl<ClipboardFieldView_Custom>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardFieldView_Custom&&(identical(other.field0, field0) || other.field0 == field0));
}


@override
int get hashCode => Object.hash(runtimeType,field0);

@override
String toString() {
  return 'ClipboardFieldView.custom(field0: $field0)';
}


}

/// @nodoc
abstract mixin class $ClipboardFieldView_CustomCopyWith<$Res> implements $ClipboardFieldViewCopyWith<$Res> {
  factory $ClipboardFieldView_CustomCopyWith(ClipboardFieldView_Custom value, $Res Function(ClipboardFieldView_Custom) _then) = _$ClipboardFieldView_CustomCopyWithImpl;
@useResult
$Res call({
 String field0
});




}
/// @nodoc
class _$ClipboardFieldView_CustomCopyWithImpl<$Res>
    implements $ClipboardFieldView_CustomCopyWith<$Res> {
  _$ClipboardFieldView_CustomCopyWithImpl(this._self, this._then);

  final ClipboardFieldView_Custom _self;
  final $Res Function(ClipboardFieldView_Custom) _then;

/// Create a copy of ClipboardFieldView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? field0 = null,}) {
  return _then(ClipboardFieldView_Custom(
null == field0 ? _self.field0 : field0 // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$CreateDestinationView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateDestinationView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CreateDestinationView()';
}


}

/// @nodoc
class $CreateDestinationViewCopyWith<$Res>  {
$CreateDestinationViewCopyWith(CreateDestinationView _, $Res Function(CreateDestinationView) __);
}


/// Adds pattern-matching-related methods to [CreateDestinationView].
extension CreateDestinationViewPatterns on CreateDestinationView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( CreateDestinationView_Local value)?  local,TResult Function( CreateDestinationView_Remote value)?  remote,required TResult orElse(),}){
final _that = this;
switch (_that) {
case CreateDestinationView_Local() when local != null:
return local(_that);case CreateDestinationView_Remote() when remote != null:
return remote(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( CreateDestinationView_Local value)  local,required TResult Function( CreateDestinationView_Remote value)  remote,}){
final _that = this;
switch (_that) {
case CreateDestinationView_Local():
return local(_that);case CreateDestinationView_Remote():
return remote(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( CreateDestinationView_Local value)?  local,TResult? Function( CreateDestinationView_Remote value)?  remote,}){
final _that = this;
switch (_that) {
case CreateDestinationView_Local() when local != null:
return local(_that);case CreateDestinationView_Remote() when remote != null:
return remote(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  local,TResult Function( String connectionId,  String folderPath)?  remote,required TResult orElse(),}) {final _that = this;
switch (_that) {
case CreateDestinationView_Local() when local != null:
return local();case CreateDestinationView_Remote() when remote != null:
return remote(_that.connectionId,_that.folderPath);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  local,required TResult Function( String connectionId,  String folderPath)  remote,}) {final _that = this;
switch (_that) {
case CreateDestinationView_Local():
return local();case CreateDestinationView_Remote():
return remote(_that.connectionId,_that.folderPath);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  local,TResult? Function( String connectionId,  String folderPath)?  remote,}) {final _that = this;
switch (_that) {
case CreateDestinationView_Local() when local != null:
return local();case CreateDestinationView_Remote() when remote != null:
return remote(_that.connectionId,_that.folderPath);case _:
  return null;

}
}

}

/// @nodoc


class CreateDestinationView_Local extends CreateDestinationView {
  const CreateDestinationView_Local(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateDestinationView_Local);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CreateDestinationView.local()';
}


}




/// @nodoc


class CreateDestinationView_Remote extends CreateDestinationView {
  const CreateDestinationView_Remote({required this.connectionId, required this.folderPath}): super._();
  

 final  String connectionId;
 final  String folderPath;

/// Create a copy of CreateDestinationView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreateDestinationView_RemoteCopyWith<CreateDestinationView_Remote> get copyWith => _$CreateDestinationView_RemoteCopyWithImpl<CreateDestinationView_Remote>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateDestinationView_Remote&&(identical(other.connectionId, connectionId) || other.connectionId == connectionId)&&(identical(other.folderPath, folderPath) || other.folderPath == folderPath));
}


@override
int get hashCode => Object.hash(runtimeType,connectionId,folderPath);

@override
String toString() {
  return 'CreateDestinationView.remote(connectionId: $connectionId, folderPath: $folderPath)';
}


}

/// @nodoc
abstract mixin class $CreateDestinationView_RemoteCopyWith<$Res> implements $CreateDestinationViewCopyWith<$Res> {
  factory $CreateDestinationView_RemoteCopyWith(CreateDestinationView_Remote value, $Res Function(CreateDestinationView_Remote) _then) = _$CreateDestinationView_RemoteCopyWithImpl;
@useResult
$Res call({
 String connectionId, String folderPath
});




}
/// @nodoc
class _$CreateDestinationView_RemoteCopyWithImpl<$Res>
    implements $CreateDestinationView_RemoteCopyWith<$Res> {
  _$CreateDestinationView_RemoteCopyWithImpl(this._self, this._then);

  final CreateDestinationView_Remote _self;
  final $Res Function(CreateDestinationView_Remote) _then;

/// Create a copy of CreateDestinationView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? connectionId = null,Object? folderPath = null,}) {
  return _then(CreateDestinationView_Remote(
connectionId: null == connectionId ? _self.connectionId : connectionId // ignore: cast_nullable_to_non_nullable
as String,folderPath: null == folderPath ? _self.folderPath : folderPath // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc
mixin _$CreateKeyFilePickOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateKeyFilePickOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CreateKeyFilePickOutcomeView()';
}


}

/// @nodoc
class $CreateKeyFilePickOutcomeViewCopyWith<$Res>  {
$CreateKeyFilePickOutcomeViewCopyWith(CreateKeyFilePickOutcomeView _, $Res Function(CreateKeyFilePickOutcomeView) __);
}


/// Adds pattern-matching-related methods to [CreateKeyFilePickOutcomeView].
extension CreateKeyFilePickOutcomeViewPatterns on CreateKeyFilePickOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( CreateKeyFilePickOutcomeView_Picked value)?  picked,TResult Function( CreateKeyFilePickOutcomeView_Cancelled value)?  cancelled,TResult Function( CreateKeyFilePickOutcomeView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case CreateKeyFilePickOutcomeView_Picked() when picked != null:
return picked(_that);case CreateKeyFilePickOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case CreateKeyFilePickOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( CreateKeyFilePickOutcomeView_Picked value)  picked,required TResult Function( CreateKeyFilePickOutcomeView_Cancelled value)  cancelled,required TResult Function( CreateKeyFilePickOutcomeView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case CreateKeyFilePickOutcomeView_Picked():
return picked(_that);case CreateKeyFilePickOutcomeView_Cancelled():
return cancelled(_that);case CreateKeyFilePickOutcomeView_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( CreateKeyFilePickOutcomeView_Picked value)?  picked,TResult? Function( CreateKeyFilePickOutcomeView_Cancelled value)?  cancelled,TResult? Function( CreateKeyFilePickOutcomeView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case CreateKeyFilePickOutcomeView_Picked() when picked != null:
return picked(_that);case CreateKeyFilePickOutcomeView_Cancelled() when cancelled != null:
return cancelled(_that);case CreateKeyFilePickOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String displayName,  String directory)?  picked,TResult Function()?  cancelled,TResult Function( OpenErrorView error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case CreateKeyFilePickOutcomeView_Picked() when picked != null:
return picked(_that.displayName,_that.directory);case CreateKeyFilePickOutcomeView_Cancelled() when cancelled != null:
return cancelled();case CreateKeyFilePickOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String displayName,  String directory)  picked,required TResult Function()  cancelled,required TResult Function( OpenErrorView error)  failed,}) {final _that = this;
switch (_that) {
case CreateKeyFilePickOutcomeView_Picked():
return picked(_that.displayName,_that.directory);case CreateKeyFilePickOutcomeView_Cancelled():
return cancelled();case CreateKeyFilePickOutcomeView_Failed():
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String displayName,  String directory)?  picked,TResult? Function()?  cancelled,TResult? Function( OpenErrorView error)?  failed,}) {final _that = this;
switch (_that) {
case CreateKeyFilePickOutcomeView_Picked() when picked != null:
return picked(_that.displayName,_that.directory);case CreateKeyFilePickOutcomeView_Cancelled() when cancelled != null:
return cancelled();case CreateKeyFilePickOutcomeView_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class CreateKeyFilePickOutcomeView_Picked extends CreateKeyFilePickOutcomeView {
  const CreateKeyFilePickOutcomeView_Picked({required this.displayName, required this.directory}): super._();
  

 final  String displayName;
 final  String directory;

/// Create a copy of CreateKeyFilePickOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreateKeyFilePickOutcomeView_PickedCopyWith<CreateKeyFilePickOutcomeView_Picked> get copyWith => _$CreateKeyFilePickOutcomeView_PickedCopyWithImpl<CreateKeyFilePickOutcomeView_Picked>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateKeyFilePickOutcomeView_Picked&&(identical(other.displayName, displayName) || other.displayName == displayName)&&(identical(other.directory, directory) || other.directory == directory));
}


@override
int get hashCode => Object.hash(runtimeType,displayName,directory);

@override
String toString() {
  return 'CreateKeyFilePickOutcomeView.picked(displayName: $displayName, directory: $directory)';
}


}

/// @nodoc
abstract mixin class $CreateKeyFilePickOutcomeView_PickedCopyWith<$Res> implements $CreateKeyFilePickOutcomeViewCopyWith<$Res> {
  factory $CreateKeyFilePickOutcomeView_PickedCopyWith(CreateKeyFilePickOutcomeView_Picked value, $Res Function(CreateKeyFilePickOutcomeView_Picked) _then) = _$CreateKeyFilePickOutcomeView_PickedCopyWithImpl;
@useResult
$Res call({
 String displayName, String directory
});




}
/// @nodoc
class _$CreateKeyFilePickOutcomeView_PickedCopyWithImpl<$Res>
    implements $CreateKeyFilePickOutcomeView_PickedCopyWith<$Res> {
  _$CreateKeyFilePickOutcomeView_PickedCopyWithImpl(this._self, this._then);

  final CreateKeyFilePickOutcomeView_Picked _self;
  final $Res Function(CreateKeyFilePickOutcomeView_Picked) _then;

/// Create a copy of CreateKeyFilePickOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? displayName = null,Object? directory = null,}) {
  return _then(CreateKeyFilePickOutcomeView_Picked(
displayName: null == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String,directory: null == directory ? _self.directory : directory // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class CreateKeyFilePickOutcomeView_Cancelled extends CreateKeyFilePickOutcomeView {
  const CreateKeyFilePickOutcomeView_Cancelled(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateKeyFilePickOutcomeView_Cancelled);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'CreateKeyFilePickOutcomeView.cancelled()';
}


}




/// @nodoc


class CreateKeyFilePickOutcomeView_Failed extends CreateKeyFilePickOutcomeView {
  const CreateKeyFilePickOutcomeView_Failed({required this.error}): super._();
  

 final  OpenErrorView error;

/// Create a copy of CreateKeyFilePickOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreateKeyFilePickOutcomeView_FailedCopyWith<CreateKeyFilePickOutcomeView_Failed> get copyWith => _$CreateKeyFilePickOutcomeView_FailedCopyWithImpl<CreateKeyFilePickOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreateKeyFilePickOutcomeView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'CreateKeyFilePickOutcomeView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $CreateKeyFilePickOutcomeView_FailedCopyWith<$Res> implements $CreateKeyFilePickOutcomeViewCopyWith<$Res> {
  factory $CreateKeyFilePickOutcomeView_FailedCopyWith(CreateKeyFilePickOutcomeView_Failed value, $Res Function(CreateKeyFilePickOutcomeView_Failed) _then) = _$CreateKeyFilePickOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 OpenErrorView error
});




}
/// @nodoc
class _$CreateKeyFilePickOutcomeView_FailedCopyWithImpl<$Res>
    implements $CreateKeyFilePickOutcomeView_FailedCopyWith<$Res> {
  _$CreateKeyFilePickOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final CreateKeyFilePickOutcomeView_Failed _self;
  final $Res Function(CreateKeyFilePickOutcomeView_Failed) _then;

/// Create a copy of CreateKeyFilePickOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(CreateKeyFilePickOutcomeView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as OpenErrorView,
  ));
}


}

/// @nodoc
mixin _$CreatedKeyFileStateView {

 String? get displayName;
/// Create a copy of CreatedKeyFileStateView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreatedKeyFileStateViewCopyWith<CreatedKeyFileStateView> get copyWith => _$CreatedKeyFileStateViewCopyWithImpl<CreatedKeyFileStateView>(this as CreatedKeyFileStateView, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreatedKeyFileStateView&&(identical(other.displayName, displayName) || other.displayName == displayName));
}


@override
int get hashCode => Object.hash(runtimeType,displayName);

@override
String toString() {
  return 'CreatedKeyFileStateView(displayName: $displayName)';
}


}

/// @nodoc
abstract mixin class $CreatedKeyFileStateViewCopyWith<$Res>  {
  factory $CreatedKeyFileStateViewCopyWith(CreatedKeyFileStateView value, $Res Function(CreatedKeyFileStateView) _then) = _$CreatedKeyFileStateViewCopyWithImpl;
@useResult
$Res call({
 String? displayName
});




}
/// @nodoc
class _$CreatedKeyFileStateViewCopyWithImpl<$Res>
    implements $CreatedKeyFileStateViewCopyWith<$Res> {
  _$CreatedKeyFileStateViewCopyWithImpl(this._self, this._then);

  final CreatedKeyFileStateView _self;
  final $Res Function(CreatedKeyFileStateView) _then;

/// Create a copy of CreatedKeyFileStateView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? displayName = freezed,}) {
  return _then(_self.copyWith(
displayName: freezed == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [CreatedKeyFileStateView].
extension CreatedKeyFileStateViewPatterns on CreatedKeyFileStateView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( CreatedKeyFileStateView_Saved value)?  saved,TResult Function( CreatedKeyFileStateView_Uncertain value)?  uncertain,required TResult orElse(),}){
final _that = this;
switch (_that) {
case CreatedKeyFileStateView_Saved() when saved != null:
return saved(_that);case CreatedKeyFileStateView_Uncertain() when uncertain != null:
return uncertain(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( CreatedKeyFileStateView_Saved value)  saved,required TResult Function( CreatedKeyFileStateView_Uncertain value)  uncertain,}){
final _that = this;
switch (_that) {
case CreatedKeyFileStateView_Saved():
return saved(_that);case CreatedKeyFileStateView_Uncertain():
return uncertain(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( CreatedKeyFileStateView_Saved value)?  saved,TResult? Function( CreatedKeyFileStateView_Uncertain value)?  uncertain,}){
final _that = this;
switch (_that) {
case CreatedKeyFileStateView_Saved() when saved != null:
return saved(_that);case CreatedKeyFileStateView_Uncertain() when uncertain != null:
return uncertain(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( String? displayName)?  saved,TResult Function( String? displayName)?  uncertain,required TResult orElse(),}) {final _that = this;
switch (_that) {
case CreatedKeyFileStateView_Saved() when saved != null:
return saved(_that.displayName);case CreatedKeyFileStateView_Uncertain() when uncertain != null:
return uncertain(_that.displayName);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( String? displayName)  saved,required TResult Function( String? displayName)  uncertain,}) {final _that = this;
switch (_that) {
case CreatedKeyFileStateView_Saved():
return saved(_that.displayName);case CreatedKeyFileStateView_Uncertain():
return uncertain(_that.displayName);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( String? displayName)?  saved,TResult? Function( String? displayName)?  uncertain,}) {final _that = this;
switch (_that) {
case CreatedKeyFileStateView_Saved() when saved != null:
return saved(_that.displayName);case CreatedKeyFileStateView_Uncertain() when uncertain != null:
return uncertain(_that.displayName);case _:
  return null;

}
}

}

/// @nodoc


class CreatedKeyFileStateView_Saved extends CreatedKeyFileStateView {
  const CreatedKeyFileStateView_Saved({this.displayName}): super._();
  

@override final  String? displayName;

/// Create a copy of CreatedKeyFileStateView
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreatedKeyFileStateView_SavedCopyWith<CreatedKeyFileStateView_Saved> get copyWith => _$CreatedKeyFileStateView_SavedCopyWithImpl<CreatedKeyFileStateView_Saved>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreatedKeyFileStateView_Saved&&(identical(other.displayName, displayName) || other.displayName == displayName));
}


@override
int get hashCode => Object.hash(runtimeType,displayName);

@override
String toString() {
  return 'CreatedKeyFileStateView.saved(displayName: $displayName)';
}


}

/// @nodoc
abstract mixin class $CreatedKeyFileStateView_SavedCopyWith<$Res> implements $CreatedKeyFileStateViewCopyWith<$Res> {
  factory $CreatedKeyFileStateView_SavedCopyWith(CreatedKeyFileStateView_Saved value, $Res Function(CreatedKeyFileStateView_Saved) _then) = _$CreatedKeyFileStateView_SavedCopyWithImpl;
@override @useResult
$Res call({
 String? displayName
});




}
/// @nodoc
class _$CreatedKeyFileStateView_SavedCopyWithImpl<$Res>
    implements $CreatedKeyFileStateView_SavedCopyWith<$Res> {
  _$CreatedKeyFileStateView_SavedCopyWithImpl(this._self, this._then);

  final CreatedKeyFileStateView_Saved _self;
  final $Res Function(CreatedKeyFileStateView_Saved) _then;

/// Create a copy of CreatedKeyFileStateView
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? displayName = freezed,}) {
  return _then(CreatedKeyFileStateView_Saved(
displayName: freezed == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc


class CreatedKeyFileStateView_Uncertain extends CreatedKeyFileStateView {
  const CreatedKeyFileStateView_Uncertain({this.displayName}): super._();
  

@override final  String? displayName;

/// Create a copy of CreatedKeyFileStateView
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CreatedKeyFileStateView_UncertainCopyWith<CreatedKeyFileStateView_Uncertain> get copyWith => _$CreatedKeyFileStateView_UncertainCopyWithImpl<CreatedKeyFileStateView_Uncertain>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CreatedKeyFileStateView_Uncertain&&(identical(other.displayName, displayName) || other.displayName == displayName));
}


@override
int get hashCode => Object.hash(runtimeType,displayName);

@override
String toString() {
  return 'CreatedKeyFileStateView.uncertain(displayName: $displayName)';
}


}

/// @nodoc
abstract mixin class $CreatedKeyFileStateView_UncertainCopyWith<$Res> implements $CreatedKeyFileStateViewCopyWith<$Res> {
  factory $CreatedKeyFileStateView_UncertainCopyWith(CreatedKeyFileStateView_Uncertain value, $Res Function(CreatedKeyFileStateView_Uncertain) _then) = _$CreatedKeyFileStateView_UncertainCopyWithImpl;
@override @useResult
$Res call({
 String? displayName
});




}
/// @nodoc
class _$CreatedKeyFileStateView_UncertainCopyWithImpl<$Res>
    implements $CreatedKeyFileStateView_UncertainCopyWith<$Res> {
  _$CreatedKeyFileStateView_UncertainCopyWithImpl(this._self, this._then);

  final CreatedKeyFileStateView_Uncertain _self;
  final $Res Function(CreatedKeyFileStateView_Uncertain) _then;

/// Create a copy of CreatedKeyFileStateView
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? displayName = freezed,}) {
  return _then(CreatedKeyFileStateView_Uncertain(
displayName: freezed == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
