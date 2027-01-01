//! Android system autofill (`AutofillService` + `CredentialProviderService`) JNI entrypoints.
//! All matching, token lifetime, and release confirmation decisions stay in `keeva_core`.

use jni::EnvUnowned;
use jni::errors::ThrowRuntimeExAndDefault;
use jni::objects::{JByteArray, JClass, JObject, JString};
use jni::refs::Reference as _;
use jni::sys::{jboolean, jint, jlong};
use keeva_core::Zeroizing;

use crate::android_autofill_codec::{
    classify_assist_json, probe_luma_qr_presence_i32, system_autofill_clear_internal,
    system_autofill_confirm_json, system_autofill_query_json, system_autofill_release_json,
    system_credential_begin_create_status_json, system_credential_capture_autofill_json,
    system_credential_capture_credman_json, system_credential_clear_internal,
    system_credential_stage_autofill_username, system_credential_take_completed_json,
};
use crate::android_tls::init_android_tls;
use keeva_core::PRIVILEGED_ANDROID_BROWSERS_JSON;

fn clamp_now_ms(now_ms: jlong) -> u64 {
    if now_ms <= 0 { 0 } else { now_ms as u64 }
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeInitTlsVerifier(Context)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeInitTlsVerifier<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    context: JObject<'caller>,
) {
    unowned_env
        .with_env(|env| init_android_tls(env, context))
        .resolve::<ThrowRuntimeExAndDefault>();
}

// SAFETY: Corresponds to `SystemAutofillNative.nativePrivilegedBrowserAllowlist()`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativePrivilegedBrowserAllowlist<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
) -> JString<'caller> {
    unowned_env
        .with_env(|env| JString::from_str(env, PRIVILEGED_ANDROID_BROWSERS_JSON))
        .resolve::<ThrowRuntimeExAndDefault>()
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeClassifyAssist(String)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeClassifyAssist<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    query_json: JString<'caller>,
) -> JString<'caller> {
    unowned_env
        .with_env(|env| -> jni::errors::Result<JString<'caller>> {
            let input = query_json.try_to_string(env)?;
            let reply = classify_assist_json(&input);
            JString::from_str(env, reply)
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeQuery(String, long)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeQuery<'caller>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    query_json: JString<'caller>,
    now_ms: jlong,
) -> JString<'caller> {
    unowned_env
        .with_env(|env| -> jni::errors::Result<JString<'caller>> {
            let input = query_json.try_to_string(env)?;
            let reply = system_autofill_query_json(&input, clamp_now_ms(now_ms));
            JString::from_str(env, reply)
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeConfirm(String, boolean, long)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeConfirm<'caller>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    entry_token: JString<'caller>,
    remember_app: jboolean,
    now_ms: jlong,
) -> JString<'caller> {
    unowned_env
        .with_env(|env| -> jni::errors::Result<JString<'caller>> {
            let token = entry_token.try_to_string(env)?;
            let reply = system_autofill_confirm_json(&token, remember_app, clamp_now_ms(now_ms));
            let j_reply = JString::from_str(env, reply.as_str())?;
            drop(reply);
            Ok(j_reply)
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeRelease(String, String, long)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeRelease<'caller>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    entry_token: JString<'caller>,
    confirmation_token: JString<'caller>,
    now_ms: jlong,
) -> JString<'caller> {
    unowned_env
        .with_env(|env| -> jni::errors::Result<JString<'caller>> {
            let token = entry_token.try_to_string(env)?;
            let confirmation = if confirmation_token.is_null() {
                None
            } else {
                Some(Zeroizing::new(confirmation_token.try_to_string(env)?))
            };
            let reply = system_autofill_release_json(
                &token,
                confirmation.as_deref().map(String::as_str),
                clamp_now_ms(now_ms),
            );
            let j_reply = JString::from_str(env, reply.as_str())?;
            drop(reply);
            Ok(j_reply)
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeClear()`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeClear<'caller>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
) {
    unowned_env
        .with_env(|_env| -> jni::errors::Result<()> {
            system_autofill_clear_internal();
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>();
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeStageAutofillUsername(String, long)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeStageAutofillUsername<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    payload_json: JString<'caller>,
    now_ms: jlong,
) {
    unowned_env
        .with_env(|env| -> jni::errors::Result<()> {
            let input = Zeroizing::new(payload_json.try_to_string(env)?);
            system_credential_stage_autofill_username(input.as_str(), clamp_now_ms(now_ms));
            drop(input);
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>();
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeCaptureAutofillSave(String, long)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeCaptureAutofillSave<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    payload_json: JString<'caller>,
    now_ms: jlong,
) -> JString<'caller> {
    unowned_env
        .with_env(|env| -> jni::errors::Result<JString<'caller>> {
            let input = Zeroizing::new(payload_json.try_to_string(env)?);
            let reply =
                system_credential_capture_autofill_json(input.as_str(), clamp_now_ms(now_ms));
            drop(input);
            JString::from_str(env, reply)
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeCaptureCredManSave(String, long)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeCaptureCredManSave<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    payload_json: JString<'caller>,
    now_ms: jlong,
) -> JString<'caller> {
    unowned_env
        .with_env(|env| -> jni::errors::Result<JString<'caller>> {
            let input = Zeroizing::new(payload_json.try_to_string(env)?);
            let reply =
                system_credential_capture_credman_json(input.as_str(), clamp_now_ms(now_ms));
            drop(input);
            JString::from_str(env, reply)
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeCredentialBeginCreateStatus()`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeCredentialBeginCreateStatus<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
) -> JString<'caller> {
    unowned_env
        .with_env(|env| -> jni::errors::Result<JString<'caller>> {
            let reply = system_credential_begin_create_status_json();
            JString::from_str(env, reply)
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeCredentialTakeCompleted(String)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeCredentialTakeCompleted<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    save_id: JString<'caller>,
) -> JString<'caller> {
    unowned_env
        .with_env(|env| -> jni::errors::Result<JString<'caller>> {
            let id = save_id.try_to_string(env)?;
            let reply = system_credential_take_completed_json(&id);
            JString::from_str(env, reply)
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeCredentialClear()`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeCredentialClear<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
) {
    unowned_env
        .with_env(|_env| -> jni::errors::Result<()> {
            system_credential_clear_internal();
            Ok(())
        })
        .resolve::<ThrowRuntimeExAndDefault>();
}

// SAFETY: Corresponds to `SystemAutofillNative.nativeProbeLumaQrPresence(byte[], int, int, int)`.
#[unsafe(no_mangle)]
#[allow(non_snake_case)]
pub extern "system" fn Java_tech_taicheng_keeva_SystemAutofillNative_nativeProbeLumaQrPresence<
    'caller,
>(
    mut unowned_env: EnvUnowned<'caller>,
    _class: JClass<'caller>,
    luma: JByteArray<'caller>,
    width: jint,
    height: jint,
    row_stride: jint,
) -> jboolean {
    unowned_env
        .with_env(|env| -> jni::errors::Result<jboolean> {
            if luma.is_null() {
                return Ok(false);
            }
            let bytes = env.convert_byte_array(&luma)?;
            Ok(probe_luma_qr_presence_i32(
                &bytes, width, height, row_stride,
            ))
        })
        .resolve::<ThrowRuntimeExAndDefault>()
}
