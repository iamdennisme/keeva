// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'remote.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$DeleteConnectionOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DeleteConnectionOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'DeleteConnectionOutcomeView()';
}


}

/// @nodoc
class $DeleteConnectionOutcomeViewCopyWith<$Res>  {
$DeleteConnectionOutcomeViewCopyWith(DeleteConnectionOutcomeView _, $Res Function(DeleteConnectionOutcomeView) __);
}


/// Adds pattern-matching-related methods to [DeleteConnectionOutcomeView].
extension DeleteConnectionOutcomeViewPatterns on DeleteConnectionOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( DeleteConnectionOutcomeView_Deleted value)?  deleted,TResult Function( DeleteConnectionOutcomeView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case DeleteConnectionOutcomeView_Deleted() when deleted != null:
return deleted(_that);case DeleteConnectionOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( DeleteConnectionOutcomeView_Deleted value)  deleted,required TResult Function( DeleteConnectionOutcomeView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case DeleteConnectionOutcomeView_Deleted():
return deleted(_that);case DeleteConnectionOutcomeView_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( DeleteConnectionOutcomeView_Deleted value)?  deleted,TResult? Function( DeleteConnectionOutcomeView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case DeleteConnectionOutcomeView_Deleted() when deleted != null:
return deleted(_that);case DeleteConnectionOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  deleted,TResult Function( RemoteErrorView error)?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case DeleteConnectionOutcomeView_Deleted() when deleted != null:
return deleted();case DeleteConnectionOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  deleted,required TResult Function( RemoteErrorView error)  failed,}) {final _that = this;
switch (_that) {
case DeleteConnectionOutcomeView_Deleted():
return deleted();case DeleteConnectionOutcomeView_Failed():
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  deleted,TResult? Function( RemoteErrorView error)?  failed,}) {final _that = this;
switch (_that) {
case DeleteConnectionOutcomeView_Deleted() when deleted != null:
return deleted();case DeleteConnectionOutcomeView_Failed() when failed != null:
return failed(_that.error);case _:
  return null;

}
}

}

/// @nodoc


class DeleteConnectionOutcomeView_Deleted extends DeleteConnectionOutcomeView {
  const DeleteConnectionOutcomeView_Deleted(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DeleteConnectionOutcomeView_Deleted);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'DeleteConnectionOutcomeView.deleted()';
}


}




/// @nodoc


class DeleteConnectionOutcomeView_Failed extends DeleteConnectionOutcomeView {
  const DeleteConnectionOutcomeView_Failed({required this.error}): super._();
  

 final  RemoteErrorView error;

/// Create a copy of DeleteConnectionOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DeleteConnectionOutcomeView_FailedCopyWith<DeleteConnectionOutcomeView_Failed> get copyWith => _$DeleteConnectionOutcomeView_FailedCopyWithImpl<DeleteConnectionOutcomeView_Failed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DeleteConnectionOutcomeView_Failed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'DeleteConnectionOutcomeView.failed(error: $error)';
}


}

/// @nodoc
abstract mixin class $DeleteConnectionOutcomeView_FailedCopyWith<$Res> implements $DeleteConnectionOutcomeViewCopyWith<$Res> {
  factory $DeleteConnectionOutcomeView_FailedCopyWith(DeleteConnectionOutcomeView_Failed value, $Res Function(DeleteConnectionOutcomeView_Failed) _then) = _$DeleteConnectionOutcomeView_FailedCopyWithImpl;
@useResult
$Res call({
 RemoteErrorView error
});




}
/// @nodoc
class _$DeleteConnectionOutcomeView_FailedCopyWithImpl<$Res>
    implements $DeleteConnectionOutcomeView_FailedCopyWith<$Res> {
  _$DeleteConnectionOutcomeView_FailedCopyWithImpl(this._self, this._then);

  final DeleteConnectionOutcomeView_Failed _self;
  final $Res Function(DeleteConnectionOutcomeView_Failed) _then;

/// Create a copy of DeleteConnectionOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(DeleteConnectionOutcomeView_Failed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as RemoteErrorView,
  ));
}


}

/// @nodoc
mixin _$RemoteSubmitErrorView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSubmitErrorView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RemoteSubmitErrorView()';
}


}

/// @nodoc
class $RemoteSubmitErrorViewCopyWith<$Res>  {
$RemoteSubmitErrorViewCopyWith(RemoteSubmitErrorView _, $Res Function(RemoteSubmitErrorView) __);
}


