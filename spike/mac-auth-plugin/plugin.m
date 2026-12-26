// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// THROWAWAY TRIAL, not product code: an authorization plugin whose mechanism logs and allows (id "deny": denies).
#import <Foundation/Foundation.h>
#include <Security/AuthorizationPlugin.h>
#include <os/log.h>
#include <unistd.h>
static const AuthorizationCallbacks *cb;
static os_log_t L(void) { return os_log_create("org.twindesk.spike", "plugin"); }
typedef struct { AuthorizationEngineRef e; int deny; } Mech;
static OSStatus PDestroy(AuthorizationPluginRef p) { return errAuthorizationSuccess; }
static OSStatus MCreate(AuthorizationPluginRef p, AuthorizationEngineRef e, AuthorizationMechanismId m, AuthorizationMechanismRef *out) {
  Mech *x = calloc(1, sizeof *x); x->e = e; x->deny = !strcmp(m, "deny"); *out = x; return errAuthorizationSuccess;
}
static OSStatus MInvoke(AuthorizationMechanismRef m) {
  Mech *x = m;
  os_log(L(), "SPIKE invoked in %{public}s uid=%d, %{public}s", getprogname(), getuid(), x->deny ? "denying" : "allowing");
  return cb->SetResult(x->e, x->deny ? kAuthorizationResultDeny : kAuthorizationResultAllow);
}
static OSStatus MDeactivate(AuthorizationMechanismRef m) { return cb->DidDeactivate(((Mech *)m)->e); }
static OSStatus MDestroy(AuthorizationMechanismRef m) { free(m); return errAuthorizationSuccess; }
static const AuthorizationPluginInterface iface = { kAuthorizationPluginInterfaceVersion, PDestroy, MCreate, MInvoke, MDeactivate, MDestroy };
__attribute__((visibility("default")))
OSStatus AuthorizationPluginCreate(const AuthorizationCallbacks *c, AuthorizationPluginRef *out, const AuthorizationPluginInterface **i) {
  cb = c; *out = (AuthorizationPluginRef)&iface; *i = &iface;
  os_log(L(), "SPIKE loaded in %{public}s uid=%d", getprogname(), getuid());
  return errAuthorizationSuccess;
}
