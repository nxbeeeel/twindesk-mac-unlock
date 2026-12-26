// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// THROWAWAY TRIAL: probe lock | locked | keychain | key | authorize <right>
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Security/Security.h>
#include <dlfcn.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
int main(int n, char **a) {
  NSString *c = n > 1 ? @(a[1]) : @"";
  if ([c isEqual:@"lock"]) {
    void *h = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW);
    int (*f)(void) = h ? dlsym(h, "SACLockScreenImmediate") : NULL;
    if (!f) { puts("no-lock-function"); return 1; }
    printf("lock call returned %d\n", f()); return 0;
  }
  if ([c isEqual:@"locked"]) {
    NSDictionary *d = CFBridgingRelease(CGSessionCopyCurrentDictionary());
    if (!d) { puts("no-session"); return 0; }
    puts([d[@"CGSSessionScreenIsLocked"] boolValue] ? "LOCKED" : "UNLOCKED"); return 0;
  }
  if ([c isEqual:@"keychain"]) {
    SecKeychainRef k = NULL; SecKeychainStatus s = 0;
    OSStatus r = SecKeychainCopyDomainDefault(kSecPreferencesDomainUser, &k);
    if (!r) r = SecKeychainGetStatus(k, &s);
    char p[1024] = ""; UInt32 l = sizeof p; if (k) SecKeychainGetPath(k, &l, p);
    printf("%s status=%d %s\n", r ? "error" : (s & kSecUnlockStateStatus) ? "KEYCHAIN-UNLOCKED" : "KEYCHAIN-LOCKED", (int)r, strrchr(p, '/') ?: ""); return 0;
  }
  if ([c isEqual:@"key"]) { // Escape, as a person waking the lock screen would press
    for (int d = 1; d >= 0; d--) { CGEventRef e = CGEventCreateKeyboardEvent(NULL, 53, d); CGEventPost(kCGHIDEventTap, e); CFRelease(e); }
    return 0;
  }
  if ([c isEqual:@"mouse"]) { // wake without a key: Escape dismisses the password field
    for (int i = 0; i < 6; i++) { CGEventRef e = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, CGPointMake(300 + 20 * i, 300), 0); CGEventPost(kCGHIDEventTap, e); CFRelease(e); usleep(50000); }
    return 0;
  }
  if ([c isEqual:@"type"]) { // digits from stdin, then Return, as if typed on a keyboard
    static const int kc[] = {29, 18, 19, 20, 21, 23, 22, 26, 28, 25};
    char b[64] = ""; if (!fgets(b, sizeof b, stdin)) return 1;
    for (char *q = b; ; q++) {
      int k = (*q >= '0' && *q <= '9') ? kc[*q - '0'] : 36;
      for (int d = 1; d >= 0; d--) { CGEventRef e = CGEventCreateKeyboardEvent(NULL, k, d); CGEventPost(kCGHIDEventTap, e); CFRelease(e); usleep(40000); }
      if (k == 36) return 0;
    }
  }
  if ([c isEqual:@"authorize"] && n > 2) {
    AuthorizationRef r; AuthorizationCreate(NULL, NULL, 0, &r);
    AuthorizationItem i = { a[2], 0, NULL, 0 }; AuthorizationRights rs = { 1, &i };
    OSStatus s = AuthorizationCopyRights(r, &rs, NULL, kAuthorizationFlagExtendRights | kAuthorizationFlagInteractionAllowed, NULL);
    printf("authorize %s -> %d (%s)\n", a[2], (int)s, s ? "refused" : "ALLOWED");
    AuthorizationFree(r, kAuthorizationFlagDestroyRights); return s != 0;
  }
  return 2;
}