/// Adds pattern-matching-related methods to [RemoteSubmitErrorView].
extension RemoteSubmitErrorViewPatterns on RemoteSubmitErrorView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( RemoteSubmitErrorView_Remote value)?  remote,TResult Function( RemoteSubmitErrorView_AccessIssue value)?  accessIssue,TResult Function( RemoteSubmitErrorView_OAuthDisabled value)?  oAuthDisabled,required TResult orElse(),}){
final _that = this;
switch (_that) {
case RemoteSubmitErrorView_Remote() when remote != null:
return remote(_that);case RemoteSubmitErrorView_AccessIssue() when accessIssue != null:
return accessIssue(_that);case RemoteSubmitErrorView_OAuthDisabled() when oAuthDisabled != null:
return oAuthDisabled(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( RemoteSubmitErrorView_Remote value)  remote,required TResult Function( RemoteSubmitErrorView_AccessIssue value)  accessIssue,required TResult Function( RemoteSubmitErrorView_OAuthDisabled value)  oAuthDisabled,}){
final _that = this;
switch (_that) {
case RemoteSubmitErrorView_Remote():
return remote(_that);case RemoteSubmitErrorView_AccessIssue():
return accessIssue(_that);case RemoteSubmitErrorView_OAuthDisabled():
return oAuthDisabled(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( RemoteSubmitErrorView_Remote value)?  remote,TResult? Function( RemoteSubmitErrorView_AccessIssue value)?  accessIssue,TResult? Function( RemoteSubmitErrorView_OAuthDisabled value)?  oAuthDisabled,}){
final _that = this;
switch (_that) {
case RemoteSubmitErrorView_Remote() when remote != null:
return remote(_that);case RemoteSubmitErrorView_AccessIssue() when accessIssue != null:
return accessIssue(_that);case RemoteSubmitErrorView_OAuthDisabled() when oAuthDisabled != null:
return oAuthDisabled(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( RemoteErrorView error)?  remote,TResult Function( AccessIssue issue,  UnavailableReasonView? unavailableReason)?  accessIssue,TResult Function( OAuthProviderKindView provider)?  oAuthDisabled,required TResult orElse(),}) {final _that = this;
switch (_that) {
case RemoteSubmitErrorView_Remote() when remote != null:
return remote(_that.error);case RemoteSubmitErrorView_AccessIssue() when accessIssue != null:
return accessIssue(_that.issue,_that.unavailableReason);case RemoteSubmitErrorView_OAuthDisabled() when oAuthDisabled != null:
return oAuthDisabled(_that.provider);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( RemoteErrorView error)  remote,required TResult Function( AccessIssue issue,  UnavailableReasonView? unavailableReason)  accessIssue,required TResult Function( OAuthProviderKindView provider)  oAuthDisabled,}) {final _that = this;
switch (_that) {
case RemoteSubmitErrorView_Remote():
return remote(_that.error);case RemoteSubmitErrorView_AccessIssue():
return accessIssue(_that.issue,_that.unavailableReason);case RemoteSubmitErrorView_OAuthDisabled():
return oAuthDisabled(_that.provider);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( RemoteErrorView error)?  remote,TResult? Function( AccessIssue issue,  UnavailableReasonView? unavailableReason)?  accessIssue,TResult? Function( OAuthProviderKindView provider)?  oAuthDisabled,}) {final _that = this;
switch (_that) {
case RemoteSubmitErrorView_Remote() when remote != null:
return remote(_that.error);case RemoteSubmitErrorView_AccessIssue() when accessIssue != null:
return accessIssue(_that.issue,_that.unavailableReason);case RemoteSubmitErrorView_OAuthDisabled() when oAuthDisabled != null:
return oAuthDisabled(_that.provider);case _:
  return null;

}
}

}

/// @nodoc


class RemoteSubmitErrorView_Remote extends RemoteSubmitErrorView {
  const RemoteSubmitErrorView_Remote({required this.error}): super._();
  

 final  RemoteErrorView error;

/// Create a copy of RemoteSubmitErrorView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteSubmitErrorView_RemoteCopyWith<RemoteSubmitErrorView_Remote> get copyWith => _$RemoteSubmitErrorView_RemoteCopyWithImpl<RemoteSubmitErrorView_Remote>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSubmitErrorView_Remote&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'RemoteSubmitErrorView.remote(error: $error)';
}


}

/// @nodoc
abstract mixin class $RemoteSubmitErrorView_RemoteCopyWith<$Res> implements $RemoteSubmitErrorViewCopyWith<$Res> {
  factory $RemoteSubmitErrorView_RemoteCopyWith(RemoteSubmitErrorView_Remote value, $Res Function(RemoteSubmitErrorView_Remote) _then) = _$RemoteSubmitErrorView_RemoteCopyWithImpl;
@useResult
$Res call({
 RemoteErrorView error
});




}
/// @nodoc
class _$RemoteSubmitErrorView_RemoteCopyWithImpl<$Res>
    implements $RemoteSubmitErrorView_RemoteCopyWith<$Res> {
  _$RemoteSubmitErrorView_RemoteCopyWithImpl(this._self, this._then);

  final RemoteSubmitErrorView_Remote _self;
  final $Res Function(RemoteSubmitErrorView_Remote) _then;

/// Create a copy of RemoteSubmitErrorView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(RemoteSubmitErrorView_Remote(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as RemoteErrorView,
  ));
}


}

