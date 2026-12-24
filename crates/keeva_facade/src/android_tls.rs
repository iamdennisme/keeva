//! Android 宿主在网络启动前初始化系统证书验证器。

use std::sync::{
    OnceLock,
    atomic::{AtomicBool, Ordering},
};

use jni::objects::JObject;

static TLS_VERIFIER_READY: AtomicBool = AtomicBool::new(false);
static JAVA_VM: OnceLock<jni::JavaVM> = OnceLock::new();

pub(crate) fn java_vm() -> Option<&'static jni::JavaVM> {
    JAVA_VM.get()
}

pub(crate) fn set_java_vm(env: &jni::Env<'_>) -> jni::errors::Result<()> {
    if JAVA_VM.get().is_none() {
        let _ = JAVA_VM.set(env.get_java_vm()?);
    }
    Ok(())
}

pub(crate) fn is_ready() -> bool {
    TLS_VERIFIER_READY.load(Ordering::Acquire)
}

pub(crate) fn init_android_tls<'caller>(
    env: &mut jni::Env<'caller>,
    context: JObject<'caller>,
) -> jni::errors::Result<()> {
    set_java_vm(env)?;
    if TLS_VERIFIER_READY.load(Ordering::Acquire) {
        return Ok(());
    }
    rustls_platform_verifier::android::init_with_env(env, context)?;
    TLS_VERIFIER_READY.store(true, Ordering::Release);
    Ok(())
}
