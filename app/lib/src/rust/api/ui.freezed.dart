// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'ui.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ClipboardCopyOutcomeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardCopyOutcomeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ClipboardCopyOutcomeView()';
}


}

/// @nodoc
class $ClipboardCopyOutcomeViewCopyWith<$Res>  {
$ClipboardCopyOutcomeViewCopyWith(ClipboardCopyOutcomeView _, $Res Function(ClipboardCopyOutcomeView) __);
}


/// Adds pattern-matching-related methods to [ClipboardCopyOutcomeView].
extension ClipboardCopyOutcomeViewPatterns on ClipboardCopyOutcomeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( ClipboardCopyOutcomeView_Copied value)?  copied,TResult Function( ClipboardCopyOutcomeView_Failed value)?  failed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case ClipboardCopyOutcomeView_Copied() when copied != null:
return copied(_that);case ClipboardCopyOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( ClipboardCopyOutcomeView_Copied value)  copied,required TResult Function( ClipboardCopyOutcomeView_Failed value)  failed,}){
final _that = this;
switch (_that) {
case ClipboardCopyOutcomeView_Copied():
return copied(_that);case ClipboardCopyOutcomeView_Failed():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( ClipboardCopyOutcomeView_Copied value)?  copied,TResult? Function( ClipboardCopyOutcomeView_Failed value)?  failed,}){
final _that = this;
switch (_that) {
case ClipboardCopyOutcomeView_Copied() when copied != null:
return copied(_that);case ClipboardCopyOutcomeView_Failed() when failed != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( BigInt clearAfterMs)?  copied,TResult Function()?  failed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case ClipboardCopyOutcomeView_Copied() when copied != null:
return copied(_that.clearAfterMs);case ClipboardCopyOutcomeView_Failed() when failed != null:
return failed();case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( BigInt clearAfterMs)  copied,required TResult Function()  failed,}) {final _that = this;
switch (_that) {
case ClipboardCopyOutcomeView_Copied():
return copied(_that.clearAfterMs);case ClipboardCopyOutcomeView_Failed():
return failed();}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( BigInt clearAfterMs)?  copied,TResult? Function()?  failed,}) {final _that = this;
switch (_that) {
case ClipboardCopyOutcomeView_Copied() when copied != null:
return copied(_that.clearAfterMs);case ClipboardCopyOutcomeView_Failed() when failed != null:
return failed();case _:
  return null;

}
}

}

/// @nodoc


class ClipboardCopyOutcomeView_Copied extends ClipboardCopyOutcomeView {
  const ClipboardCopyOutcomeView_Copied({required this.clearAfterMs}): super._();
  

 final  BigInt clearAfterMs;

/// Create a copy of ClipboardCopyOutcomeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ClipboardCopyOutcomeView_CopiedCopyWith<ClipboardCopyOutcomeView_Copied> get copyWith => _$ClipboardCopyOutcomeView_CopiedCopyWithImpl<ClipboardCopyOutcomeView_Copied>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardCopyOutcomeView_Copied&&(identical(other.clearAfterMs, clearAfterMs) || other.clearAfterMs == clearAfterMs));
}


@override
int get hashCode => Object.hash(runtimeType,clearAfterMs);

@override
String toString() {
  return 'ClipboardCopyOutcomeView.copied(clearAfterMs: $clearAfterMs)';
}


}

/// @nodoc
abstract mixin class $ClipboardCopyOutcomeView_CopiedCopyWith<$Res> implements $ClipboardCopyOutcomeViewCopyWith<$Res> {
  factory $ClipboardCopyOutcomeView_CopiedCopyWith(ClipboardCopyOutcomeView_Copied value, $Res Function(ClipboardCopyOutcomeView_Copied) _then) = _$ClipboardCopyOutcomeView_CopiedCopyWithImpl;
@useResult
$Res call({
 BigInt clearAfterMs
});




}
/// @nodoc
class _$ClipboardCopyOutcomeView_CopiedCopyWithImpl<$Res>
    implements $ClipboardCopyOutcomeView_CopiedCopyWith<$Res> {
  _$ClipboardCopyOutcomeView_CopiedCopyWithImpl(this._self, this._then);

  final ClipboardCopyOutcomeView_Copied _self;
  final $Res Function(ClipboardCopyOutcomeView_Copied) _then;

/// Create a copy of ClipboardCopyOutcomeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? clearAfterMs = null,}) {
  return _then(ClipboardCopyOutcomeView_Copied(
clearAfterMs: null == clearAfterMs ? _self.clearAfterMs : clearAfterMs // ignore: cast_nullable_to_non_nullable
as BigInt,
  ));
}


}

/// @nodoc


class ClipboardCopyOutcomeView_Failed extends ClipboardCopyOutcomeView {
  const ClipboardCopyOutcomeView_Failed(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ClipboardCopyOutcomeView_Failed);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'ClipboardCopyOutcomeView.failed()';
}


}




/// @nodoc
mixin _$GlobalNoticeView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'GlobalNoticeView()';
}


}

/// @nodoc
class $GlobalNoticeViewCopyWith<$Res>  {
$GlobalNoticeViewCopyWith(GlobalNoticeView _, $Res Function(GlobalNoticeView) __);
}