/// @nodoc


class RemoteSubmitErrorView_AccessIssue extends RemoteSubmitErrorView {
  const RemoteSubmitErrorView_AccessIssue({required this.issue, this.unavailableReason}): super._();
  

 final  AccessIssue issue;
 final  UnavailableReasonView? unavailableReason;

/// Create a copy of RemoteSubmitErrorView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteSubmitErrorView_AccessIssueCopyWith<RemoteSubmitErrorView_AccessIssue> get copyWith => _$RemoteSubmitErrorView_AccessIssueCopyWithImpl<RemoteSubmitErrorView_AccessIssue>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSubmitErrorView_AccessIssue&&(identical(other.issue, issue) || other.issue == issue)&&(identical(other.unavailableReason, unavailableReason) || other.unavailableReason == unavailableReason));
}


@override
int get hashCode => Object.hash(runtimeType,issue,unavailableReason);

@override
String toString() {
  return 'RemoteSubmitErrorView.accessIssue(issue: $issue, unavailableReason: $unavailableReason)';
}


}

/// @nodoc
abstract mixin class $RemoteSubmitErrorView_AccessIssueCopyWith<$Res> implements $RemoteSubmitErrorViewCopyWith<$Res> {
  factory $RemoteSubmitErrorView_AccessIssueCopyWith(RemoteSubmitErrorView_AccessIssue value, $Res Function(RemoteSubmitErrorView_AccessIssue) _then) = _$RemoteSubmitErrorView_AccessIssueCopyWithImpl;
@useResult
$Res call({
 AccessIssue issue, UnavailableReasonView? unavailableReason
});




}
/// @nodoc
class _$RemoteSubmitErrorView_AccessIssueCopyWithImpl<$Res>
    implements $RemoteSubmitErrorView_AccessIssueCopyWith<$Res> {
  _$RemoteSubmitErrorView_AccessIssueCopyWithImpl(this._self, this._then);

  final RemoteSubmitErrorView_AccessIssue _self;
  final $Res Function(RemoteSubmitErrorView_AccessIssue) _then;

/// Create a copy of RemoteSubmitErrorView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? issue = null,Object? unavailableReason = freezed,}) {
  return _then(RemoteSubmitErrorView_AccessIssue(
issue: null == issue ? _self.issue : issue // ignore: cast_nullable_to_non_nullable
as AccessIssue,unavailableReason: freezed == unavailableReason ? _self.unavailableReason : unavailableReason // ignore: cast_nullable_to_non_nullable
as UnavailableReasonView?,
  ));
}


}

/// @nodoc


class RemoteSubmitErrorView_OAuthDisabled extends RemoteSubmitErrorView {
  const RemoteSubmitErrorView_OAuthDisabled({required this.provider}): super._();
  

 final  OAuthProviderKindView provider;

/// Create a copy of RemoteSubmitErrorView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteSubmitErrorView_OAuthDisabledCopyWith<RemoteSubmitErrorView_OAuthDisabled> get copyWith => _$RemoteSubmitErrorView_OAuthDisabledCopyWithImpl<RemoteSubmitErrorView_OAuthDisabled>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSubmitErrorView_OAuthDisabled&&(identical(other.provider, provider) || other.provider == provider));
}


