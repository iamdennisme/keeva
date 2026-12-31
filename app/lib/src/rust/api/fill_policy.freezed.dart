// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'fill_policy.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PolicyAssignmentView {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PolicyAssignmentView);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'PolicyAssignmentView()';
}


}

/// @nodoc
class $PolicyAssignmentViewCopyWith<$Res>  {
$PolicyAssignmentViewCopyWith(PolicyAssignmentView _, $Res Function(PolicyAssignmentView) __);
}


/// Adds pattern-matching-related methods to [PolicyAssignmentView].
extension PolicyAssignmentViewPatterns on PolicyAssignmentView {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( PolicyAssignmentView_Inherit value)?  inherit,TResult Function( PolicyAssignmentView_Policy value)?  policy,TResult Function( PolicyAssignmentView_Custom value)?  custom,required TResult orElse(),}){
final _that = this;
switch (_that) {
case PolicyAssignmentView_Inherit() when inherit != null:
return inherit(_that);case PolicyAssignmentView_Policy() when policy != null:
return policy(_that);case PolicyAssignmentView_Custom() when custom != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( PolicyAssignmentView_Inherit value)  inherit,required TResult Function( PolicyAssignmentView_Policy value)  policy,required TResult Function( PolicyAssignmentView_Custom value)  custom,}){
final _that = this;
switch (_that) {
case PolicyAssignmentView_Inherit():
return inherit(_that);case PolicyAssignmentView_Policy():
return policy(_that);case PolicyAssignmentView_Custom():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( PolicyAssignmentView_Inherit value)?  inherit,TResult? Function( PolicyAssignmentView_Policy value)?  policy,TResult? Function( PolicyAssignmentView_Custom value)?  custom,}){
final _that = this;
switch (_that) {
case PolicyAssignmentView_Inherit() when inherit != null:
return inherit(_that);case PolicyAssignmentView_Policy() when policy != null:
return policy(_that);case PolicyAssignmentView_Custom() when custom != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function()?  inherit,TResult Function( String policyId)?  policy,TResult Function( bool? autotypeEnabled,  String? autotypeSequence,  UrlMatchModeView? urlMatchMode)?  custom,required TResult orElse(),}) {final _that = this;
switch (_that) {
case PolicyAssignmentView_Inherit() when inherit != null:
return inherit();case PolicyAssignmentView_Policy() when policy != null:
return policy(_that.policyId);case PolicyAssignmentView_Custom() when custom != null:
return custom(_that.autotypeEnabled,_that.autotypeSequence,_that.urlMatchMode);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function()  inherit,required TResult Function( String policyId)  policy,required TResult Function( bool? autotypeEnabled,  String? autotypeSequence,  UrlMatchModeView? urlMatchMode)  custom,}) {final _that = this;
switch (_that) {
case PolicyAssignmentView_Inherit():
return inherit();case PolicyAssignmentView_Policy():
return policy(_that.policyId);case PolicyAssignmentView_Custom():
return custom(_that.autotypeEnabled,_that.autotypeSequence,_that.urlMatchMode);}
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function()?  inherit,TResult? Function( String policyId)?  policy,TResult? Function( bool? autotypeEnabled,  String? autotypeSequence,  UrlMatchModeView? urlMatchMode)?  custom,}) {final _that = this;
switch (_that) {
case PolicyAssignmentView_Inherit() when inherit != null:
return inherit();case PolicyAssignmentView_Policy() when policy != null:
return policy(_that.policyId);case PolicyAssignmentView_Custom() when custom != null:
return custom(_that.autotypeEnabled,_that.autotypeSequence,_that.urlMatchMode);case _:
  return null;

}
}

}

/// @nodoc


class PolicyAssignmentView_Inherit extends PolicyAssignmentView {
  const PolicyAssignmentView_Inherit(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PolicyAssignmentView_Inherit);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'PolicyAssignmentView.inherit()';
}


}




/// @nodoc


class PolicyAssignmentView_Policy extends PolicyAssignmentView {
  const PolicyAssignmentView_Policy({required this.policyId}): super._();
  

 final  String policyId;

/// Create a copy of PolicyAssignmentView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PolicyAssignmentView_PolicyCopyWith<PolicyAssignmentView_Policy> get copyWith => _$PolicyAssignmentView_PolicyCopyWithImpl<PolicyAssignmentView_Policy>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PolicyAssignmentView_Policy&&(identical(other.policyId, policyId) || other.policyId == policyId));
}