/// Adds pattern-matching-related methods to [GlobalNoticeView].
extension GlobalNoticeViewPatterns on GlobalNoticeView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( GlobalNoticeView_Locked value)?  locked,TResult Function( GlobalNoticeView_ClipboardCopied value)?  clipboardCopied,TResult Function( GlobalNoticeView_ClipboardCopyFailed value)?  clipboardCopyFailed,TResult Function( GlobalNoticeView_ClipboardCleared value)?  clipboardCleared,TResult Function( GlobalNoticeView_WebsiteOpenFailed value)?  websiteOpenFailed,TResult Function( GlobalNoticeView_AttachmentExported value)?  attachmentExported,TResult Function( GlobalNoticeView_AttachmentExportFailed value)?  attachmentExportFailed,TResult Function( GlobalNoticeView_RecentSaveFailed value)?  recentSaveFailed,TResult Function( GlobalNoticeView_ConnectionFailed value)?  connectionFailed,TResult Function( GlobalNoticeView_RemoteBrowseFailed value)?  remoteBrowseFailed,TResult Function( GlobalNoticeView_CloseSaveSettled value)?  closeSaveSettled,TResult Function( GlobalNoticeView_VaultEntriesUpdated value)?  vaultEntriesUpdated,TResult Function( GlobalNoticeView_BackupCompleted value)?  backupCompleted,TResult Function( GlobalNoticeView_BackupFailed value)?  backupFailed,required TResult orElse(),}){
final _that = this;
switch (_that) {
case GlobalNoticeView_Locked() when locked != null:
return locked(_that);case GlobalNoticeView_ClipboardCopied() when clipboardCopied != null:
return clipboardCopied(_that);case GlobalNoticeView_ClipboardCopyFailed() when clipboardCopyFailed != null:
return clipboardCopyFailed(_that);case GlobalNoticeView_ClipboardCleared() when clipboardCleared != null:
return clipboardCleared(_that);case GlobalNoticeView_WebsiteOpenFailed() when websiteOpenFailed != null:
return websiteOpenFailed(_that);case GlobalNoticeView_AttachmentExported() when attachmentExported != null:
return attachmentExported(_that);case GlobalNoticeView_AttachmentExportFailed() when attachmentExportFailed != null:
return attachmentExportFailed(_that);case GlobalNoticeView_RecentSaveFailed() when recentSaveFailed != null:
return recentSaveFailed(_that);case GlobalNoticeView_ConnectionFailed() when connectionFailed != null:
return connectionFailed(_that);case GlobalNoticeView_RemoteBrowseFailed() when remoteBrowseFailed != null:
return remoteBrowseFailed(_that);case GlobalNoticeView_CloseSaveSettled() when closeSaveSettled != null:
return closeSaveSettled(_that);case GlobalNoticeView_VaultEntriesUpdated() when vaultEntriesUpdated != null:
return vaultEntriesUpdated(_that);case GlobalNoticeView_BackupCompleted() when backupCompleted != null:
return backupCompleted(_that);case GlobalNoticeView_BackupFailed() when backupFailed != null:
return backupFailed(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( GlobalNoticeView_Locked value)  locked,required TResult Function( GlobalNoticeView_ClipboardCopied value)  clipboardCopied,required TResult Function( GlobalNoticeView_ClipboardCopyFailed value)  clipboardCopyFailed,required TResult Function( GlobalNoticeView_ClipboardCleared value)  clipboardCleared,required TResult Function( GlobalNoticeView_WebsiteOpenFailed value)  websiteOpenFailed,required TResult Function( GlobalNoticeView_AttachmentExported value)  attachmentExported,required TResult Function( GlobalNoticeView_AttachmentExportFailed value)  attachmentExportFailed,required TResult Function( GlobalNoticeView_RecentSaveFailed value)  recentSaveFailed,required TResult Function( GlobalNoticeView_ConnectionFailed value)  connectionFailed,required TResult Function( GlobalNoticeView_RemoteBrowseFailed value)  remoteBrowseFailed,required TResult Function( GlobalNoticeView_CloseSaveSettled value)  closeSaveSettled,required TResult Function( GlobalNoticeView_VaultEntriesUpdated value)  vaultEntriesUpdated,required TResult Function( GlobalNoticeView_BackupCompleted value)  backupCompleted,required TResult Function( GlobalNoticeView_BackupFailed value)  backupFailed,}){
final _that = this;
switch (_that) {
case GlobalNoticeView_Locked():
return locked(_that);case GlobalNoticeView_ClipboardCopied():
return clipboardCopied(_that);case GlobalNoticeView_ClipboardCopyFailed():
return clipboardCopyFailed(_that);case GlobalNoticeView_ClipboardCleared():
return clipboardCleared(_that);case GlobalNoticeView_WebsiteOpenFailed():
return websiteOpenFailed(_that);case GlobalNoticeView_AttachmentExported():
return attachmentExported(_that);case GlobalNoticeView_AttachmentExportFailed():
return attachmentExportFailed(_that);case GlobalNoticeView_RecentSaveFailed():
return recentSaveFailed(_that);case GlobalNoticeView_ConnectionFailed():
return connectionFailed(_that);case GlobalNoticeView_RemoteBrowseFailed():
return remoteBrowseFailed(_that);case GlobalNoticeView_CloseSaveSettled():
return closeSaveSettled(_that);case GlobalNoticeView_VaultEntriesUpdated():
return vaultEntriesUpdated(_that);case GlobalNoticeView_BackupCompleted():
return backupCompleted(_that);case GlobalNoticeView_BackupFailed():
return backupFailed(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( GlobalNoticeView_Locked value)?  locked,TResult? Function( GlobalNoticeView_ClipboardCopied value)?  clipboardCopied,TResult? Function( GlobalNoticeView_ClipboardCopyFailed value)?  clipboardCopyFailed,TResult? Function( GlobalNoticeView_ClipboardCleared value)?  clipboardCleared,TResult? Function( GlobalNoticeView_WebsiteOpenFailed value)?  websiteOpenFailed,TResult? Function( GlobalNoticeView_AttachmentExported value)?  attachmentExported,TResult? Function( GlobalNoticeView_AttachmentExportFailed value)?  attachmentExportFailed,TResult? Function( GlobalNoticeView_RecentSaveFailed value)?  recentSaveFailed,TResult? Function( GlobalNoticeView_ConnectionFailed value)?  connectionFailed,TResult? Function( GlobalNoticeView_RemoteBrowseFailed value)?  remoteBrowseFailed,TResult? Function( GlobalNoticeView_CloseSaveSettled value)?  closeSaveSettled,TResult? Function( GlobalNoticeView_VaultEntriesUpdated value)?  vaultEntriesUpdated,TResult? Function( GlobalNoticeView_BackupCompleted value)?  backupCompleted,TResult? Function( GlobalNoticeView_BackupFailed value)?  backupFailed,}){
final _that = this;
switch (_that) {
case GlobalNoticeView_Locked() when locked != null:
return locked(_that);case GlobalNoticeView_ClipboardCopied() when clipboardCopied != null:
return clipboardCopied(_that);case GlobalNoticeView_ClipboardCopyFailed() when clipboardCopyFailed != null:
return clipboardCopyFailed(_that);case GlobalNoticeView_ClipboardCleared() when clipboardCleared != null:
return clipboardCleared(_that);case GlobalNoticeView_WebsiteOpenFailed() when websiteOpenFailed != null:
return websiteOpenFailed(_that);case GlobalNoticeView_AttachmentExported() when attachmentExported != null:
return attachmentExported(_that);case GlobalNoticeView_AttachmentExportFailed() when attachmentExportFailed != null:
return attachmentExportFailed(_that);case GlobalNoticeView_RecentSaveFailed() when recentSaveFailed != null:
return recentSaveFailed(_that);case GlobalNoticeView_ConnectionFailed() when connectionFailed != null:
return connectionFailed(_that);case GlobalNoticeView_RemoteBrowseFailed() when remoteBrowseFailed != null:
return remoteBrowseFailed(_that);case GlobalNoticeView_CloseSaveSettled() when closeSaveSettled != null:
return closeSaveSettled(_that);case GlobalNoticeView_VaultEntriesUpdated() when vaultEntriesUpdated != null:
return vaultEntriesUpdated(_that);case GlobalNoticeView_BackupCompleted() when backupCompleted != null:
return backupCompleted(_that);case GlobalNoticeView_BackupFailed() when backupFailed != null:
return backupFailed(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( LockReasonView reason)?  locked,TResult Function( ClipboardSourceView source,  ClipboardFieldView field,  BigInt clearAfterMs)?  clipboardCopied,TResult Function()?  clipboardCopyFailed,TResult Function()?  clipboardCleared,TResult Function()?  websiteOpenFailed,TResult Function()?  attachmentExported,TResult Function( FileErrorView error)?  attachmentExportFailed,TResult Function()?  recentSaveFailed,TResult Function( RemoteErrorView error)?  connectionFailed,TResult Function( RemoteErrorView error)?  remoteBrowseFailed,TResult Function( String requestId)?  closeSaveSettled,TResult Function()?  vaultEntriesUpdated,TResult Function( String vaultId)?  backupCompleted,TResult Function( String vaultId,  BackupFailureReasonView reason)?  backupFailed,required TResult orElse(),}) {final _that = this;
switch (_that) {
case GlobalNoticeView_Locked() when locked != null:
return locked(_that.reason);case GlobalNoticeView_ClipboardCopied() when clipboardCopied != null:
return clipboardCopied(_that.source,_that.field,_that.clearAfterMs);case GlobalNoticeView_ClipboardCopyFailed() when clipboardCopyFailed != null:
return clipboardCopyFailed();case GlobalNoticeView_ClipboardCleared() when clipboardCleared != null:
return clipboardCleared();case GlobalNoticeView_WebsiteOpenFailed() when websiteOpenFailed != null:
return websiteOpenFailed();case GlobalNoticeView_AttachmentExported() when attachmentExported != null:
return attachmentExported();case GlobalNoticeView_AttachmentExportFailed() when attachmentExportFailed != null:
return attachmentExportFailed(_that.error);case GlobalNoticeView_RecentSaveFailed() when recentSaveFailed != null:
return recentSaveFailed();case GlobalNoticeView_ConnectionFailed() when connectionFailed != null:
return connectionFailed(_that.error);case GlobalNoticeView_RemoteBrowseFailed() when remoteBrowseFailed != null:
return remoteBrowseFailed(_that.error);case GlobalNoticeView_CloseSaveSettled() when closeSaveSettled != null:
return closeSaveSettled(_that.requestId);case GlobalNoticeView_VaultEntriesUpdated() when vaultEntriesUpdated != null:
return vaultEntriesUpdated();case GlobalNoticeView_BackupCompleted() when backupCompleted != null:
return backupCompleted(_that.vaultId);case GlobalNoticeView_BackupFailed() when backupFailed != null:
return backupFailed(_that.vaultId,_that.reason);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( LockReasonView reason)  locked,required TResult Function( ClipboardSourceView source,  ClipboardFieldView field,  BigInt clearAfterMs)  clipboardCopied,required TResult Function()  clipboardCopyFailed,required TResult Function()  clipboardCleared,required TResult Function()  websiteOpenFailed,required TResult Function()  attachmentExported,required TResult Function( FileErrorView error)  attachmentExportFailed,required TResult Function()  recentSaveFailed,required TResult Function( RemoteErrorView error)  connectionFailed,required TResult Function( RemoteErrorView error)  remoteBrowseFailed,required TResult Function( String requestId)  closeSaveSettled,required TResult Function()  vaultEntriesUpdated,required TResult Function( String vaultId)  backupCompleted,required TResult Function( String vaultId,  BackupFailureReasonView reason)  backupFailed,}) {final _that = this;
switch (_that) {
case GlobalNoticeView_Locked():
return locked(_that.reason);case GlobalNoticeView_ClipboardCopied():
return clipboardCopied(_that.source,_that.field,_that.clearAfterMs);case GlobalNoticeView_ClipboardCopyFailed():
return clipboardCopyFailed();case GlobalNoticeView_ClipboardCleared():
return clipboardCleared();case GlobalNoticeView_WebsiteOpenFailed():
return websiteOpenFailed();case GlobalNoticeView_AttachmentExported():
return attachmentExported();case GlobalNoticeView_AttachmentExportFailed():
return attachmentExportFailed(_that.error);case GlobalNoticeView_RecentSaveFailed():
return recentSaveFailed();case GlobalNoticeView_ConnectionFailed():
return connectionFailed(_that.error);case GlobalNoticeView_RemoteBrowseFailed():
return remoteBrowseFailed(_that.error);case GlobalNoticeView_CloseSaveSettled():
return closeSaveSettled(_that.requestId);case GlobalNoticeView_VaultEntriesUpdated():
return vaultEntriesUpdated();case GlobalNoticeView_BackupCompleted():
return backupCompleted(_that.vaultId);case GlobalNoticeView_BackupFailed():
return backupFailed(_that.vaultId,_that.reason);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( LockReasonView reason)?  locked,TResult? Function( ClipboardSourceView source,  ClipboardFieldView field,  BigInt clearAfterMs)?  clipboardCopied,TResult? Function()?  clipboardCopyFailed,TResult? Function()?  clipboardCleared,TResult? Function()?  websiteOpenFailed,TResult? Function()?  attachmentExported,TResult? Function( FileErrorView error)?  attachmentExportFailed,TResult? Function()?  recentSaveFailed,TResult? Function( RemoteErrorView error)?  connectionFailed,TResult? Function( RemoteErrorView error)?  remoteBrowseFailed,TResult? Function( String requestId)?  closeSaveSettled,TResult? Function()?  vaultEntriesUpdated,TResult? Function( String vaultId)?  backupCompleted,TResult? Function( String vaultId,  BackupFailureReasonView reason)?  backupFailed,}) {final _that = this;
switch (_that) {
case GlobalNoticeView_Locked() when locked != null:
return locked(_that.reason);case GlobalNoticeView_ClipboardCopied() when clipboardCopied != null:
return clipboardCopied(_that.source,_that.field,_that.clearAfterMs);case GlobalNoticeView_ClipboardCopyFailed() when clipboardCopyFailed != null:
return clipboardCopyFailed();case GlobalNoticeView_ClipboardCleared() when clipboardCleared != null:
return clipboardCleared();case GlobalNoticeView_WebsiteOpenFailed() when websiteOpenFailed != null:
return websiteOpenFailed();case GlobalNoticeView_AttachmentExported() when attachmentExported != null:
return attachmentExported();case GlobalNoticeView_AttachmentExportFailed() when attachmentExportFailed != null:
return attachmentExportFailed(_that.error);case GlobalNoticeView_RecentSaveFailed() when recentSaveFailed != null:
return recentSaveFailed();case GlobalNoticeView_ConnectionFailed() when connectionFailed != null:
return connectionFailed(_that.error);case GlobalNoticeView_RemoteBrowseFailed() when remoteBrowseFailed != null:
return remoteBrowseFailed(_that.error);case GlobalNoticeView_CloseSaveSettled() when closeSaveSettled != null:
return closeSaveSettled(_that.requestId);case GlobalNoticeView_VaultEntriesUpdated() when vaultEntriesUpdated != null:
return vaultEntriesUpdated();case GlobalNoticeView_BackupCompleted() when backupCompleted != null:
return backupCompleted(_that.vaultId);case GlobalNoticeView_BackupFailed() when backupFailed != null:
return backupFailed(_that.vaultId,_that.reason);case _:
  return null;

}
}

}

/// @nodoc


class GlobalNoticeView_Locked extends GlobalNoticeView {
  const GlobalNoticeView_Locked({required this.reason}): super._();
  

 final  LockReasonView reason;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GlobalNoticeView_LockedCopyWith<GlobalNoticeView_Locked> get copyWith => _$GlobalNoticeView_LockedCopyWithImpl<GlobalNoticeView_Locked>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_Locked&&(identical(other.reason, reason) || other.reason == reason));
}


@override
int get hashCode => Object.hash(runtimeType,reason);

@override
String toString() {
  return 'GlobalNoticeView.locked(reason: $reason)';
}


}