@override
int get hashCode => Object.hash(runtimeType,provider);

@override
String toString() {
  return 'RemoteSubmitErrorView.oAuthDisabled(provider: $provider)';
}


}

/// @nodoc
abstract mixin class $RemoteSubmitErrorView_OAuthDisabledCopyWith<$Res> implements $RemoteSubmitErrorViewCopyWith<$Res> {
  factory $RemoteSubmitErrorView_OAuthDisabledCopyWith(RemoteSubmitErrorView_OAuthDisabled value, $Res Function(RemoteSubmitErrorView_OAuthDisabled) _then) = _$RemoteSubmitErrorView_OAuthDisabledCopyWithImpl;
@useResult
$Res call({
 OAuthProviderKindView provider
});




}
/// @nodoc
class _$RemoteSubmitErrorView_OAuthDisabledCopyWithImpl<$Res>
    implements $RemoteSubmitErrorView_OAuthDisabledCopyWith<$Res> {
  _$RemoteSubmitErrorView_OAuthDisabledCopyWithImpl(this._self, this._then);

  final RemoteSubmitErrorView_OAuthDisabled _self;
  final $Res Function(RemoteSubmitErrorView_OAuthDisabled) _then;

/// Create a copy of RemoteSubmitErrorView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? provider = null,}) {
  return _then(RemoteSubmitErrorView_OAuthDisabled(
provider: null == provider ? _self.provider : provider // ignore: cast_nullable_to_non_nullable
as OAuthProviderKindView,
  ));
}


}

/// @nodoc
mixin _$RemoteSubmitNavigationView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSubmitNavigationView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RemoteSubmitNavigationView()';
}


}

/// @nodoc
class $RemoteSubmitNavigationViewCopyWith<$Res>  {
$RemoteSubmitNavigationViewCopyWith(RemoteSubmitNavigationView _, $Res Function(RemoteSubmitNavigationView) __);
}


/// Adds pattern-matching-related methods to [RemoteSubmitNavigationView].
extension RemoteSubmitNavigationViewPatterns on RemoteSubmitNavigationView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( RemoteSubmitNavigationView_Unchanged value)?  unchanged,TResult Function( RemoteSubmitNavigationView_Connections value)?  connections,TResult Function( RemoteSubmitNavigationView_Browser value)?  browser,TResult Function( RemoteSubmitNavigationView_Close value)?  close,required TResult orElse(),}){
final _that = this;
switch (_that) {
case RemoteSubmitNavigationView_Unchanged() when unchanged != null:
return unchanged(_that);case RemoteSubmitNavigationView_Connections() when connections != null:
return connections(_that);case RemoteSubmitNavigationView_Browser() when browser != null:
return browser(_that);case RemoteSubmitNavigationView_Close() when close != null:
return close(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( RemoteSubmitNavigationView_Unchanged value)  unchanged,required TResult Function( RemoteSubmitNavigationView_Connections value)  connections,required TResult Function( RemoteSubmitNavigationView_Browser value)  browser,required TResult Function( RemoteSubmitNavigationView_Close value)  close,}){
final _that = this;
switch (_that) {
case RemoteSubmitNavigationView_Unchanged():
return unchanged(_that);case RemoteSubmitNavigationView_Connections():
return connections(_that);case RemoteSubmitNavigationView_Browser():
return browser(_that);case RemoteSubmitNavigationView_Close():
return close(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( RemoteSubmitNavigationView_Unchanged value)?  unchanged,TResult? Function( RemoteSubmitNavigationView_Connections value)?  connections,TResult? Function( RemoteSubmitNavigationView_Browser value)?  browser,TResult? Function( RemoteSubmitNavigationView_Close value)?  close,}){
final _that = this;
switch (_that) {
case RemoteSubmitNavigationView_Unchanged() when unchanged != null:
return unchanged(_that);case RemoteSubmitNavigationView_Connections() when connections != null:
return connections(_that);case RemoteSubmitNavigationView_Browser() when browser != null:
return browser(_that);case RemoteSubmitNavigationView_Close() when close != null:
return close(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  unchanged,TResult Function()?  connections,TResult Function( String connectionId,  String browseFolder)?  browser,TResult Function()?  close,required TResult orElse(),}) {final _that = this;
switch (_that) {
case RemoteSubmitNavigationView_Unchanged() when unchanged != null:
return unchanged();case RemoteSubmitNavigationView_Connections() when connections != null:
return connections();case RemoteSubmitNavigationView_Browser() when browser != null:
return browser(_that.connectionId,_that.browseFolder);case RemoteSubmitNavigationView_Close() when close != null:
return close();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  unchanged,required TResult Function()  connections,required TResult Function( String connectionId,  String browseFolder)  browser,required TResult Function()  close,}) {final _that = this;
switch (_that) {
case RemoteSubmitNavigationView_Unchanged():
return unchanged();case RemoteSubmitNavigationView_Connections():
return connections();case RemoteSubmitNavigationView_Browser():
return browser(_that.connectionId,_that.browseFolder);case RemoteSubmitNavigationView_Close():
return close();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  unchanged,TResult? Function()?  connections,TResult? Function( String connectionId,  String browseFolder)?  browser,TResult? Function()?  close,}) {final _that = this;
switch (_that) {
case RemoteSubmitNavigationView_Unchanged() when unchanged != null:
return unchanged();case RemoteSubmitNavigationView_Connections() when connections != null:
return connections();case RemoteSubmitNavigationView_Browser() when browser != null:
return browser(_that.connectionId,_that.browseFolder);case RemoteSubmitNavigationView_Close() when close != null:
return close();case _:
  return null;

}
}

}

/// @nodoc


class RemoteSubmitNavigationView_Unchanged extends RemoteSubmitNavigationView {
  const RemoteSubmitNavigationView_Unchanged(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSubmitNavigationView_Unchanged);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RemoteSubmitNavigationView.unchanged()';
}


}




/// @nodoc


class RemoteSubmitNavigationView_Connections extends RemoteSubmitNavigationView {
  const RemoteSubmitNavigationView_Connections(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSubmitNavigationView_Connections);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RemoteSubmitNavigationView.connections()';
}


}




