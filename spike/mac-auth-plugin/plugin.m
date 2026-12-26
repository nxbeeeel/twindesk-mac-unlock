// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// THROWAWAY TRIAL, not product code: an authorization plugin whose one mechanism logs and allows.
#import <Foundation/Foundation.h>
#include <Security/AuthorizationPlugin.h>
#include <os/log.h>
#include <unistd.h>
static const AuthorizationCallbacks *cb;
static os_log_t L(void) { return os_log_create("org.twindesk.spike", "plugin"); }
static OSStatus PDestroy(AuthorizationPluginRef p) { return errAuthorizationSuccess; }
static OSStatus MCreate(AuthorizationPluginRef p, AuthorizationEngineRef e, AuthorizationMechanismId m, AuthorizationMechanismRef *out) {
  *out = (AuthorizationMechanismRef)e; return errAuthorizationSuccess;
}
static OSStatus MInvoke(AuthorizationMechanismRef m) {
  os_log(L(), "SPIKE invoked in %{public}s uid=%d, allowing", getprogname(), getuid());
  return cb->SetResult((AuthorizationEngineRef)m, kAuthorizationResultAllow);
}
static OSStatus MDeactivate(AuthorizationMechanismRef m) { return cb->DidDeactivate((AuthorizationEngineRef)m); }
static OSStatus MDestroy(AuthorizationMechanismRef m) { return errAuthorizationSuccess; }
static const AuthorizationPluginInterface iface = { kAuthorizationPluginInterfaceVersion, PDestroy, MCreate, MInvoke, MDeactivate, MDestroy };
__attribute__((visibility("default")))
OSStatus AuthorizationPluginCreate(const AuthorizationCallbacks *c, AuthorizationPluginRef *out, const AuthorizationPluginInterface **i) {
  cb = c; *out = (AuthorizationPluginRef)&iface; *i = &iface;
  os_log(L(), "SPIKE loaded in %{public}s uid=%d", getprogname(), getuid());
  return errAuthorizationSuccess;
}