/// @nodoc
abstract mixin class $GlobalNoticeView_LockedCopyWith<$Res> implements $GlobalNoticeViewCopyWith<$Res> {
  factory $GlobalNoticeView_LockedCopyWith(GlobalNoticeView_Locked value, $Res Function(GlobalNoticeView_Locked) _then) = _$GlobalNoticeView_LockedCopyWithImpl;
@useResult
$Res call({
 LockReasonView reason
});




}
/// @nodoc
class _$GlobalNoticeView_LockedCopyWithImpl<$Res>
    implements $GlobalNoticeView_LockedCopyWith<$Res> {
  _$GlobalNoticeView_LockedCopyWithImpl(this._self, this._then);

  final GlobalNoticeView_Locked _self;
  final $Res Function(GlobalNoticeView_Locked) _then;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? reason = null,}) {
  return _then(GlobalNoticeView_Locked(
reason: null == reason ? _self.reason : reason // ignore: cast_nullable_to_non_nullable
as LockReasonView,
  ));
}


}

/// @nodoc


class GlobalNoticeView_ClipboardCopied extends GlobalNoticeView {
  const GlobalNoticeView_ClipboardCopied({required this.source, required this.field, required this.clearAfterMs}): super._();
  

 final  ClipboardSourceView source;
 final  ClipboardFieldView field;
 final  BigInt clearAfterMs;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GlobalNoticeView_ClipboardCopiedCopyWith<GlobalNoticeView_ClipboardCopied> get copyWith => _$GlobalNoticeView_ClipboardCopiedCopyWithImpl<GlobalNoticeView_ClipboardCopied>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_ClipboardCopied&&(identical(other.source, source) || other.source == source)&&(identical(other.field, field) || other.field == field)&&(identical(other.clearAfterMs, clearAfterMs) || other.clearAfterMs == clearAfterMs));
}