/// @nodoc


class RemoteSubmitNavigationView_Browser extends RemoteSubmitNavigationView {
  const RemoteSubmitNavigationView_Browser({required this.connectionId, required this.browseFolder}): super._();
  

 final  String connectionId;
 final  String browseFolder;

/// Create a copy of RemoteSubmitNavigationView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$RemoteSubmitNavigationView_BrowserCopyWith<RemoteSubmitNavigationView_Browser> get copyWith => _$RemoteSubmitNavigationView_BrowserCopyWithImpl<RemoteSubmitNavigationView_Browser>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSubmitNavigationView_Browser&&(identical(other.connectionId, connectionId) || other.connectionId == connectionId)&&(identical(other.browseFolder, browseFolder) || other.browseFolder == browseFolder));
}


@override
int get hashCode => Object.hash(runtimeType,connectionId,browseFolder);

@override
String toString() {
  return 'RemoteSubmitNavigationView.browser(connectionId: $connectionId, browseFolder: $browseFolder)';
}


}

/// @nodoc
abstract mixin class $RemoteSubmitNavigationView_BrowserCopyWith<$Res> implements $RemoteSubmitNavigationViewCopyWith<$Res> {
  factory $RemoteSubmitNavigationView_BrowserCopyWith(RemoteSubmitNavigationView_Browser value, $Res Function(RemoteSubmitNavigationView_Browser) _then) = _$RemoteSubmitNavigationView_BrowserCopyWithImpl;
@useResult
$Res call({
 String connectionId, String browseFolder
});




}
/// @nodoc
class _$RemoteSubmitNavigationView_BrowserCopyWithImpl<$Res>
    implements $RemoteSubmitNavigationView_BrowserCopyWith<$Res> {
  _$RemoteSubmitNavigationView_BrowserCopyWithImpl(this._self, this._then);

  final RemoteSubmitNavigationView_Browser _self;
  final $Res Function(RemoteSubmitNavigationView_Browser) _then;

/// Create a copy of RemoteSubmitNavigationView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? connectionId = null,Object? browseFolder = null,}) {
  return _then(RemoteSubmitNavigationView_Browser(
connectionId: null == connectionId ? _self.connectionId : connectionId // ignore: cast_nullable_to_non_nullable
as String,browseFolder: null == browseFolder ? _self.browseFolder : browseFolder // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class RemoteSubmitNavigationView_Close extends RemoteSubmitNavigationView {
  const RemoteSubmitNavigationView_Close(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is RemoteSubmitNavigationView_Close);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'RemoteSubmitNavigationView.close()';
}


}




// dart format on