@override
int get hashCode => Object.hash(runtimeType,policyId);

@override
String toString() {
  return 'PolicyAssignmentView.policy(policyId: $policyId)';
}


}

/// @nodoc
abstract mixin class $PolicyAssignmentView_PolicyCopyWith<$Res> implements $PolicyAssignmentViewCopyWith<$Res> {
  factory $PolicyAssignmentView_PolicyCopyWith(PolicyAssignmentView_Policy value, $Res Function(PolicyAssignmentView_Policy) _then) = _$PolicyAssignmentView_PolicyCopyWithImpl;
@useResult
$Res call({
 String policyId
});




}
/// @nodoc
class _$PolicyAssignmentView_PolicyCopyWithImpl<$Res>
    implements $PolicyAssignmentView_PolicyCopyWith<$Res> {
  _$PolicyAssignmentView_PolicyCopyWithImpl(this._self, this._then);

  final PolicyAssignmentView_Policy _self;
  final $Res Function(PolicyAssignmentView_Policy) _then;

/// Create a copy of PolicyAssignmentView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? policyId = null,}) {
  return _then(PolicyAssignmentView_Policy(
policyId: null == policyId ? _self.policyId : policyId // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

/// @nodoc


class PolicyAssignmentView_Custom extends PolicyAssignmentView {
  const PolicyAssignmentView_Custom({this.autotypeEnabled, this.autotypeSequence, this.urlMatchMode}): super._();
  

 final  bool? autotypeEnabled;
 final  String? autotypeSequence;
 final  UrlMatchModeView? urlMatchMode;

/// Create a copy of PolicyAssignmentView
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PolicyAssignmentView_CustomCopyWith<PolicyAssignmentView_Custom> get copyWith => _$PolicyAssignmentView_CustomCopyWithImpl<PolicyAssignmentView_Custom>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PolicyAssignmentView_Custom&&(identical(other.autotypeEnabled, autotypeEnabled) || other.autotypeEnabled == autotypeEnabled)&&(identical(other.autotypeSequence, autotypeSequence) || other.autotypeSequence == autotypeSequence)&&(identical(other.urlMatchMode, urlMatchMode) || other.urlMatchMode == urlMatchMode));
}


@override
int get hashCode => Object.hash(runtimeType,autotypeEnabled,autotypeSequence,urlMatchMode);

@override
String toString() {
  return 'PolicyAssignmentView.custom(autotypeEnabled: $autotypeEnabled, autotypeSequence: $autotypeSequence, urlMatchMode: $urlMatchMode)';
}


}

/// @nodoc
abstract mixin class $PolicyAssignmentView_CustomCopyWith<$Res> implements $PolicyAssignmentViewCopyWith<$Res> {
  factory $PolicyAssignmentView_CustomCopyWith(PolicyAssignmentView_Custom value, $Res Function(PolicyAssignmentView_Custom) _then) = _$PolicyAssignmentView_CustomCopyWithImpl;
@useResult
$Res call({
 bool? autotypeEnabled, String? autotypeSequence, UrlMatchModeView? urlMatchMode
});




}
/// @nodoc
class _$PolicyAssignmentView_CustomCopyWithImpl<$Res>
    implements $PolicyAssignmentView_CustomCopyWith<$Res> {
  _$PolicyAssignmentView_CustomCopyWithImpl(this._self, this._then);

  final PolicyAssignmentView_Custom _self;
  final $Res Function(PolicyAssignmentView_Custom) _then;

/// Create a copy of PolicyAssignmentView
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? autotypeEnabled = freezed,Object? autotypeSequence = freezed,Object? urlMatchMode = freezed,}) {
  return _then(PolicyAssignmentView_Custom(
autotypeEnabled: freezed == autotypeEnabled ? _self.autotypeEnabled : autotypeEnabled // ignore: cast_nullable_to_non_nullable
as bool?,autotypeSequence: freezed == autotypeSequence ? _self.autotypeSequence : autotypeSequence // ignore: cast_nullable_to_non_nullable
as String?,urlMatchMode: freezed == urlMatchMode ? _self.urlMatchMode : urlMatchMode // ignore: cast_nullable_to_non_nullable
as UrlMatchModeView?,
  ));
}


}

// dart format on