@override
int get hashCode => Object.hash(runtimeType,source,field,clearAfterMs);

@override
String toString() {
  return 'GlobalNoticeView.clipboardCopied(source: $source, field: $field, clearAfterMs: $clearAfterMs)';
}


}

/// @nodoc
abstract mixin class $GlobalNoticeView_ClipboardCopiedCopyWith<$Res> implements $GlobalNoticeViewCopyWith<$Res> {
  factory $GlobalNoticeView_ClipboardCopiedCopyWith(GlobalNoticeView_ClipboardCopied value, $Res Function(GlobalNoticeView_ClipboardCopied) _then) = _$GlobalNoticeView_ClipboardCopiedCopyWithImpl;
@useResult
$Res call({
 ClipboardSourceView source, ClipboardFieldView field, BigInt clearAfterMs
});


$ClipboardFieldViewCopyWith<$Res> get field;

}
/// @nodoc
class _$GlobalNoticeView_ClipboardCopiedCopyWithImpl<$Res>
    implements $GlobalNoticeView_ClipboardCopiedCopyWith<$Res> {
  _$GlobalNoticeView_ClipboardCopiedCopyWithImpl(this._self, this._then);

  final GlobalNoticeView_ClipboardCopied _self;
  final $Res Function(GlobalNoticeView_ClipboardCopied) _then;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? source = null,Object? field = null,Object? clearAfterMs = null,}) {
  return _then(GlobalNoticeView_ClipboardCopied(
source: null == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as ClipboardSourceView,field: null == field ? _self.field : field // ignore: cast_nullable_to_non_nullable
as ClipboardFieldView,clearAfterMs: null == clearAfterMs ? _self.clearAfterMs : clearAfterMs // ignore: cast_nullable_to_non_nullable
as BigInt,
  ));
}

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ClipboardFieldViewCopyWith<$Res> get field {
  
  return $ClipboardFieldViewCopyWith<$Res>(_self.field, (value) {
    return _then(_self.copyWith(field: value));
  });
}
}

/// @nodoc


class GlobalNoticeView_ClipboardCopyFailed extends GlobalNoticeView {
  const GlobalNoticeView_ClipboardCopyFailed(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_ClipboardCopyFailed);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'GlobalNoticeView.clipboardCopyFailed()';
}


}




/// @nodoc


class GlobalNoticeView_ClipboardCleared extends GlobalNoticeView {
  const GlobalNoticeView_ClipboardCleared(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_ClipboardCleared);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'GlobalNoticeView.clipboardCleared()';
}


}




/// @nodoc


class GlobalNoticeView_WebsiteOpenFailed extends GlobalNoticeView {
  const GlobalNoticeView_WebsiteOpenFailed(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_WebsiteOpenFailed);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'GlobalNoticeView.websiteOpenFailed()';
}


}




/// @nodoc


class GlobalNoticeView_AttachmentExported extends GlobalNoticeView {
  const GlobalNoticeView_AttachmentExported(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_AttachmentExported);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'GlobalNoticeView.attachmentExported()';
}


}




/// @nodoc


class GlobalNoticeView_AttachmentExportFailed extends GlobalNoticeView {
  const GlobalNoticeView_AttachmentExportFailed({required this.error}): super._();
  

 final  FileErrorView error;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GlobalNoticeView_AttachmentExportFailedCopyWith<GlobalNoticeView_AttachmentExportFailed> get copyWith => _$GlobalNoticeView_AttachmentExportFailedCopyWithImpl<GlobalNoticeView_AttachmentExportFailed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_AttachmentExportFailed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'GlobalNoticeView.attachmentExportFailed(error: $error)';
}


}

/// @nodoc
abstract mixin class $GlobalNoticeView_AttachmentExportFailedCopyWith<$Res> implements $GlobalNoticeViewCopyWith<$Res> {
  factory $GlobalNoticeView_AttachmentExportFailedCopyWith(GlobalNoticeView_AttachmentExportFailed value, $Res Function(GlobalNoticeView_AttachmentExportFailed) _then) = _$GlobalNoticeView_AttachmentExportFailedCopyWithImpl;
@useResult
$Res call({
 FileErrorView error
});




}
/// @nodoc
class _$GlobalNoticeView_AttachmentExportFailedCopyWithImpl<$Res>
    implements $GlobalNoticeView_AttachmentExportFailedCopyWith<$Res> {
  _$GlobalNoticeView_AttachmentExportFailedCopyWithImpl(this._self, this._then);

  final GlobalNoticeView_AttachmentExportFailed _self;
  final $Res Function(GlobalNoticeView_AttachmentExportFailed) _then;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(GlobalNoticeView_AttachmentExportFailed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as FileErrorView,
  ));
}


}

/// @nodoc


class GlobalNoticeView_RecentSaveFailed extends GlobalNoticeView {
  const GlobalNoticeView_RecentSaveFailed(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_RecentSaveFailed);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'GlobalNoticeView.recentSaveFailed()';
}


}




/// @nodoc


class GlobalNoticeView_ConnectionFailed extends GlobalNoticeView {
  const GlobalNoticeView_ConnectionFailed({required this.error}): super._();
  

 final  RemoteErrorView error;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GlobalNoticeView_ConnectionFailedCopyWith<GlobalNoticeView_ConnectionFailed> get copyWith => _$GlobalNoticeView_ConnectionFailedCopyWithImpl<GlobalNoticeView_ConnectionFailed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_ConnectionFailed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'GlobalNoticeView.connectionFailed(error: $error)';
}


}

/// @nodoc
abstract mixin class $GlobalNoticeView_ConnectionFailedCopyWith<$Res> implements $GlobalNoticeViewCopyWith<$Res> {
  factory $GlobalNoticeView_ConnectionFailedCopyWith(GlobalNoticeView_ConnectionFailed value, $Res Function(GlobalNoticeView_ConnectionFailed) _then) = _$GlobalNoticeView_ConnectionFailedCopyWithImpl;
@useResult
$Res call({
 RemoteErrorView error
});




}
/// @nodoc
class _$GlobalNoticeView_ConnectionFailedCopyWithImpl<$Res>
    implements $GlobalNoticeView_ConnectionFailedCopyWith<$Res> {
  _$GlobalNoticeView_ConnectionFailedCopyWithImpl(this._self, this._then);

  final GlobalNoticeView_ConnectionFailed _self;
  final $Res Function(GlobalNoticeView_ConnectionFailed) _then;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(GlobalNoticeView_ConnectionFailed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as RemoteErrorView,
  ));
}


}

/// @nodoc


class GlobalNoticeView_RemoteBrowseFailed extends GlobalNoticeView {
  const GlobalNoticeView_RemoteBrowseFailed({required this.error}): super._();
  

 final  RemoteErrorView error;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GlobalNoticeView_RemoteBrowseFailedCopyWith<GlobalNoticeView_RemoteBrowseFailed> get copyWith => _$GlobalNoticeView_RemoteBrowseFailedCopyWithImpl<GlobalNoticeView_RemoteBrowseFailed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_RemoteBrowseFailed&&(identical(other.error, error) || other.error == error));
}


@override
int get hashCode => Object.hash(runtimeType,error);

@override
String toString() {
  return 'GlobalNoticeView.remoteBrowseFailed(error: $error)';
}


}

/// @nodoc
abstract mixin class $GlobalNoticeView_RemoteBrowseFailedCopyWith<$Res> implements $GlobalNoticeViewCopyWith<$Res> {
  factory $GlobalNoticeView_RemoteBrowseFailedCopyWith(GlobalNoticeView_RemoteBrowseFailed value, $Res Function(GlobalNoticeView_RemoteBrowseFailed) _then) = _$GlobalNoticeView_RemoteBrowseFailedCopyWithImpl;
@useResult
$Res call({
 RemoteErrorView error
});




}
/// @nodoc
class _$GlobalNoticeView_RemoteBrowseFailedCopyWithImpl<$Res>
    implements $GlobalNoticeView_RemoteBrowseFailedCopyWith<$Res> {
  _$GlobalNoticeView_RemoteBrowseFailedCopyWithImpl(this._self, this._then);

  final GlobalNoticeView_RemoteBrowseFailed _self;
  final $Res Function(GlobalNoticeView_RemoteBrowseFailed) _then;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? error = null,}) {
  return _then(GlobalNoticeView_RemoteBrowseFailed(
error: null == error ? _self.error : error // ignore: cast_nullable_to_non_nullable
as RemoteErrorView,
  ));
}


}

/// @nodoc


class GlobalNoticeView_CloseSaveSettled extends GlobalNoticeView {
  const GlobalNoticeView_CloseSaveSettled({required this.requestId}): super._();
  

 final  String requestId;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GlobalNoticeView_CloseSaveSettledCopyWith<GlobalNoticeView_CloseSaveSettled> get copyWith => _$GlobalNoticeView_CloseSaveSettledCopyWithImpl<GlobalNoticeView_CloseSaveSettled>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_CloseSaveSettled&&(identical(other.requestId, requestId) || other.requestId == requestId));
}


@override
int get hashCode => Object.hash(runtimeType,requestId);

@override
String toString() {
  return 'GlobalNoticeView.closeSaveSettled(requestId: $requestId)';
}


}

/// @nodoc
abstract mixin class $GlobalNoticeView_CloseSaveSettledCopyWith<$Res> implements $GlobalNoticeViewCopyWith<$Res> {
  factory $GlobalNoticeView_CloseSaveSettledCopyWith(GlobalNoticeView_CloseSaveSettled value, $Res Function(GlobalNoticeView_CloseSaveSettled) _then) = _$GlobalNoticeView_CloseSaveSettledCopyWithImpl;
@useResult
$Res call({
 String requestId
});




}
/// @nodoc
class _$GlobalNoticeView_CloseSaveSettledCopyWithImpl<$Res>
    implements $GlobalNoticeView_CloseSaveSettledCopyWith<$Res> {
  _$GlobalNoticeView_CloseSaveSettledCopyWithImpl(this._self, this._then);

  final GlobalNoticeView_CloseSaveSettled _self;
  final $Res Function(GlobalNoticeView_CloseSaveSettled) _then;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? requestId = null,}) {
  return _then(GlobalNoticeView_CloseSaveSettled(
requestId: null == requestId ? _self.requestId : requestId // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class GlobalNoticeView_VaultEntriesUpdated extends GlobalNoticeView {
  const GlobalNoticeView_VaultEntriesUpdated(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_VaultEntriesUpdated);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'GlobalNoticeView.vaultEntriesUpdated()';
}


}




/// @nodoc


class GlobalNoticeView_BackupCompleted extends GlobalNoticeView {
  const GlobalNoticeView_BackupCompleted({required this.vaultId}): super._();
  

 final  String vaultId;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GlobalNoticeView_BackupCompletedCopyWith<GlobalNoticeView_BackupCompleted> get copyWith => _$GlobalNoticeView_BackupCompletedCopyWithImpl<GlobalNoticeView_BackupCompleted>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_BackupCompleted&&(identical(other.vaultId, vaultId) || other.vaultId == vaultId));
}


@override
int get hashCode => Object.hash(runtimeType,vaultId);

@override
String toString() {
  return 'GlobalNoticeView.backupCompleted(vaultId: $vaultId)';
}


}

/// @nodoc
abstract mixin class $GlobalNoticeView_BackupCompletedCopyWith<$Res> implements $GlobalNoticeViewCopyWith<$Res> {
  factory $GlobalNoticeView_BackupCompletedCopyWith(GlobalNoticeView_BackupCompleted value, $Res Function(GlobalNoticeView_BackupCompleted) _then) = _$GlobalNoticeView_BackupCompletedCopyWithImpl;
@useResult
$Res call({
 String vaultId
});




}
/// @nodoc
class _$GlobalNoticeView_BackupCompletedCopyWithImpl<$Res>
    implements $GlobalNoticeView_BackupCompletedCopyWith<$Res> {
  _$GlobalNoticeView_BackupCompletedCopyWithImpl(this._self, this._then);

  final GlobalNoticeView_BackupCompleted _self;
  final $Res Function(GlobalNoticeView_BackupCompleted) _then;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? vaultId = null,}) {
  return _then(GlobalNoticeView_BackupCompleted(
vaultId: null == vaultId ? _self.vaultId : vaultId // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class GlobalNoticeView_BackupFailed extends GlobalNoticeView {
  const GlobalNoticeView_BackupFailed({required this.vaultId, required this.reason}): super._();
  

 final  String vaultId;
 final  BackupFailureReasonView reason;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$GlobalNoticeView_BackupFailedCopyWith<GlobalNoticeView_BackupFailed> get copyWith => _$GlobalNoticeView_BackupFailedCopyWithImpl<GlobalNoticeView_BackupFailed>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is GlobalNoticeView_BackupFailed&&(identical(other.vaultId, vaultId) || other.vaultId == vaultId)&&(identical(other.reason, reason) || other.reason == reason));
}


@override
int get hashCode => Object.hash(runtimeType,vaultId,reason);

@override
String toString() {
  return 'GlobalNoticeView.backupFailed(vaultId: $vaultId, reason: $reason)';
}


}

/// @nodoc
abstract mixin class $GlobalNoticeView_BackupFailedCopyWith<$Res> implements $GlobalNoticeViewCopyWith<$Res> {
  factory $GlobalNoticeView_BackupFailedCopyWith(GlobalNoticeView_BackupFailed value, $Res Function(GlobalNoticeView_BackupFailed) _then) = _$GlobalNoticeView_BackupFailedCopyWithImpl;
@useResult
$Res call({
 String vaultId, BackupFailureReasonView reason
});




}
/// @nodoc
class _$GlobalNoticeView_BackupFailedCopyWithImpl<$Res>
    implements $GlobalNoticeView_BackupFailedCopyWith<$Res> {
  _$GlobalNoticeView_BackupFailedCopyWithImpl(this._self, this._then);

  final GlobalNoticeView_BackupFailed _self;
  final $Res Function(GlobalNoticeView_BackupFailed) _then;

/// Create a copy of GlobalNoticeView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? vaultId = null,Object? reason = null,}) {
  return _then(GlobalNoticeView_BackupFailed(
vaultId: null == vaultId ? _self.vaultId : vaultId // ignore: cast_nullable_to_non_nullable
as String,reason: null == reason ? _self.reason : reason // ignore: cast_nullable_to_non_nullable
as BackupFailureReasonView,
  ));
}


}

/// @nodoc
mixin _$UiPushFrameView {

 DomainRevisionsView get revisions;
/// Create a copy of UiPushFrameView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UiPushFrameViewCopyWith<UiPushFrameView> get copyWith => _$UiPushFrameViewCopyWithImpl<UiPushFrameView>(this as UiPushFrameView, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is UiPushFrameView&&(identical(other.revisions, revisions) || other.revisions == revisions));
}


@override
int get hashCode => Object.hash(runtimeType,revisions);

@override
String toString() {
  return 'UiPushFrameView(revisions: $revisions)';
}


}

/// @nodoc
abstract mixin class $UiPushFrameViewCopyWith<$Res>  {
  factory $UiPushFrameViewCopyWith(UiPushFrameView value, $Res Function(UiPushFrameView) _then) = _$UiPushFrameViewCopyWithImpl;
@useResult
$Res call({
 DomainRevisionsView revisions
});




}
/// @nodoc
class _$UiPushFrameViewCopyWithImpl<$Res>
    implements $UiPushFrameViewCopyWith<$Res> {
  _$UiPushFrameViewCopyWithImpl(this._self, this._then);

  final UiPushFrameView _self;
  final $Res Function(UiPushFrameView) _then;

/// Create a copy of UiPushFrameView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? revisions = null,}) {
  return _then(_self.copyWith(
revisions: null == revisions ? _self.revisions : revisions // ignore: cast_nullable_to_non_nullable
as DomainRevisionsView,
  ));
}

}


/// Adds pattern-matching-related methods to [UiPushFrameView].
extension UiPushFrameViewPatterns on UiPushFrameView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( UiPushFrameView_Bootstrap value)?  bootstrap,TResult Function( UiPushFrameView_Delta value)?  delta,required TResult orElse(),}){
final _that = this;
switch (_that) {
case UiPushFrameView_Bootstrap() when bootstrap != null:
return bootstrap(_that);case UiPushFrameView_Delta() when delta != null:
return delta(_that);case _:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( UiPushFrameView_Bootstrap value)  bootstrap,required TResult Function( UiPushFrameView_Delta value)  delta,}){
final _that = this;
switch (_that) {
case UiPushFrameView_Bootstrap():
return bootstrap(_that);case UiPushFrameView_Delta():
return delta(_that);}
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( UiPushFrameView_Bootstrap value)?  bootstrap,TResult? Function( UiPushFrameView_Delta value)?  delta,}){
final _that = this;
switch (_that) {
case UiPushFrameView_Bootstrap() when bootstrap != null:
return bootstrap(_that);case UiPushFrameView_Delta() when delta != null:
return delta(_that);case _:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( DomainRevisionsView revisions,  UiLaunchIntentView? initialIntent,  List<GlobalNoticeView> pendingNotices,  bool isReattach)?  bootstrap,TResult Function( DomainRevisionsView revisions,  List<GlobalNoticeView> notices,  UiLaunchIntentView? intent)?  delta,required TResult orElse(),}) {final _that = this;
switch (_that) {
case UiPushFrameView_Bootstrap() when bootstrap != null:
return bootstrap(_that.revisions,_that.initialIntent,_that.pendingNotices,_that.isReattach);case UiPushFrameView_Delta() when delta != null:
return delta(_that.revisions,_that.notices,_that.intent);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( DomainRevisionsView revisions,  UiLaunchIntentView? initialIntent,  List<GlobalNoticeView> pendingNotices,  bool isReattach)  bootstrap,required TResult Function( DomainRevisionsView revisions,  List<GlobalNoticeView> notices,  UiLaunchIntentView? intent)  delta,}) {final _that = this;
switch (_that) {
case UiPushFrameView_Bootstrap():
return bootstrap(_that.revisions,_that.initialIntent,_that.pendingNotices,_that.isReattach);case UiPushFrameView_Delta():
return delta(_that.revisions,_that.notices,_that.intent);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( DomainRevisionsView revisions,  UiLaunchIntentView? initialIntent,  List<GlobalNoticeView> pendingNotices,  bool isReattach)?  bootstrap,TResult? Function( DomainRevisionsView revisions,  List<GlobalNoticeView> notices,  UiLaunchIntentView? intent)?  delta,}) {final _that = this;
switch (_that) {
case UiPushFrameView_Bootstrap() when bootstrap != null:
return bootstrap(_that.revisions,_that.initialIntent,_that.pendingNotices,_that.isReattach);case UiPushFrameView_Delta() when delta != null:
return delta(_that.revisions,_that.notices,_that.intent);case _:
  return null;

}
}

}

/// @nodoc


class UiPushFrameView_Bootstrap extends UiPushFrameView {
  const UiPushFrameView_Bootstrap({required this.revisions, this.initialIntent, required  List<GlobalNoticeView> pendingNotices, required this.isReattach}): _pendingNotices = pendingNotices,super._();
  

@override final  DomainRevisionsView revisions;
 final  UiLaunchIntentView? initialIntent;
 final  List<GlobalNoticeView> _pendingNotices;
 List<GlobalNoticeView> get pendingNotices {
  if (_pendingNotices is EqualUnmodifiableListView) return _pendingNotices;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_pendingNotices);
}

 final  bool isReattach;

/// Create a copy of UiPushFrameView
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UiPushFrameView_BootstrapCopyWith<UiPushFrameView_Bootstrap> get copyWith => _$UiPushFrameView_BootstrapCopyWithImpl<UiPushFrameView_Bootstrap>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is UiPushFrameView_Bootstrap&&(identical(other.revisions, revisions) || other.revisions == revisions)&&(identical(other.initialIntent, initialIntent) || other.initialIntent == initialIntent)&&const DeepCollectionEquality().equals(other._pendingNotices, _pendingNotices)&&(identical(other.isReattach, isReattach) || other.isReattach == isReattach));
}


@override
int get hashCode => Object.hash(runtimeType,revisions,initialIntent,const DeepCollectionEquality().hash(_pendingNotices),isReattach);

@override
String toString() {
  return 'UiPushFrameView.bootstrap(revisions: $revisions, initialIntent: $initialIntent, pendingNotices: $pendingNotices, isReattach: $isReattach)';
}


}

/// @nodoc
abstract mixin class $UiPushFrameView_BootstrapCopyWith<$Res> implements $UiPushFrameViewCopyWith<$Res> {
  factory $UiPushFrameView_BootstrapCopyWith(UiPushFrameView_Bootstrap value, $Res Function(UiPushFrameView_Bootstrap) _then) = _$UiPushFrameView_BootstrapCopyWithImpl;
@override @useResult
$Res call({
 DomainRevisionsView revisions, UiLaunchIntentView? initialIntent, List<GlobalNoticeView> pendingNotices, bool isReattach
});




}
/// @nodoc
class _$UiPushFrameView_BootstrapCopyWithImpl<$Res>
    implements $UiPushFrameView_BootstrapCopyWith<$Res> {
  _$UiPushFrameView_BootstrapCopyWithImpl(this._self, this._then);

  final UiPushFrameView_Bootstrap _self;
  final $Res Function(UiPushFrameView_Bootstrap) _then;

/// Create a copy of UiPushFrameView
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? revisions = null,Object? initialIntent = freezed,Object? pendingNotices = null,Object? isReattach = null,}) {
  return _then(UiPushFrameView_Bootstrap(
revisions: null == revisions ? _self.revisions : revisions // ignore: cast_nullable_to_non_nullable
as DomainRevisionsView,initialIntent: freezed == initialIntent ? _self.initialIntent : initialIntent // ignore: cast_nullable_to_non_nullable
as UiLaunchIntentView?,pendingNotices: null == pendingNotices ? _self._pendingNotices : pendingNotices // ignore: cast_nullable_to_non_nullable
as List<GlobalNoticeView>,isReattach: null == isReattach ? _self.isReattach : isReattach // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

/// @nodoc


class UiPushFrameView_Delta extends UiPushFrameView {
  const UiPushFrameView_Delta({required this.revisions, required  List<GlobalNoticeView> notices, this.intent}): _notices = notices,super._();
  

@override final  DomainRevisionsView revisions;
 final  List<GlobalNoticeView> _notices;
 List<GlobalNoticeView> get notices {
  if (_notices is EqualUnmodifiableListView) return _notices;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_notices);
}

 final  UiLaunchIntentView? intent;

/// Create a copy of UiPushFrameView
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$UiPushFrameView_DeltaCopyWith<UiPushFrameView_Delta> get copyWith => _$UiPushFrameView_DeltaCopyWithImpl<UiPushFrameView_Delta>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is UiPushFrameView_Delta&&(identical(other.revisions, revisions) || other.revisions == revisions)&&const DeepCollectionEquality().equals(other._notices, _notices)&&(identical(other.intent, intent) || other.intent == intent));
}


@override
int get hashCode => Object.hash(runtimeType,revisions,const DeepCollectionEquality().hash(_notices),intent);

@override
String toString() {
  return 'UiPushFrameView.delta(revisions: $revisions, notices: $notices, intent: $intent)';
}


}

/// @nodoc
abstract mixin class $UiPushFrameView_DeltaCopyWith<$Res> implements $UiPushFrameViewCopyWith<$Res> {
  factory $UiPushFrameView_DeltaCopyWith(UiPushFrameView_Delta value, $Res Function(UiPushFrameView_Delta) _then) = _$UiPushFrameView_DeltaCopyWithImpl;
@override @useResult
$Res call({
 DomainRevisionsView revisions, List<GlobalNoticeView> notices, UiLaunchIntentView? intent
});




}
/// @nodoc
class _$UiPushFrameView_DeltaCopyWithImpl<$Res>
    implements $UiPushFrameView_DeltaCopyWith<$Res> {
  _$UiPushFrameView_DeltaCopyWithImpl(this._self, this._then);

  final UiPushFrameView_Delta _self;
  final $Res Function(UiPushFrameView_Delta) _then;

/// Create a copy of UiPushFrameView
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? revisions = null,Object? notices = null,Object? intent = freezed,}) {
  return _then(UiPushFrameView_Delta(
revisions: null == revisions ? _self.revisions : revisions // ignore: cast_nullable_to_non_nullable
as DomainRevisionsView,notices: null == notices ? _self._notices : notices // ignore: cast_nullable_to_non_nullable
as List<GlobalNoticeView>,intent: freezed == intent ? _self.intent : intent // ignore: cast_nullable_to_non_nullable
as UiLaunchIntentView?,
  ));
}


}

// dart format on
